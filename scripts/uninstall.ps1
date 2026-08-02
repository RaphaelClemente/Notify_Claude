<#
.SYNOPSIS
    Remove o Claude Notify desta maquina: tira os hooks do settings.json,
    apaga o atalho de inicializacao e encerra o app. Nao apaga a pasta do projeto.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$Settings = Join-Path $env:USERPROFILE '.claude\settings.json'
$Startup  = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\Claude Notify.lnk'

function Ok($m)   { Write-Host "[ok] $m" -ForegroundColor Green }
function Info($m) { Write-Host "  $m" }

Write-Host 'Claude Notify - desinstalacao' -ForegroundColor Cyan

# 1. encerrar app
$procs = @(Get-Process ClaudeNotify -ErrorAction SilentlyContinue)
if ($procs.Count -gt 0) { $procs | Stop-Process -Force; Ok 'app encerrado' } else { Info 'app nao estava rodando' }

# 2. atalho
if (Test-Path $Startup) { Remove-Item $Startup -Force; Ok 'atalho de inicializacao removido' }
else { Info 'atalho de inicializacao nao existia' }

# 3. hooks
if (-not (Test-Path $Settings)) {
    Info 'settings.json nao existe; nada a limpar'
} else {
    Copy-Item $Settings "$Settings.bak-notify" -Force
    $root = Get-Content $Settings -Raw -Encoding UTF8 | ConvertFrom-Json

    if ($root.PSObject.Properties['hooks'] -and $null -ne $root.hooks) {
        $hooks = $root.hooks
        foreach ($p in @($hooks.PSObject.Properties.Name)) {
            $restantes = @($hooks.$p) | Where-Object {
                $g = $_
                $nosso = $false
                foreach ($h in @($g.hooks)) { if ($h.command -match 'hook-bridge\.ps1') { $nosso = $true } }
                -not $nosso
            }
            if (@($restantes).Count -eq 0) { $hooks.PSObject.Properties.Remove($p); Info "$p -> removido (ficou vazio)" }
            else { $hooks | Add-Member -NotePropertyName $p -NotePropertyValue @($restantes) -Force; Info "$p -> $(@($restantes).Count) hook(s) de terceiros preservado(s)" }
        }
        if (@($hooks.PSObject.Properties.Name).Count -eq 0) { $root.PSObject.Properties.Remove('hooks') }
    }

    $out = $root | ConvertTo-Json -Depth 100
    [System.IO.File]::WriteAllText($Settings, $out, (New-Object System.Text.UTF8Encoding($false)))
    Ok "hooks removidos de $Settings (backup em $Settings.bak-notify)"
}

Write-Host "`nPronto." -ForegroundColor Green

<#
.SYNOPSIS
    Instala o Claude Notify nesta maquina: compila, registra os hooks do Claude Code
    e cria o atalho de inicializacao. Idempotente - pode rodar quantas vezes quiser.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1

.EXAMPLE
    # Maquina sem .NET instalado: gera um .exe autocontido (~150 MB)
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -SelfContained
#>
[CmdletBinding()]
param(
    [switch]$SelfContained,   # publica com o runtime embutido (nao precisa de .NET na maquina)
    [switch]$NoBuild,         # pula a compilacao (usa o que ja estiver em dist\)
    [switch]$NoStartup,       # nao cria o atalho na pasta Inicializar
    [switch]$NoLaunch         # nao inicia o app ao final
)

$ErrorActionPreference = 'Stop'

$Repo     = Split-Path $PSScriptRoot -Parent
$Csproj   = Join-Path $Repo 'src\ClaudeNotifyWpf\ClaudeNotifyWpf.csproj'
$Dist     = Join-Path $Repo 'dist'
$Exe      = Join-Path $Dist 'ClaudeNotify.exe'
$Bridge   = Join-Path $Repo 'scripts\hook-bridge.ps1'
$Settings = Join-Path $env:USERPROFILE '.claude\settings.json'
$Startup  = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\Claude Notify.lnk'

function Info($m) { Write-Host "  $m" }
function Ok($m)   { Write-Host "[ok] $m"   -ForegroundColor Green }
function Warn($m) { Write-Host "[!]  $m"   -ForegroundColor Yellow }
function Step($m) { Write-Host "`n== $m" -ForegroundColor Cyan }

Write-Host "Claude Notify - instalacao" -ForegroundColor Cyan
Info "repo: $Repo"

if (-not (Test-Path $Csproj)) { throw "Projeto nao encontrado: $Csproj" }
if (-not (Test-Path $Bridge)) { throw "hook-bridge.ps1 nao encontrado: $Bridge" }

# ---------------------------------------------------------------- 1. compilar
Step '1/4  Compilando'
if ($NoBuild) {
    Info 'pulado (-NoBuild)'
} else {
    # uma instancia rodando trava o .exe e faz o build falhar (MSB3027)
    $rodando = @(Get-Process ClaudeNotify -ErrorAction SilentlyContinue)
    if ($rodando.Count -gt 0) {
        $rodando | Stop-Process -Force
        Start-Sleep -Milliseconds 500
        Info 'instancia anterior encerrada (o .exe estava travado)'
    }

    if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        throw "'dotnet' nao esta no PATH. Instale o .NET SDK 8+ (https://dotnet.microsoft.com/download) ou rode com -NoBuild."
    }

    $args = @('publish', $Csproj, '-c', 'Release', '-o', $Dist, '--nologo', '-v', 'quiet')
    if ($SelfContained) {
        Info 'modo autocontido (runtime embutido, ~150 MB)'
        $args += @('-r', 'win-x64', '--self-contained', 'true',
                   '-p:PublishSingleFile=true', '-p:IncludeNativeLibrariesForSelfExtract=true')
    } else {
        Info 'modo framework-dependent (precisa do .NET Desktop Runtime na maquina)'
        $args += @('--self-contained', 'false')
    }

    & dotnet @args
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish falhou (exit $LASTEXITCODE)." }
}

if (-not (Test-Path $Exe)) { throw "Executavel nao encontrado apos o build: $Exe" }
Ok "exe: $Exe"

# checagem de runtime (so importa no modo framework-dependent)
if (-not $SelfContained) {
    $temDesktop = $false
    if (Get-Command dotnet -ErrorAction SilentlyContinue) {
        $runtimes = & dotnet --list-runtimes 2>$null
        $temDesktop = @($runtimes | Where-Object { $_ -match '^Microsoft\.WindowsDesktop\.App (8|9|1\d)\.' }).Count -gt 0
    }
    if ($temDesktop) { Ok '.NET Desktop Runtime 8+ presente' }
    else { Warn 'Nao achei o .NET Desktop Runtime 8+. O app nao vai abrir. Instale-o ou rode este script com -SelfContained.' }
}

# ------------------------------------------------- 2. hooks do Claude Code
Step '2/4  Registrando hooks no Claude Code'

$cmd = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$Bridge`" -Tipo {0}"

function New-HookGroup($tipo, $matcher) {
    $grupo = [ordered]@{}
    if ($matcher) { $grupo['matcher'] = $matcher }
    $grupo['hooks'] = @( [ordered]@{ type = 'command'; command = ($cmd -f $tipo) } )
    [pscustomobject]$grupo
}

# grupos de hook que pertencem a ESTE app (usados para limpar versoes antigas)
function Test-NossoGrupo($grupo) {
    foreach ($h in @($grupo.hooks)) {
        if ($h.command -and ($h.command -match 'hook-bridge\.ps1')) { return $true }
    }
    return $false
}

$settingsDir = Split-Path $Settings -Parent
if (-not (Test-Path $settingsDir)) { New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null }

if (Test-Path $Settings) {
    $backup = "$Settings.bak-notify"
    Copy-Item $Settings $backup -Force
    Info "backup: $backup"
    $json = Get-Content $Settings -Raw -Encoding UTF8
    $root = if ([string]::IsNullOrWhiteSpace($json)) { [pscustomobject]@{} } else { $json | ConvertFrom-Json }
} else {
    Info 'settings.json nao existia; criando'
    $root = [pscustomobject]@{}
}

if (-not $root.PSObject.Properties['hooks'] -or $null -eq $root.hooks) {
    $root | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) -Force
}
$hooks = $root.hooks

$desejados = @(
    @{ evento = 'Stop';        grupo = (New-HookGroup 'Stop'         $null) }
    @{ evento = 'Notification';grupo = (New-HookGroup 'Notification' $null) }
    @{ evento = 'PreToolUse';  grupo = (New-HookGroup 'Notification' 'AskUserQuestion') }
)

foreach ($d in $desejados) {
    $ev = $d.evento
    $atual = @()
    if ($hooks.PSObject.Properties[$ev]) {
        # preserva hooks de terceiros; descarta os nossos (paths antigos/duplicados)
        $atual = @($hooks.$ev) | Where-Object { $_ -and -not (Test-NossoGrupo $_) }
    }
    $novo = @($atual) + @($d.grupo)
    $hooks | Add-Member -NotePropertyName $ev -NotePropertyValue $novo -Force
    Info "$ev  ->  $(@($atual).Count) preservado(s) + 1 nosso"
}

$out = $root | ConvertTo-Json -Depth 100
[System.IO.File]::WriteAllText($Settings, $out, (New-Object System.Text.UTF8Encoding($false)))
Ok "hooks gravados em $Settings"
Warn 'Sessoes do Claude Code ja abertas nao recarregam hooks: use /hooks ou reinicie.'

# ------------------------------------------------------ 3. atalho de startup
Step '3/4  Inicializacao com o Windows'
if ($NoStartup) {
    Info 'pulado (-NoStartup)'
} else {
    $ws = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut($Startup)
    $lnk.TargetPath       = $Exe
    $lnk.WorkingDirectory = $Dist
    $lnk.IconLocation     = $Exe
    $lnk.Description      = 'Claude Notify'
    $lnk.Save()
    Ok "atalho: $Startup"
}

# --------------------------------------------------------------- 4. iniciar
Step '4/4  Iniciando o app'
if ($NoLaunch) {
    Info 'pulado (-NoLaunch)'
} elseif (@(Get-Process ClaudeNotify -ErrorAction SilentlyContinue).Count -gt 0) {
    Ok 'app ja estava rodando'
} else {
    Start-Process $Exe
    Ok 'app rodando (icone terracota na bandeja)'
}

Write-Host "`nPronto." -ForegroundColor Green
Info 'Testar agora: pare e reinicie o Claude Code (ou /hooks) e mande qualquer mensagem.'

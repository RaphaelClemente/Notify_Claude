param([ValidateSet('Stop','Notification')][string]$Tipo = 'Stop')

# Lê o JSON do hook no stdin (Claude Code envia cwd, message, etc.)
$raw = [Console]::In.ReadToEnd()
$cwd = ''; $msg = ''
try {
    $obj = $raw | ConvertFrom-Json
    if ($obj.cwd)     { $cwd = [string]$obj.cwd }
    if ($obj.message) { $msg = [string]$obj.message }
} catch { }

if (-not $cwd) { $cwd = (Get-Location).Path }
$projeto = Split-Path $cwd -Leaf

$dir = Join-Path $env:TEMP 'claude-notify'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$payload = [ordered]@{
    tipo     = $Tipo
    projeto  = $projeto
    cwd      = $cwd
    hora     = (Get-Date -Format 'HH:mm')
    mensagem = $msg
}
$file = Join-Path $dir ((Get-Date -Format 'yyyyMMddHHmmssfff') + '.json')
$json = $payload | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))

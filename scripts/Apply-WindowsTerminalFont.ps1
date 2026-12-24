<#
.SYNOPSIS
    Configure Windows Terminal default profile font stack to:
    JetBrainsMono NFM + LXGW WenKai Mono GB/TC/KR (non-admin, creates backup first).
#>
$ErrorActionPreference = 'Stop'

$settingsPath = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
if (-not (Test-Path $settingsPath)) {
    Write-Error "Windows Terminal settings.json not found at: $settingsPath"
    exit 1
}

$backupPath = "$settingsPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
Copy-Item -Path $settingsPath -Destination $backupPath -Force
Write-Host "Backed up original settings to: $backupPath"

$json = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
if (-not $json.profiles) {
    $json | Add-Member -NotePropertyName 'profiles' -NotePropertyValue ([PSCustomObject]@{})
}
if (-not $json.profiles.defaults) {
    $json.profiles | Add-Member -NotePropertyName 'defaults' -NotePropertyValue ([PSCustomObject]@{})
}
if (-not $json.profiles.defaults.font) {
    $json.profiles.defaults | Add-Member -NotePropertyName 'font' -NotePropertyValue ([PSCustomObject]@{})
}

$fontStack = 'JetBrainsMono NFM, LXGW WenKai Mono GB, LXGW WenKai Mono TC, LXGW WenKai Mono KR'
if ($json.profiles.defaults.font.PSObject.Properties['face']) {
    $json.profiles.defaults.font.face = $fontStack
} else {
    $json.profiles.defaults.font | Add-Member -NotePropertyName 'face' -NotePropertyValue $fontStack
}

$json | ConvertTo-Json -Depth 16 | Set-Content -Path $settingsPath -Encoding UTF8
Write-Host "Updated Windows Terminal default font stack to: $fontStack" -ForegroundColor Green

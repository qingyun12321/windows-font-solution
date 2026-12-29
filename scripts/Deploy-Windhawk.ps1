#Requires -RunAsAdministrator
<#
.SYNOPSIS
    One-click deployment script for the complete Windows global font stack solution:
    - Proportional UI: Inter + LXGW WenKai GB / TC / KR (Medium 500)
    - Monospace:       JetBrainsMono NFM + LXGW WenKai Mono GB / TC / KR
    Deploys Windhawk (if missing), promotes per-user fonts, compiles & registers
    Change More Fonts + Font Fallback Override (Dual v2.4.0), imports FontLink\SystemLink,
    updates WindowMetrics to Inter, configures Windows Terminal, and refreshes Explorer.
#>
param(
    [switch]$SkipFontsPromote,
    [switch]$SkipWindowMetrics,
    [switch]$SkipFontLink,
    [switch]$SkipWindowsTerminal,
    [switch]$NoExplorerRestart
)
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$whDir    = Join-Path $repoRoot 'windhawk'
$regDir   = Join-Path $repoRoot 'registry'
$scrDir   = Join-Path $repoRoot 'scripts'

# 1. Promote per-user fonts to All Users (C:\Windows\Fonts + HKLM)
if (-not $SkipFontsPromote) {
    & (Join-Path $scrDir 'Install-FontsAllUsers.ps1')
}

# 2. Ensure Windhawk is installed
$whExe = 'C:\Program Files\Windhawk\windhawk.exe'
if (-not (Test-Path $whExe)) {
    Write-Host "Installing Windhawk via winget..." -ForegroundColor Cyan
    winget install --id RamenSoftware.Windhawk --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    Start-Sleep -Seconds 3
}

$compilerDir = 'C:\Program Files\Windhawk\Compiler'
$clang       = Join-Path $compilerDir 'bin\clang++.exe'
$engineVer   = (Get-ChildItem 'C:\Program Files\Windhawk\Engine' -Directory | Sort-Object Name -Descending | Select-Object -First 1).Name
$engineDir   = Join-Path 'C:\Program Files\Windhawk\Engine' $engineVer
$modsOutDir  = 'C:\ProgramData\Windhawk\Engine\Mods'
$modsSrcDir  = 'C:\ProgramData\Windhawk\ModsSource'
New-Item -ItemType Directory -Path $modsSrcDir -Force | Out-Null

# 3. Copy Windhawk compiler runtime libs (64 & 32)
$targets = @(
    @{ Target = 'x86_64-w64-mingw32'; Sub = '64' },
    @{ Target = 'i686-w64-mingw32';   Sub = '32' }
)
foreach ($t in $targets) {
    $srcBin = Join-Path $compilerDir "$($t.Target)\bin"
    $dstDir = Join-Path $modsOutDir $t.Sub
    New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
    Copy-Item (Join-Path $srcBin 'libc++.dll')            (Join-Path $dstDir 'libc++.whl')            -Force -ErrorAction SilentlyContinue
    Copy-Item (Join-Path $srcBin 'libunwind.dll')         (Join-Path $dstDir 'libunwind.whl')         -Force -ErrorAction SilentlyContinue
    Copy-Item (Join-Path $srcBin 'windhawk-mod-shim.dll') (Join-Path $dstDir 'windhawk-mod-shim.dll') -Force -ErrorAction SilentlyContinue
}

# 4. Stage official Change More Fonts + custom Dual Fallback Mod v2.4.0
$cmfStaged  = Join-Path $modsSrcDir 'change-more-fonts.wh.cpp'
$dualStaged = Join-Path $modsSrcDir 'local@font-fallback-override-dual.wh.cpp'

$needCmfDownload = -not (Test-Path $cmfStaged)
if (-not $needCmfDownload) {
    $existingVer = (Select-String -Path $cmfStaged -Pattern '@version\s+(\S+)' | Select-Object -First 1).Matches.Groups[1].Value
    if ($existingVer -ne '1.3.0') { $needCmfDownload = $true }
}
if ($needCmfDownload) {
    Write-Host "Downloading official change-more-fonts.wh.cpp (v1.3.0) from ramensoftware/windhawk-mods..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/ramensoftware/windhawk-mods/main/mods/change-more-fonts.wh.cpp' -OutFile $cmfStaged -TimeoutSec 20
}
Copy-Item (Join-Path $whDir 'font-fallback-override-dual.wh.cpp') $dualStaged -Force

function Compile-WhMod {
    param([string]$ModId, [string]$Version, [string]$SourcePath, [string]$DllName, [string[]]$ExtraFlags)
    Push-Location $compilerDir
    try {
        foreach ($t in $targets) {
            $libPath = Join-Path $engineDir "$($t.Sub)\windhawk.lib"
            $outDll  = Join-Path $modsOutDir "$($t.Sub)\$DllName"
            $argsList = @(
                '-std=c++23', '-O2', '-shared',
                '-DUNICODE', '-D_UNICODE',
                '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00', '-D_WIN32_IE=0x0A00', '-DNTDDI_VERSION=0x0A000008',
                '-D__USE_MINGW_ANSI_STDIO=0',
                '-DWH_MOD',
                "-DWH_MOD_ID=L\`"$ModId\`"",
                "-DWH_MOD_VERSION=L\`"$Version\`"",
                $libPath,
                '-x', 'c++', $SourcePath,
                '-include', 'windhawk_api.h',
                '-target', $t.Target,
                '-Wl,--export-all-symbols',
                '-o', $outDll
            ) + $ExtraFlags

            Write-Host "Compiling $ModId v$Version ($($t.Sub)-bit)..."
            $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            $out = & $clang @argsList 2>&1
            $code = $LASTEXITCODE
            $ErrorActionPreference = $prev
            if ($code -ne 0) {
                $out | Select-Object -First 60 | ForEach-Object { Write-Host $_ }
                throw "Compilation failed for $ModId ($($t.Sub)-bit), exit=$code"
            }
        }
    } finally {
        Pop-Location
    }
}

$stamp   = Get-Date -Format 'HHmmss'
$cmfDll  = "change-more-fonts_1.3.0_$stamp.dll"
$dualDll = "local@font-fallback-override-dual_2.4.0_$stamp.dll"

Compile-WhMod -ModId 'change-more-fonts' -Version '1.3.0' -SourcePath $cmfStaged -DllName $cmfDll -ExtraFlags @('-lgdi32')
Compile-WhMod -ModId 'local@font-fallback-override-dual' -Version '2.4.0' -SourcePath $dualStaged -DllName $dualDll -ExtraFlags @('-luser32', '-lgdi32', '-ldwrite', '-lole32', '-lwindowsapp')

# 5. Apply Windhawk Engine & Mod Registry Configuration
$scope  = Get-Content (Join-Path $whDir 'scope-config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$nowSec = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

Set-ItemProperty -Path 'HKLM:\SOFTWARE\Windhawk\Engine\Settings' -Name 'Include' -Value ($scope.engine.Include -join '|') -Type String

function Register-WhMod {
    param([string]$ModId, [string]$DllName, [string]$Version, [string]$Include, [string]$IncludeCustom, [string]$ExcludeCustom, [string]$SettingsPath)
    $modKey = "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$ModId"
    $setKey = "$modKey\Settings"
    New-Item -Path $modKey -Force | Out-Null
    New-Item -Path $setKey -Force | Out-Null

    Set-ItemProperty -Path $modKey -Name 'LibraryFileName'                      -Value $DllName       -Type String
    Set-ItemProperty -Path $modKey -Name 'Disabled'                             -Value 0              -Type DWord
    Set-ItemProperty -Path $modKey -Name 'LoggingEnabled'                       -Value 0              -Type DWord
    Set-ItemProperty -Path $modKey -Name 'DebugLoggingEnabled'                  -Value 0              -Type DWord
    Set-ItemProperty -Path $modKey -Name 'Include'                              -Value $Include       -Type String
    Set-ItemProperty -Path $modKey -Name 'Exclude'                              -Value ''             -Type String
    Set-ItemProperty -Path $modKey -Name 'IncludeCustom'                        -Value $IncludeCustom -Type String
    Set-ItemProperty -Path $modKey -Name 'ExcludeCustom'                        -Value $ExcludeCustom -Type String
    Set-ItemProperty -Path $modKey -Name 'IncludeExcludeCustomOnly'             -Value 0              -Type DWord
    Set-ItemProperty -Path $modKey -Name 'PatternsMatchCriticalSystemProcesses' -Value 0              -Type DWord
    Set-ItemProperty -Path $modKey -Name 'Architecture'                         -Value ''             -Type String
    Set-ItemProperty -Path $modKey -Name 'Version'                              -Value $Version       -Type String
    Set-ItemProperty -Path $modKey -Name 'SettingsChangeTime'                   -Value $nowSec        -Type DWord

    $cfg = Get-Content -Path $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $cfg.PSObject.Properties) {
        if ($p.Value -is [int] -or $p.Value -is [long]) {
            Set-ItemProperty -Path $setKey -Name $p.Name -Value ([int]$p.Value) -Type DWord
        } else {
            Set-ItemProperty -Path $setKey -Name $p.Name -Value ([string]$p.Value) -Type String
        }
    }
}

$cmfInclude = 'explorer.exe|StartMenuExperienceHost.exe|SearchHost.exe|ShellExperienceHost.exe|ShellHost.exe|TextInputHost.exe|SystemSettings.exe|dwm.exe|Notepad.exe|mspaint.exe|Taskmgr.exe|regedit.exe|mmc.exe|charmap.exe|msinfo32.exe'
Register-WhMod `
    -ModId 'change-more-fonts' -DllName $cmfDll -Version '1.3.0' `
    -Include $cmfInclude `
    -IncludeCustom ($scope.mods.'change-more-fonts'.includeCustom -join '|') `
    -ExcludeCustom ($scope.mods.'change-more-fonts'.excludeCustom -join '|') `
    -SettingsPath (Join-Path $whDir 'change-more-fonts.settings.json')

Register-WhMod `
    -ModId 'local@font-fallback-override-dual' -DllName $dualDll -Version '2.4.0' `
    -Include '*' `
    -IncludeCustom '' `
    -ExcludeCustom ($scope.mods.'local@font-fallback-override-dual'.excludeCustom -join '|') `
    -SettingsPath (Join-Path $whDir 'font-fallback-override-dual.settings.json')

# 6. Import native GDI / Uniscribe FontLink\SystemLink
if (-not $SkipFontLink) {
    reg.exe import (Join-Path $regDir 'FontLink-Inter-NFM.reg') | Out-Null
    Write-Host "Imported FontLink\SystemLink for Inter* and JetBrainsMono NFM*." -ForegroundColor Green
}

# 7. Sync Windows WindowMetrics UI fonts to Inter
if (-not $SkipWindowMetrics) {
    & (Join-Path $scrDir 'Apply-WindowMetricsInter.ps1') -FontFamily 'Inter'
}

# 8. Sync Windows Terminal monospace font stack
if (-not $SkipWindowsTerminal) {
    $wtSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
    if (Test-Path $wtSettings) {
        & (Join-Path $scrDir 'Apply-WindowsTerminalFont.ps1')
    }
}

# 9. Ensure Windhawk is running and optionally restart Explorer
if (-not (Get-Process -Name 'windhawk' -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath $whExe -ArgumentList '-tray-only'
    Start-Sleep -Seconds 3
}
if (-not $NoExplorerRestart) {
    Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (-not (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)) {
        Start-Process 'explorer.exe'
    }
}

Write-Host "`nDeployment complete! Sign out/in or reboot once for dwm.exe title bars and SystemLink to take full effect." -ForegroundColor Green

#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Promote Inter, JetBrainsMono NFM, and LXGW WenKai (GB/TC/KR + Mono)
    from per-user fonts (%LOCALAPPDATA%\Microsoft\Windows\Fonts) to All-Users (C:\Windows\Fonts + HKLM),
    and remove duplicate HKCU registrations to avoid DirectWrite enumeration conflicts.
#>
$ErrorActionPreference = 'Stop'

$userFontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$sysFontDir  = Join-Path $env:WINDIR 'Fonts'
$hkcuKey     = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$hklmKey     = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class FontNativePromote {
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
    public static extern int AddFontResourceW(string lpszFilename);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeoutW(
        IntPtr hWnd, uint Msg, UIntPtr wParam, IntPtr lParam,
        uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
}
"@

$props = (Get-ItemProperty -Path $hkcuKey -ErrorAction SilentlyContinue).PSObject.Properties |
    Where-Object { $_.Name -match '^(Inter|JetBrainsMono NFM|LXGW WenKai)' }

if (-not $props) {
    Write-Host "No per-user Inter / JetBrainsMono NFM / LXGW WenKai fonts found in HKCU (may already be installed for All Users)." -ForegroundColor Yellow
    exit 0
}

$count = 0
foreach ($p in $props) {
    $srcPath = $p.Value
    if (-not (Test-Path $srcPath)) {
        $srcPath = Join-Path $userFontDir (Split-Path $p.Value -Leaf)
    }
    if (-not (Test-Path $srcPath)) {
        Write-Warning "Skipping missing file: $($p.Name) -> $($p.Value)"
        continue
    }

    $leaf    = Split-Path $srcPath -Leaf
    $dstPath = Join-Path $sysFontDir $leaf

    Copy-Item -Path $srcPath -Destination $dstPath -Force
    New-ItemProperty -Path $hklmKey -Name $p.Name -Value $leaf -PropertyType String -Force | Out-Null
    [void][FontNativePromote]::AddFontResourceW($dstPath)

    # Clean duplicate HKCU registration and user copy
    Remove-ItemProperty -Path $hkcuKey -Name $p.Name -ErrorAction SilentlyContinue
    if ($srcPath -ne $dstPath -and (Test-Path $srcPath)) {
        Remove-Item -Path $srcPath -Force -ErrorAction SilentlyContinue
    }
    $count++
}

$res = [UIntPtr]::Zero
[void][FontNativePromote]::SendMessageTimeoutW([IntPtr]0xFFFF, 0x001D, [UIntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$res)

Write-Host "Promoted $count font files to All Users ($sysFontDir) and cleaned duplicate HKCU entries." -ForegroundColor Green

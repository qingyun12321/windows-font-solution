<#
.SYNOPSIS
    Back up HKCU\Control Panel\Desktop\WindowMetrics and set the 6 Windows UI LOGFONT face names
    (CaptionFont, SmCaptionFont, MenuFont, MessageFont, StatusFont, IconFont) to "Inter"
    while preserving exact DPI-scaled heights and weights.
#>
param(
    [string]$FontFamily = 'Inter'
)
$ErrorActionPreference = 'Stop'

$regPath   = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$backupDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$backupReg = Join-Path $backupDir "WindowMetrics-$(Get-Date -Format 'yyyyMMdd-HHmmss').backup.reg"

reg.exe export "HKCU\Control Panel\Desktop\WindowMetrics" $backupReg /y | Out-Null
Write-Host "Backed up WindowMetrics to: $backupReg"

$fontKeys = @('CaptionFont', 'SmCaptionFont', 'MenuFont', 'MessageFont', 'StatusFont', 'IconFont')
$props = Get-ItemProperty -Path $regPath

$newFaceBytes = New-Object byte[] 64
$encoded = [System.Text.Encoding]::Unicode.GetBytes($FontFamily)
if ($encoded.Length -gt 62) { throw "FontFamily name exceeds LF_FACESIZE (31 chars): $FontFamily" }
[Array]::Copy($encoded, 0, $newFaceBytes, 0, $encoded.Length)

foreach ($k in $fontKeys) {
    [byte[]]$bytes = $props.$k.Clone()
    if ($bytes.Length -ne 92) { throw "Unexpected LOGFONTW length for $k : $($bytes.Length)" }
    [Array]::Copy($newFaceBytes, 0, $bytes, 28, 64)
    Set-ItemProperty -Path $regPath -Name $k -Value $bytes -Type Binary
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class WindowMetricsUpdater {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct LOGFONT {
        public int lfHeight, lfWidth, lfEscapement, lfOrientation, lfWeight;
        public byte lfItalic, lfUnderline, lfStrikeOut, lfCharSet, lfOutPrecision, lfClipPrecision, lfQuality, lfPitchAndFamily;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string lfFaceName;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct NONCLIENTMETRICS {
        public int cbSize, iBorderWidth, iScrollWidth, iScrollHeight, iCaptionWidth, iCaptionHeight;
        public LOGFONT lfCaptionFont;
        public int iSmCaptionWidth, iSmCaptionHeight;
        public LOGFONT lfSmCaptionFont;
        public int iMenuWidth, iMenuHeight;
        public LOGFONT lfMenuFont, lfStatusFont, lfMessageFont;
        public int iPaddedBorderWidth;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, ref NONCLIENTMETRICS pvParam, uint fWinIni);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, ref LOGFONT pvParam, uint fWinIni);

    public static void Apply(string fontName) {
        NONCLIENTMETRICS ncm = new NONCLIENTMETRICS();
        ncm.cbSize = Marshal.SizeOf(typeof(NONCLIENTMETRICS));
        if (SystemParametersInfoW(0x0029, (uint)ncm.cbSize, ref ncm, 0)) {
            ncm.lfCaptionFont.lfFaceName = fontName;
            ncm.lfSmCaptionFont.lfFaceName = fontName;
            ncm.lfMenuFont.lfFaceName = fontName;
            ncm.lfStatusFont.lfFaceName = fontName;
            ncm.lfMessageFont.lfFaceName = fontName;
            SystemParametersInfoW(0x002A, (uint)ncm.cbSize, ref ncm, 3);
        }
        LOGFONT icf = new LOGFONT();
        if (SystemParametersInfoW(0x001F, (uint)Marshal.SizeOf(typeof(LOGFONT)), ref icf, 0)) {
            icf.lfFaceName = fontName;
            SystemParametersInfoW(0x0022, (uint)Marshal.SizeOf(typeof(LOGFONT)), ref icf, 3);
        }
    }
}
"@
[WindowMetricsUpdater]::Apply($FontFamily)
Write-Host "Updated all 6 WindowMetrics UI fonts to '$FontFamily'." -ForegroundColor Green

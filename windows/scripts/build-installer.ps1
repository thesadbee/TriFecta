param(
    [string]$Version = "1.1.7",
    [string]$MakensisPath = ""
)

$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$WinDir = Join-Path $RootDir "windows"
$NsiPath = Join-Path $WinDir "installer\trifecta.nsi"
$BuildDir = Join-Path $WinDir "build"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

# Locate makensis.exe
if (-not $MakensisPath) {
    $candidates = @(
        "C:\Program Files (x86)\NSIS\makensis.exe",
        "C:\Program Files\NSIS\makensis.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $MakensisPath = $c; break }
    }
    if (-not $MakensisPath) {
        $cmd = Get-Command makensis.exe -ErrorAction SilentlyContinue
        if ($cmd) { $MakensisPath = $cmd.Source }
    }
}
if (-not $MakensisPath -or -not (Test-Path $MakensisPath)) {
    throw "makensis.exe not found. Please install NSIS 3.x."
}

# Verify required build outputs exist
$WeaselOut = Join-Path $WinDir "weasel\output"
$required = @(
    "weasel.dll",
    "weaselx64.dll",
    "WeaselServer.exe",
    "WeaselDeployer.exe",
    "WeaselSetup.exe",
    "rime.dll",
    "TriFectaSettings.exe",
    "Win32\WeaselServer.exe",
    "Win32\WeaselDeployer.exe",
    "Win32\rime.dll",
    "data\weasel.yaml",
    "data\luna_pinyin_simp.schema.yaml",
    "data\lua\emoji_filter.lua"
)
foreach ($rel in $required) {
    $full = Join-Path $WeaselOut $rel
    if (-not (Test-Path $full)) {
        throw "Missing required artifact for packaging: $full"
    }
}

$CleanVersion = $Version.TrimStart('v', 'V')
$OutExe = Join-Path $BuildDir "TriFecta-v$CleanVersion-Windows-Setup.exe"
if (Test-Path $OutExe) { Remove-Item -Force $OutExe }

Write-Host "=== Packaging NSIS Installer ==="
Write-Host "[INFO] NSIS:    $MakensisPath"
Write-Host "[INFO] Version: $CleanVersion"
Write-Host "[INFO] Output:  $OutExe"

& $MakensisPath /V3 /INPUTCHARSET UTF8 "/DTRIFECTA_VERSION=$CleanVersion" "/DTRIFECTA_OUTFILE=$OutExe" $NsiPath
if ($LASTEXITCODE -ne 0) {
    throw "makensis failed with exit code $LASTEXITCODE"
}

$fi = Get-Item $OutExe
Write-Host ("[OK] Built installer: {0} ({1:N2} MB)" -f $fi.FullName, ($fi.Length / 1MB))

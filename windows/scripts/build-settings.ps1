$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$WinDir = Join-Path $RootDir "windows"
$SettingsDir = Join-Path $WinDir "settings"
$BuildDir = Join-Path $SettingsDir "build"
$WebView2Dir = Join-Path $WinDir "deps\webview2"
$OutExe = Join-Path $WinDir "weasel\output\TriFectaSettings.exe"

if (-not (Test-Path (Join-Path $WebView2Dir "build\native\include\WebView2.h"))) {
    throw "WebView2 SDK not found at $WebView2Dir. Run windows\scripts\fetch-deps.ps1 first."
}

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

# Locate vcvars64.bat via vswhere
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) {
    throw "Visual Studio with C++ x64 build tools not found."
}
$vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) {
    throw "vcvars64.bat not found at $vcvars"
}

$wv2Inc = Join-Path $WebView2Dir "build\native\include"
$wv2Lib = Join-Path $WebView2Dir "build\native\x64\WebView2LoaderStatic.lib"
$resRc = Join-Path $SettingsDir "res\settings.rc"
$resOut = Join-Path $BuildDir "settings.res"

$srcFiles = @(
    (Join-Path $SettingsDir "src\YamlLineEditor.cpp"),
    (Join-Path $SettingsDir "src\ConfigBridge.cpp"),
    (Join-Path $SettingsDir "src\main.cpp")
)

$cmdScript = Join-Path $BuildDir "compile_settings.cmd"
$srcArgs = ($srcFiles | ForEach-Object { "`"$_`"" }) -join " "
@"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
echo [RC] Compiling settings.rc...
rc.exe /nologo /c 65001 /DUNICODE /D_UNICODE /fo "$resOut" "$resRc"
if errorlevel 1 exit /b 1
echo [CL/LINK] Building TriFectaSettings.exe (x64, static /MT)...
cl.exe /nologo /O2 /MT /EHsc /std:c++17 /W3 /utf-8 /DUNICODE /D_UNICODE /DNOMINMAX ^
  /I"$wv2Inc" /I"$SettingsDir\src" /I"$SettingsDir\res" ^
  /Fo"$BuildDir\\" /Fe"$OutExe" ^
  $srcArgs "$resOut" ^
  "$wv2Lib" user32.lib gdi32.lib shell32.lib comdlg32.lib ole32.lib advapi32.lib dwmapi.lib winhttp.lib version.lib shlwapi.lib ^
  /link /SUBSYSTEM:WINDOWS /OPT:REF /OPT:ICF
exit /b %errorlevel%
"@ | Set-Content -Path $cmdScript -Encoding ASCII

Write-Host "=== Building TriFectaSettings.exe ==="
& cmd.exe /c "`"$cmdScript`""
if ($LASTEXITCODE -ne 0) {
    throw "Failed to build TriFectaSettings.exe (exit code $LASTEXITCODE)"
}

$info = Get-Item $OutExe
Write-Host ("[OK] Built {0} ({1:N1} KB)" -f $info.FullName, ($info.Length / 1KB))

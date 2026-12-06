param(
    [string]$RimeVersion = "1.17.0",
    [string]$BoostVersion = "1.88.0",
    [string]$WebView2Version = "1.0.2903.40",
    [switch]$SkipBoost,
    [switch]$SkipRime,
    [switch]$SkipWebView2
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$DepsDir = Join-Path $RepoRoot "windows\deps"
$WeaselDir = Join-Path $RepoRoot "windows\weasel"
New-Item -ItemType Directory -Force -Path $DepsDir | Out-Null

# Locate 7z.exe
$SevenZip = @(
    "D:\7-Zip\7z.exe",
    "C:\Program Files\7-Zip\7z.exe",
    "C:\Program Files (x86)\7-Zip\7z.exe",
    (Join-Path $WeaselDir "output\7z.exe")
) | Where-Object { Test-Path $_ -ErrorAction SilentlyContinue } | Select-Object -First 1

if (-not $SevenZip) {
    $cmd = Get-Command 7z -ErrorAction SilentlyContinue
    if ($cmd) { $SevenZip = $cmd.Source }
}
if (-not $SevenZip) {
    throw "7z.exe not found!"
}
Write-Host "[INFO] Using 7z: $SevenZip"

function Download-File {
    param([string]$Url, [string]$OutFile)
    if (Test-Path $OutFile) {
        Write-Host "[SKIP] Already downloaded: $OutFile"
        return
    }
    Write-Host "[DL] $Url -> $OutFile"
    $tmp = "$OutFile.part"
    curl.exe -fSL --retry 3 --retry-delay 2 -o $tmp $Url
    if ($LASTEXITCODE -ne 0) {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        throw "Download failed: $Url"
    }
    Move-Item -Force $tmp $OutFile
}

# 1. Prebuilt librime (x64 + x86, MSVC, includes librime-lua)
if (-not $SkipRime) {
    Write-Host "`n=== Fetching librime $RimeVersion (Windows MSVC x64 & x86) ==="
    $RimeDepsDir = Join-Path $DepsDir "librime-$RimeVersion"
    New-Item -ItemType Directory -Force -Path $RimeDepsDir | Out-Null

    $releaseApi = "https://api.github.com/repos/rime/librime/releases/tags/$RimeVersion"
    $release = Invoke-RestMethod -Uri $releaseApi -Headers @{ "User-Agent" = "TriFecta-Build" }

    foreach ($arch in @("x64", "x86")) {
        $asset = $release.assets | Where-Object { $_.name -match "^rime-[^-]+-Windows-msvc-$arch\.7z$" } | Select-Object -First 1
        if (-not $asset) {
            throw "Could not find librime $RimeVersion Windows MSVC $arch asset!"
        }
        $archive = Join-Path $RimeDepsDir $asset.name
        Download-File -Url $asset.browser_download_url -OutFile $archive

        $extractDir = Join-Path $RimeDepsDir $arch
        if (-not (Test-Path (Join-Path $extractDir "dist\lib\rime.dll"))) {
            New-Item -ItemType Directory -Force -Path $extractDir | Out-Null
            & $SevenZip x -y "-o$extractDir" $archive | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "Failed to extract $archive" }
        }
    }

    # Copy into windows/weasel expected locations
    New-Item -ItemType Directory -Force -Path (Join-Path $WeaselDir "lib64") | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $WeaselDir "lib") | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $WeaselDir "output\Win32") | Out-Null

    Copy-Item -Force (Join-Path $RimeDepsDir "x64\dist\include\rime_api.h") (Join-Path $WeaselDir "include\")
    Copy-Item -Force (Join-Path $RimeDepsDir "x64\dist\include\rime_levers_api.h") (Join-Path $WeaselDir "include\") -ErrorAction SilentlyContinue
    Copy-Item -Force (Join-Path $RimeDepsDir "x64\dist\lib\rime.lib") (Join-Path $WeaselDir "lib64\")
    Copy-Item -Force (Join-Path $RimeDepsDir "x64\dist\lib\rime.dll") (Join-Path $WeaselDir "output\")

    Copy-Item -Force (Join-Path $RimeDepsDir "x86\dist\lib\rime.lib") (Join-Path $WeaselDir "lib\")
    Copy-Item -Force (Join-Path $RimeDepsDir "x86\dist\lib\rime.dll") (Join-Path $WeaselDir "output\Win32\")
    Write-Host "[OK] librime $RimeVersion (x64 + x86) installed into windows/weasel."
}

# 2. Boost C++ source archive
if (-not $SkipBoost) {
    Write-Host "`n=== Fetching Boost $BoostVersion ==="
    $boostUnderscore = $BoostVersion.Replace(".", "_")
    $boostDir = Join-Path $DepsDir "boost_$boostUnderscore"
    $boostArchive = Join-Path $DepsDir "boost_$boostUnderscore.7z"
    $boostUrl = "https://archives.boost.io/release/$BoostVersion/source/boost_$boostUnderscore.7z"

    if (-not (Test-Path (Join-Path $boostDir "bootstrap.bat"))) {
        Download-File -Url $boostUrl -OutFile $boostArchive
        Write-Host "[EXTRACT] Extracting $boostArchive ..."
        & $SevenZip x -y "-o$DepsDir" $boostArchive | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Failed to extract Boost!" }
    } else {
        Write-Host "[SKIP] Boost already extracted at $boostDir"
    }
    Write-Host "[OK] Boost source ready at $boostDir"
}

# 3. Microsoft.Web.WebView2 NuGet SDK (for TriFectaSettings.exe)
if (-not $SkipWebView2) {
    Write-Host "`n=== Fetching Microsoft.Web.WebView2 $WebView2Version ==="
    $wv2Dir = Join-Path $DepsDir "webview2"
    $wv2Nupkg = Join-Path $DepsDir "Microsoft.Web.WebView2.$WebView2Version.nupkg"
    $wv2Url = "https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/$WebView2Version"

    if (-not (Test-Path (Join-Path $wv2Dir "build\native\include\WebView2.h"))) {
        Download-File -Url $wv2Url -OutFile $wv2Nupkg
        New-Item -ItemType Directory -Force -Path $wv2Dir | Out-Null
        & $SevenZip x -y "-o$wv2Dir" $wv2Nupkg | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Failed to extract WebView2 NuGet package!" }
    } else {
        Write-Host "[SKIP] WebView2 SDK already ready at $wv2Dir"
    }
    Write-Host "[OK] WebView2 SDK ready at $wv2Dir"
}

Write-Host "`n=== All dependencies fetched successfully! ==="

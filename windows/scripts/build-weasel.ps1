param(
    [string]$Configuration = "Release",
    [string]$BoostVersion = "1.88.0",
    [string]$Version = "",
    [string]$VersionMajor = "1",
    [string]$VersionMinor = "1",
    [string]$VersionPatch = "7",
    [string]$VersionBuild = "0",
    [string]$PlatformToolset = "",
    [string]$SdkVersion = "",
    [switch]$Rebuild,
    [switch]$SkipDataSync
)

$ErrorActionPreference = "Stop"

if ($Version) {
    $parts = $Version.TrimStart('v', 'V').Split('.')
    if ($parts.Length -ge 1 -and $parts[0]) { $VersionMajor = $parts[0] }
    if ($parts.Length -ge 2 -and $parts[1]) { $VersionMinor = $parts[1] }
    if ($parts.Length -ge 3 -and $parts[2]) { $VersionPatch = $parts[2] }
    if ($parts.Length -ge 4 -and $parts[3]) { $VersionBuild = $parts[3] }
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$WeaselDir = Join-Path $RepoRoot "windows\weasel"
$boostUnderscore = $BoostVersion.Replace(".", "_")
$BoostRoot = if ($env:BOOST_ROOT) { $env:BOOST_ROOT } else { Join-Path $RepoRoot "windows\deps\boost_$boostUnderscore" }

if (-not (Test-Path (Join-Path $BoostRoot "boost"))) {
    throw "Boost not found at $BoostRoot"
}

# Locate Visual Studio & MSBuild
$VsCandidates = @(
    @{ Path = "E:\Microsoft Visual Studio\18\Community"; Toolset = "v145" },
    @{ Path = "C:\Program Files\Microsoft Visual Studio\18\Community"; Toolset = "v145" },
    @{ Path = "C:\Program Files\Microsoft Visual Studio\2022\Enterprise"; Toolset = "v143" },
    @{ Path = "C:\Program Files\Microsoft Visual Studio\2022\Professional"; Toolset = "v143" },
    @{ Path = "C:\Program Files\Microsoft Visual Studio\2022\Community"; Toolset = "v143" },
    @{ Path = "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"; Toolset = "v143" }
)

$VsFound = $VsCandidates | Where-Object { Test-Path (Join-Path $_.Path "MSBuild\Current\Bin\amd64\MSBuild.exe") -ErrorAction SilentlyContinue } | Select-Object -First 1
if (-not $VsFound) {
    $vswhere = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $p = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -property installationPath
        if ($p) {
            $ts = if ($p -match "\\18\\") { "v145" } else { "v143" }
            $VsFound = @{ Path = $p; Toolset = $ts }
        }
    }
}
if (-not $VsFound) {
    throw "MSBuild not found!"
}

$MsBuild = Join-Path $VsFound.Path "MSBuild\Current\Bin\amd64\MSBuild.exe"
if (-not $PlatformToolset) { $PlatformToolset = $VsFound.Toolset }

# Detect Windows SDK version if not provided
if (-not $SdkVersion) {
    foreach ($kitsBase in @("E:\Windows Kits\10\Include", "C:\Program Files (x86)\Windows Kits\10\Include")) {
        if (Test-Path $kitsBase -ErrorAction SilentlyContinue) {
            $latest = Get-ChildItem $kitsBase -Directory | Sort-Object Name -Descending | Select-Object -First 1
            if ($latest) { $SdkVersion = $latest.Name; break }
        }
    }
}

$ProductVersion = "$VersionMajor.$VersionMinor.$VersionPatch.$VersionBuild"
$FileVersion = $ProductVersion

Write-Host "[INFO] MSBuild:  $MsBuild"
Write-Host "[INFO] Toolset:  $PlatformToolset"
Write-Host "[INFO] SDK:      $SdkVersion"
Write-Host "[INFO] Boost:    $BoostRoot"
Write-Host "[INFO] Version:  $ProductVersion"

# Generate weasel.props from template
$templatePath = Join-Path $WeaselDir "weasel.props.template"
$propsPath = Join-Path $WeaselDir "weasel.props"
$propsContent = Get-Content -Path $templatePath -Raw
$propsContent = $propsContent.Replace('$BOOST_ROOT', $BoostRoot)
$propsContent = $propsContent.Replace('$PLATFORM_TOOLSET', $PlatformToolset)
$propsContent = $propsContent.Replace('$VERSION_MAJOR', $VersionMajor)
$propsContent = $propsContent.Replace('$VERSION_MINOR', $VersionMinor)
$propsContent = $propsContent.Replace('$VERSION_PATCH', $VersionPatch)
$propsContent = $propsContent.Replace('$PRODUCT_VERSION', $ProductVersion)
$propsContent = $propsContent.Replace('$FILE_VERSION', $FileVersion)
Set-Content -Path $propsPath -Value $propsContent -Encoding UTF8
Write-Host "[OK] Generated $propsPath"

# Sync shared TriFecta Rime data into output/data/
if (-not $SkipDataSync) {
    $outData = Join-Path $WeaselDir "output\data"
    $outOpencc = Join-Path $outData "opencc"
    $outLua = Join-Path $outData "lua"
    New-Item -ItemType Directory -Force -Path $outData, $outOpencc, $outLua | Out-Null

    Write-Host "[SYNC] Copying shared Rime schemas, dicts, Lua scripts, and OpenCC data..."
    Copy-Item -Force (Join-Path $RepoRoot "data\plum\*") $outData -Exclude "lua"
    Copy-Item -Force -Recurse (Join-Path $RepoRoot "data\plum\lua\*") $outLua
    Copy-Item -Force (Join-Path $RepoRoot "data\opencc\*") $outOpencc

    $winWeaselYaml = Join-Path $RepoRoot "windows\data\weasel.yaml"
    if (Test-Path $winWeaselYaml) {
        Copy-Item -Force $winWeaselYaml (Join-Path $outData "weasel.yaml")
    }
    Copy-Item -Force (Join-Path $RepoRoot "LICENSE.txt") (Join-Path $WeaselDir "output\LICENSE.txt")
    Write-Host "[OK] Shared data synced to $outData"
}

$target = if ($Rebuild) { "/t:Rebuild" } else { "/t:Build" }
$sdkArg = if ($SdkVersion) { "/p:WindowsTargetPlatformVersion=$SdkVersion" } else { "" }
$sln = Join-Path $WeaselDir "weasel.sln"

foreach ($platform in @("x64", "Win32")) {
    Write-Host "`n=== Building weasel.sln ($Configuration | $platform) ==="
    $args = @($sln, $target, "/p:Configuration=$Configuration", "/p:Platform=$platform", "/v:minimal")
    if ($sdkArg) { $args += $sdkArg }
    & $MsBuild @args
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed for platform $platform (exit code $LASTEXITCODE)"
    }
}

Write-Host "`n=== Weasel x64 & Win32 build succeeded! ==="

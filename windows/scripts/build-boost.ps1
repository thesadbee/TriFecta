param(
    [string]$BoostVersion = "1.88.0"
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$parts = $BoostVersion.Split(".")
$boostTag = "$($parts[0])_$($parts[1])"
$boostUnderscore = $BoostVersion.Replace(".", "_")
$BoostRoot = if ($env:BOOST_ROOT) { $env:BOOST_ROOT } else { Join-Path $RepoRoot "windows\deps\boost_$boostUnderscore" }

if (-not (Test-Path (Join-Path $BoostRoot "boost"))) {
    throw "Boost source not found at $BoostRoot. Run fetch-deps.ps1 first."
}

$StageLib = Join-Path $BoostRoot "stage\lib"
New-Item -ItemType Directory -Force -Path $StageLib | Out-Null

$hasX64 = (Test-Path (Join-Path $StageLib "libboost_wserialization-vc143-mt-s-x64-$boostTag.lib")) -and
          (Test-Path (Join-Path $StageLib "libboost_thread-vc143-mt-s-x64-$boostTag.lib"))
$hasX86 = (Test-Path (Join-Path $StageLib "libboost_wserialization-vc143-mt-s-x32-$boostTag.lib")) -and
          (Test-Path (Join-Path $StageLib "libboost_thread-vc143-mt-s-x32-$boostTag.lib"))

if ($hasX64 -and $hasX86) {
    Write-Host "[SKIP] Boost static x64 & x86 libraries already built at $StageLib"
    exit 0
}

# Locate Visual Studio vcvarsall.bat
$VsCandidates = @(
    "E:\Microsoft Visual Studio\18\Community",
    "C:\Program Files\Microsoft Visual Studio\18\Community",
    "C:\Program Files\Microsoft Visual Studio\2022\Enterprise",
    "C:\Program Files\Microsoft Visual Studio\2022\Professional",
    "C:\Program Files\Microsoft Visual Studio\2022\Community",
    "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"
)
$VsInstallDir = $VsCandidates | Where-Object { Test-Path (Join-Path $_ "VC\Auxiliary\Build\vcvarsall.bat") -ErrorAction SilentlyContinue } | Select-Object -First 1
if (-not $VsInstallDir) {
    $vswhere = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $VsInstallDir = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    }
}
if (-not $VsInstallDir) { throw "Visual Studio C++ tools not found!" }
$VcVarsAll = Join-Path $VsInstallDir "VC\Auxiliary\Build\vcvarsall.bat"
Write-Host "[INFO] Using VC++ environment: $VcVarsAll"

$LibSpecs = @(
    @{
        Name = "serialization"
        Defs = "/DBOOST_ALL_NO_LIB=1 /DBOOST_USE_WINAPI_VERSION=0x0603"
        Sources = @(
            "libs\serialization\src\archive_exception.cpp",
            "libs\serialization\src\basic_archive.cpp",
            "libs\serialization\src\basic_iarchive.cpp",
            "libs\serialization\src\basic_iserializer.cpp",
            "libs\serialization\src\basic_oarchive.cpp",
            "libs\serialization\src\basic_oserializer.cpp",
            "libs\serialization\src\basic_pointer_iserializer.cpp",
            "libs\serialization\src\basic_pointer_oserializer.cpp",
            "libs\serialization\src\basic_serializer_map.cpp",
            "libs\serialization\src\basic_text_iprimitive.cpp",
            "libs\serialization\src\basic_text_oprimitive.cpp",
            "libs\serialization\src\basic_xml_archive.cpp",
            "libs\serialization\src\binary_iarchive.cpp",
            "libs\serialization\src\binary_oarchive.cpp",
            "libs\serialization\src\extended_type_info.cpp",
            "libs\serialization\src\extended_type_info_typeid.cpp",
            "libs\serialization\src\extended_type_info_no_rtti.cpp",
            "libs\serialization\src\polymorphic_iarchive.cpp",
            "libs\serialization\src\polymorphic_oarchive.cpp",
            "libs\serialization\src\stl_port.cpp",
            "libs\serialization\src\text_iarchive.cpp",
            "libs\serialization\src\text_oarchive.cpp",
            "libs\serialization\src\polymorphic_text_iarchive.cpp",
            "libs\serialization\src\polymorphic_text_oarchive.cpp",
            "libs\serialization\src\polymorphic_binary_iarchive.cpp",
            "libs\serialization\src\polymorphic_binary_oarchive.cpp",
            "libs\serialization\src\polymorphic_xml_iarchive.cpp",
            "libs\serialization\src\polymorphic_xml_oarchive.cpp",
            "libs\serialization\src\void_cast.cpp",
            "libs\serialization\src\xml_grammar.cpp",
            "libs\serialization\src\xml_iarchive.cpp",
            "libs\serialization\src\xml_oarchive.cpp",
            "libs\serialization\src\xml_archive_exception.cpp",
            "libs\serialization\src\codecvt_null.cpp",
            "libs\serialization\src\utf8_codecvt_facet.cpp"
        )
    },
    @{
        Name = "wserialization"
        Defs = "/DBOOST_ALL_NO_LIB=1 /DBOOST_USE_WINAPI_VERSION=0x0603"
        Sources = @(
            "libs\serialization\src\basic_text_wiprimitive.cpp",
            "libs\serialization\src\basic_text_woprimitive.cpp",
            "libs\serialization\src\text_wiarchive.cpp",
            "libs\serialization\src\text_woarchive.cpp",
            "libs\serialization\src\polymorphic_text_wiarchive.cpp",
            "libs\serialization\src\polymorphic_text_woarchive.cpp",
            "libs\serialization\src\xml_wgrammar.cpp",
            "libs\serialization\src\xml_wiarchive.cpp",
            "libs\serialization\src\xml_woarchive.cpp",
            "libs\serialization\src\polymorphic_xml_wiarchive.cpp",
            "libs\serialization\src\polymorphic_xml_woarchive.cpp"
        )
    },
    @{
        Name = "thread"
        Defs = "/DBOOST_ALL_NO_LIB=1 /DBOOST_THREAD_BUILD_LIB=1 /DBOOST_THREAD_WIN32 /DBOOST_USE_WINAPI_VERSION=0x0603"
        Sources = @(
            "libs\thread\src\future.cpp",
            "libs\thread\src\win32\thread.cpp",
            "libs\thread\src\win32\thread_primitives.cpp",
            "libs\thread\src\win32\tss_dll.cpp",
            "libs\thread\src\win32\tss_pe.cpp"
        )
    },
    @{
        Name = "chrono"
        Defs = "/DBOOST_ALL_NO_LIB=1 /DBOOST_CHRONO_STATIC_LINK=1 /DBOOST_USE_WINAPI_VERSION=0x0603"
        Sources = @(
            "libs\chrono\src\chrono.cpp",
            "libs\chrono\src\process_cpu_clocks.cpp",
            "libs\chrono\src\thread_clock.cpp"
        )
    },
    @{
        Name = "atomic"
        Defs = "/DBOOST_ALL_NO_LIB=1 /DBOOST_ATOMIC_SOURCE /DBOOST_ATOMIC_STATIC_LINK=1 /DBOOST_USE_WINAPI_VERSION=0x0603 /I`"$BoostRoot\libs\atomic\src`""
        Sources = @(
            "libs\atomic\src\lock_pool.cpp",
            "libs\atomic\src\wait_on_address.cpp",
            "libs\atomic\src\find_address_sse2.cpp",
            "libs\atomic\src\find_address_sse41.cpp"
        )
    }
)

foreach ($archCfg in @(
    @{ VcArg = "x64"; Tag = "x64" },
    @{ VcArg = "x64_x86"; Tag = "x32" }
)) {
    $vcArg = $archCfg.VcArg
    $archTag = $archCfg.Tag
    $objBase = Join-Path $BoostRoot "build_obj_$archTag"
    New-Item -ItemType Directory -Force -Path $objBase | Out-Null

    $lines = @(
        "@echo off",
        "call `"$VcVarsAll`" $vcArg",
        "if errorlevel 1 exit /b 1",
        "cd /d `"$BoostRoot`""
    )

    foreach ($spec in $LibSpecs) {
        $libName = "libboost_$($spec.Name)-vc143-mt-s-$archTag-$boostTag.lib"
        $outLib = Join-Path $StageLib $libName
        if (Test-Path $outLib) {
            $lines += "echo [SKIP] $libName"
            continue
        }
        $objDir = Join-Path $objBase $spec.Name
        New-Item -ItemType Directory -Force -Path $objDir | Out-Null
        $srcList = ($spec.Sources | ForEach-Object { "`"$_`"" }) -join " "
        $lines += "echo [BUILD] $libName"
        $lines += "cl.exe /nologo /c /MP /MT /O2 /EHsc /GR /Gy /Zc:wchar_t /Zc:forScope /Zc:inline /wd4996 /I`"$BoostRoot`" $($spec.Defs) /Fo`"$objDir\\`" $srcList"
        $lines += "if errorlevel 1 exit /b 1"
        $lines += "lib.exe /nologo /OUT:`"$outLib`" `"$objDir\*.obj`""
        $lines += "if errorlevel 1 exit /b 1"
    }

    $bat = Join-Path $env:TEMP "trifecta_boost_$archTag.bat"
    Set-Content -Path $bat -Value ($lines -join "`r`n") -Encoding ASCII
    Write-Host "`n=== Building Boost static libraries ($archTag) ==="
    cmd.exe /c "`"$bat`""
    if ($LASTEXITCODE -ne 0) {
        throw "Boost $archTag build failed with exit code $LASTEXITCODE"
    }
}

Write-Host "`n[OK] Boost static libraries built successfully at $StageLib"
Get-ChildItem $StageLib -Filter "*.lib" | Select-Object Name, Length

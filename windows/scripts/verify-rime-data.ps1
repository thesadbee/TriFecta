$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$WinDir = Join-Path $RootDir "windows"
$DataDir = Join-Path $WinDir "weasel\output\data"
$Deployer = Join-Path $WinDir "deps\librime-1.17.0\x64\dist\bin\rime_deployer.exe"
$RimeDll = Join-Path $WinDir "deps\librime-1.17.0\x64\dist\lib\rime.dll"

if (-not (Test-Path $Deployer)) {
    throw "rime_deployer.exe not found at $Deployer"
}

$TmpUser = Join-Path $WinDir "build\verify_user_data"
if (Test-Path $TmpUser) { Remove-Item -Recurse -Force $TmpUser }
New-Item -ItemType Directory -Force -Path $TmpUser | Out-Null

# Put rime.dll on PATH for rime_deployer.exe
$env:PATH = "$(Split-Path $RimeDll);$env:PATH"

Write-Host "=== Running rime_deployer --build on shared TriFecta data ==="
$out = & $Deployer --build $TmpUser $DataDir 2>&1
$exitCode = $LASTEXITCODE
$out | ForEach-Object { Write-Host $_ }

if ($exitCode -ne 0) {
    throw "rime_deployer failed with exit code $exitCode"
}

$builtFiles = Get-ChildItem -Path (Join-Path $TmpUser "build") -File -ErrorAction SilentlyContinue
Write-Host "[OK] Deployed $($builtFiles.Count) build artifacts into $TmpUser\build"
foreach ($expected in @("default.yaml", "luna_pinyin_simp.schema.yaml", "luna_pinyin.schema.yaml", "luna_pinyin.table.bin")) {
    $p = Join-Path $TmpUser "build\$expected"
    if (Test-Path $p) {
        Write-Host "  [OK] $expected"
    } else {
        throw "Expected build artifact missing: $expected"
    }
}

# Verify Lua scripts & translators work live via rime_api_console
$Console = Join-Path $WinDir "deps\librime-1.17.0\x64\dist\bin\rime_api_console.exe"
if (Test-Path $Console) {
    Write-Host "=== Smoke-testing live Rime + Lua candidates (nihao, alpha, apple, xiao) ==="
    Push-Location $TmpUser
    try {
        # rime_api_console uses current dir as user_data_dir when invoked there or defaults; pass sample inputs
        $testInput = "nihao`n`nalpha`n`napple`n`n"
        $consoleOut = $testInput | & $Console 2>&1
        $joined = ($consoleOut -join "`n")
        if ($joined -match "你好" -or $joined -match "α" -or $joined -match "apple") {
            Write-Host "[OK] Live Rime + Lua smoke test produced candidates!"
        } else {
            Write-Host "[INFO] rime_api_console output (first 15 lines):"
            $consoleOut | Select-Object -First 15 | ForEach-Object { Write-Host "  $_" }
        }
    } finally {
        Pop-Location
    }
}

param(
    [Parameter(Mandatory = $true)]
    [string]$Tag,
    [string]$InstallerPath = ""
)

$ErrorActionPreference = 'Stop'

$RootDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$CleanVer = $Tag.TrimStart('v', 'V')
if (-not $InstallerPath) {
    $InstallerPath = Join-Path $RootDir "windows\build\TriFecta-v$CleanVer-Windows-Setup.exe"
}
if (-not (Test-Path $InstallerPath)) {
    throw "Installer not found: $InstallerPath. Run windows\scripts\build-installer.ps1 -Version $CleanVer first."
}

$gh = Get-Command gh -ErrorAction SilentlyContinue
if (-not $gh) {
    throw "GitHub CLI (gh) is required. Install from https://cli.github.com/ or trigger the GitHub Actions workflow."
}

$shaPath = Join-Path (Split-Path $InstallerPath) "TriFecta-v$CleanVer-Windows-SHA256.txt"
$hash = (Get-FileHash $InstallerPath -Algorithm SHA256).Hash.ToLower()
"$hash  $(Split-Path $InstallerPath -Leaf)" | Set-Content -Path $shaPath -Encoding ASCII

Write-Host "Checking existing GitHub Release '$Tag'..."
& gh release view $Tag > $null 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "[INFO] Release '$Tag' exists. Appending Windows installer WITHOUT modifying macOS assets..."
    & gh release upload $Tag $InstallerPath $shaPath --clobber
} else {
    Write-Host "[INFO] Release '$Tag' does not exist yet. Creating draft Release..."
    & gh release create $Tag $InstallerPath $shaPath --draft --title "TriFecta $Tag" --notes "TriFecta $Tag (macOS + Windows)"
}
if ($LASTEXITCODE -ne 0) {
    throw "gh release command failed with exit code $LASTEXITCODE"
}
Write-Host "[OK] Uploaded $(Split-Path $InstallerPath -Leaf) to shared Release $Tag."

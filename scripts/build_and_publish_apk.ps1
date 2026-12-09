<#
.SYNOPSIS
    Builds the SafeTalk Android release APK and publishes it to the website.

.DESCRIPTION
    Copies the signed APK into safe_talk/public/releases, writes a SHA-256
    checksum beside it, and regenerates safe_talk/data/apk-release.json so the
    website shows the correct version, size, date, and checksum.

.PARAMETER WebsitePath
    Path to the safe_talk website repository. Defaults to the sibling folder.

.PARAMETER SkipBuild
    Reuse an existing build/app/outputs/flutter-apk/app-release.apk.

.EXAMPLE
    pwsh -File scripts/build_and_publish_apk.ps1

.EXAMPLE
    pwsh -File scripts/build_and_publish_apk.ps1 -SkipBuild
#>
[CmdletBinding()]
param(
    [string]$WebsitePath,
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$flutterRoot = Split-Path -Parent $PSScriptRoot
$appPath = Join-Path $flutterRoot "app"
if (-not $WebsitePath) {
    $WebsitePath = Join-Path (Split-Path -Parent $flutterRoot) "safe_talk"
}
$WebsitePath = (Resolve-Path $WebsitePath).Path

# --- Version ---------------------------------------------------------------
$pubspec = Get-Content (Join-Path $appPath "pubspec.yaml") -Raw
$versionMatch = [regex]::Match($pubspec, "(?m)^version:\s*([^\s#]+)")
if (-not $versionMatch.Success) {
    throw "Could not read 'version' from app/pubspec.yaml"
}

$versionParts = $versionMatch.Groups[1].Value.Split("+")
$version = $versionParts[0]
$buildNumber = if ($versionParts.Length -gt 1) { [int]$versionParts[1] } else { 0 }

# --- Signing check ---------------------------------------------------------
$keyProperties = Join-Path $appPath "android\key.properties"
if (-not $SkipBuild -and -not (Test-Path $keyProperties)) {
    Write-Warning "android\key.properties was not found. Gradle will fall back to debug signing."
}

# --- Build -----------------------------------------------------------------
if (-not $SkipBuild) {
    Push-Location $appPath
    try {
        Write-Host "Fetching Flutter packages..." -ForegroundColor Cyan
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }

        Write-Host "Building release APK..." -ForegroundColor Cyan
        flutter build apk --release
        if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed" }
    }
    finally {
        Pop-Location
    }
}

$sourceApk = Join-Path $appPath "build\app\outputs\flutter-apk\app-release.apk"
if (-not (Test-Path $sourceApk)) {
    throw "Release APK not found at $sourceApk. Run without -SkipBuild first."
}

# --- Publish ---------------------------------------------------------------
$releaseDir = Join-Path $WebsitePath "public\releases"
$dataDir = Join-Path $WebsitePath "data"
New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null

$fileName = "SafeTalk-$version.apk"
$destination = Join-Path $releaseDir $fileName
Copy-Item $sourceApk $destination -Force

$size = (Get-Item $destination).Length
$hash = (Get-FileHash $destination -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  $fileName" | Set-Content -Path "$destination.sha256" -Encoding ascii

# Remove installers from older versions so only the current one is linked.
Get-ChildItem $releaseDir -File | Where-Object {
    $_.Name -like "SafeTalk-*.apk" -and $_.Name -ne $fileName
} | Remove-Item -Force
Get-ChildItem $releaseDir -File | Where-Object {
    $_.Name -like "SafeTalk-*.apk.sha256" -and $_.Name -ne "$fileName.sha256"
} | Remove-Item -Force

$metadata = [ordered]@{
    version     = $version
    buildNumber = $buildNumber
    fileName    = $fileName
    sizeBytes   = $size
    sha256      = $hash
    builtAt     = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
}
$metadata | ConvertTo-Json | Set-Content -Path (Join-Path $dataDir "apk-release.json") -Encoding utf8

Write-Host ""
Write-Host "Published SafeTalk $version ($buildNumber)" -ForegroundColor Green
Write-Host "  APK      : $destination"
Write-Host "  Checksum : $destination.sha256"
Write-Host "  Metadata : $(Join-Path $dataDir 'apk-release.json')"
Write-Host ""
Write-Host "Next: commit the APK, checksum, and metadata, then deploy the website." -ForegroundColor Yellow

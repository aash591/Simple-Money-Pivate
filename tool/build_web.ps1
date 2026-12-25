# Build the web release with the public configuration and offline assets.
param([string]$Flutter = 'flutter')
$ErrorActionPreference = 'Stop'
$rootDirectory = Split-Path $PSScriptRoot
$settingsFile = Join-Path $rootDirectory 'secrets/.env'
$buildDefines = @()
if (Test-Path -LiteralPath $settingsFile) {
    $buildDefines = @(Get-Content -LiteralPath $settingsFile |
        Where-Object { $_ -match '^(GOOGLE_WEB_CLIENT_ID|AI_RELAY_URL)=' } |
        ForEach-Object { "--dart-define=$_" })
}
# Prefer the configured file, but allow a CI/release environment to supply the
# public OAuth client ID without editing or committing a settings file.
$hasGoogleClient = @($buildDefines | Where-Object { $_ -match '^--dart-define=GOOGLE_WEB_CLIENT_ID=\S+' }).Count -gt 0
if (-not $hasGoogleClient -and -not [string]::IsNullOrWhiteSpace($env:GOOGLE_WEB_CLIENT_ID)) {
    $buildDefines = @($buildDefines | Where-Object { $_ -notmatch '^--dart-define=GOOGLE_WEB_CLIENT_ID=' })
    $buildDefines += "--dart-define=GOOGLE_WEB_CLIENT_ID=$($env:GOOGLE_WEB_CLIENT_ID.Trim())"
    $hasGoogleClient = $true
}
if (-not $hasGoogleClient) {
    Write-Warning 'GOOGLE_WEB_CLIENT_ID is missing. This build cannot sign in to Google Drive. Configure the public web OAuth client ID before deploying a sync-enabled release.'
}
Push-Location (Join-Path $rootDirectory 'app')
try {
    & $Flutter build web --wasm --no-web-resources-cdn --pwa-strategy=none @buildDefines
    if ($LASTEXITCODE -ne 0) { throw 'Flutter web build failed.' }
    & python (Join-Path $PSScriptRoot 'package_web.py')
    if ($LASTEXITCODE -ne 0) { throw 'Offline packaging failed.' }
} finally {
    Pop-Location
}

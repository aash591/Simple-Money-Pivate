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
Push-Location (Join-Path $rootDirectory 'app')
try {
    & $Flutter build web --wasm --no-web-resources-cdn --pwa-strategy=none @buildDefines
    if ($LASTEXITCODE -ne 0) { throw 'Flutter web build failed.' }
    & python (Join-Path $PSScriptRoot 'package_web.py')
    if ($LASTEXITCODE -ne 0) { throw 'Offline packaging failed.' }
} finally {
    Pop-Location
}

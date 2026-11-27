param(
    [string]$InputFolder = "$PSScriptRoot/../artifacts/recieved",
    [string]$OutputFolder = "$PSScriptRoot/../artifacts/decrypted"
)
$ErrorActionPreference = 'Stop'
$key = Join-Path $PSScriptRoot '../artifacts/collector-private.der'
if (!(Test-Path -LiteralPath $key)) { throw 'Collector private key is missing. Restore your backup.' }
New-Item -ItemType Directory -Force -Path $InputFolder | Out-Null
if (!$env:JAVA_HOME -and (Test-Path 'D:/Program Files/Android/Android Studio/jbr')) {
    $env:JAVA_HOME = 'D:/Program Files/Android/Android Studio/jbr'
}
$runner = Join-Path $PSScriptRoot 'collector-tools/build/install/collector-tools/bin/collector-tools.bat'
if (!(Test-Path -LiteralPath $runner)) {
    Push-Location $PSScriptRoot
    try { & ./gradlew.bat :collector-tools:installDist --console=plain; if ($LASTEXITCODE) { throw 'Build failed' } }
    finally { Pop-Location }
}
python "$PSScriptRoot/../artifacts/batch_decrypt.py" --runner $runner --key $key --input $InputFolder --output $OutputFolder
if ($LASTEXITCODE) { throw 'Some archives failed. Existing output files are never overwritten.' }

@echo off
setlocal

set "DECRYPT_SCRIPT=%~dp0..\smscollector\decrypt.ps1"
set "INPUT_FOLDER=%~dp0recieved"
set "OUTPUT_FOLDER=%~dp0decrypted"
set "EXIT_CODE=0"

if not exist "%DECRYPT_SCRIPT%" (
    echo Decryption script was not found: "%DECRYPT_SCRIPT%"
    set "EXIT_CODE=1"
    goto finish
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%DECRYPT_SCRIPT%" -InputFolder "%INPUT_FOLDER%" -OutputFolder "%OUTPUT_FOLDER%"
set "EXIT_CODE=%ERRORLEVEL%"

if not "%EXIT_CODE%"=="0" (
    echo.
    echo Decryption failed with exit code %EXIT_CODE%.
    goto finish
)

echo.
echo Decrypted SMS summary
echo ---------------------
powershell.exe -NoLogo -NoProfile -Command "$folders = @(Get-ChildItem -LiteralPath $env:OUTPUT_FOLDER -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d+$' } | Sort-Object { [int]$_.Name }); if ($folders.Count -eq 0) { Write-Host 'No decrypted outputs found.'; exit }; $folder = $folders[-1]; $inbox = Join-Path $folder.FullName 'inbox.jsonl'; $metadata = Join-Path $folder.FullName 'metadata.json'; $source = 'Unknown'; if (Test-Path -LiteralPath $metadata) { try { $source = (Get-Content -LiteralPath $metadata -Raw | ConvertFrom-Json).source_filename } catch {} }; $messages = if (Test-Path -LiteralPath $inbox) { (Get-Content -LiteralPath $inbox | Measure-Object -Line).Lines } else { 0 }; $size = if (Test-Path -LiteralPath $inbox) { '{0:N2} MB' -f ((Get-Item -LiteralPath $inbox).Length / 1MB) } else { 'Missing' }; Write-Host ('Archive       : ' + $source); Write-Host ('Messages      : ' + $messages); Write-Host ('File size     : ' + $size); Write-Host ('Latest output : ' + $folder.FullName); Write-Host ('Total batches : ' + $folders.Count)"

:finish
echo.
pause
exit /b %EXIT_CODE%

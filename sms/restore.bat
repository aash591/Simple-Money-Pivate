@echo off
setlocal
python "%~dp0restore_messages.py" %*
exit /b %errorlevel%

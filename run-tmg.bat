@echo off
setlocal
cd /d "%~dp0"
start "" "%~dp0run-tmg.exe" %*
exit /b %errorlevel%

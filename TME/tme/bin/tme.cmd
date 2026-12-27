@echo off
if exist "%~dp0..\..\..\node.exe" (
  "%~dp0..\..\..\node.exe" "%~dp0tme" %*
) else (
  node "%~dp0tme" %*
)

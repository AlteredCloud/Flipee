@echo off
title Flipee
if not exist "%~dp0files\install.ps1" (
  echo.
  echo  Almost there. Close this, right-click the zip, choose Extract All,
  echo  then open "Install Flipee" from the new folder.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\install.ps1"
if errorlevel 1 pause

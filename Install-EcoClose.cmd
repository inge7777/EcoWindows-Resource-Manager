@echo off
setlocal
powershell.exe -NoProfile -STA -File "%~dp0scripts\Install-EcoClose.ps1"
if errorlevel 1 (
 echo Installation failed. Review the message above.
 pause
 exit /b 1
)
pause

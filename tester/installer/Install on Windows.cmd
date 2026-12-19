@echo off
set "KIT=%~dp0"
if not exist "%KIT%install-windows.ps1" goto unzip
cd /d "%TEMP%"
rem All one line: the installer deletes this file, and Windows has already read the whole line.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%KIT%install-windows.ps1" & echo. & pause & exit

:unzip
echo Please unzip the kit first: right-click the zip and choose Extract All.
echo.
pause

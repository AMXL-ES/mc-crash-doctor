@echo off
setlocal
echo ============================================
echo   MC Crash Doctor v1.0
echo   Drag your server folder into this window
echo   and press Enter (or paste a path).
echo ============================================
set "SRV=%~1"
if "%SRV%"=="" set /p SRV=Server folder: 
set SRV=%SRV:"=%
if "%SRV%"=="" (
    echo No path given. Exit.
    pause
    exit /b 2
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0mc-crash-doctor.ps1" -ServerPath "%SRV%"
echo.
pause

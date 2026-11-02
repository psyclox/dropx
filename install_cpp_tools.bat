@echo off
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Requesting Administrator privileges...
    powershell -Command "Start-Process cmd.exe -ArgumentList '/c `\"%~f0`\"' -Verb RunAs"
    exit /b
)

title DropX - Setup Visual Studio C++ Tools
echo ========================================================
echo   DropX - Installing Visual Studio C++ Build Tools
echo ========================================================
echo.
echo Installing "Desktop development with C++" workload...
echo This may take a few minutes depending on your internet connection.
echo.

winget install --id Microsoft.VisualStudio.BuildTools --override "--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended" --accept-package-agreements --accept-source-agreements

echo.
echo ========================================================
echo   Verifying installation...
echo ========================================================
echo.
powershell -ExecutionPolicy Bypass -File .\flutter.ps1 doctor
echo.
pause

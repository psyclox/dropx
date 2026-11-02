@echo off
echo ========================================================
echo   DropX - Windows Desktop Build (.exe)
echo ========================================================
echo.
call "C:\Users\cyber\flutter\bin\flutter.bat" build windows --release
echo.
if exist "build\windows\x64\runner\Release\dropx.exe" (
    echo ========================================================
    echo [SUCCESS] Windows executable built at:
    echo %CD%\build\windows\x64\runner\Release\dropx.exe
    echo ========================================================
    echo.
    echo If Windows displays "Windows cannot access the specified device, path, or file":
    echo Double-click "fix_defender_block.bat" to apply Exploit Guard exclusions and run DropX!
    echo.
) else (
    echo [ERROR] Build failed. Ensure Visual Studio "Desktop development with C++" is installed.
)
pause

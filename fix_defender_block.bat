@echo off
setlocal EnableDelayedExpansion

:: Check for Administrative privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [INFO] Requesting Administrator privileges to unblock DropX in Windows Defender...
    powershell -Command "Start-Process cmd -ArgumentList '/c `\"%~f0`\"' -Verb RunAs"
    exit /b
)

echo ========================================================
echo   DropX - Configuring Windows Defender & Exploit Guard
echo ========================================================
echo.

echo [1/5] Adding folder exclusion for DropX...
powershell -NoProfile -Command "Add-MpPreference -ExclusionPath '%~dp0' -ErrorAction SilentlyContinue"

echo [2/5] Adding process exclusion for dropx.exe...
powershell -NoProfile -Command "Add-MpPreference -ExclusionProcess 'dropx.exe' -ErrorAction SilentlyContinue"

echo [3/5] Adding Attack Surface Reduction (ASR) exclusion...
powershell -NoProfile -Command "Add-MpPreference -AttackSurfaceReductionOnlyExclusions '%~dp0build\windows\x64\runner\Release\dropx.exe' -ErrorAction SilentlyContinue"

echo [4/5] Setting ASR Rule 01443614 to AuditMode (allows local untrusted executables)...
powershell -NoProfile -Command "Set-MpPreference -AttackSurfaceReductionRules_Ids 01443614-CD74-433A-B99E-2ECDC07BFC25 -AttackSurfaceReductionRules_Actions AuditMode -ErrorAction SilentlyContinue"

echo [5/5] Unblocking files and setting NTFS permissions...
powershell -NoProfile -Command "if (Test-Path '%~dp0build\windows\x64\runner\Release') { Get-ChildItem -Path '%~dp0build\windows\x64\runner\Release' -Recurse | Unblock-File -ErrorAction SilentlyContinue }"
if exist "%~dp0build\windows\x64\runner\Release" (
    icacls "%~dp0build\windows\x64\runner\Release" /grant "%USERNAME%:(OI)(CI)F" /T >nul 2>&1
)

echo.
echo ========================================================
echo   [SUCCESS] Windows Defender Exploit Guard is unblocked!
echo ========================================================
echo.

if exist "%~dp0build\windows\x64\runner\Release\dropx.exe" (
    echo Launching DropX...
    start "" "%~dp0build\windows\x64\runner\Release\dropx.exe"
) else (
    echo dropx.exe has not been compiled yet. Run build_windows.bat to compile.
    pause
)

$ErrorActionPreference = "Stop"

$sdkDir = "$env:LOCALAPPDATA\Android\Sdk"
$cmdlineToolsDir = "$sdkDir\cmdline-tools\latest"
$tempZip = "$env:TEMP\commandlinetools-win.zip"
$tempExtract = "$env:TEMP\cmdline-extracted"
$url = "https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip"

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  DropX - Automated Android SDK Setup" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

# Ensure base directory exists
New-Item -ItemType Directory -Force -Path $sdkDir | Out-Null

if (-not (Test-Path "$cmdlineToolsDir\bin\sdkmanager.bat")) {
    Write-Host "[1/4] Downloading Android Command-Line Tools (~150MB)..." -ForegroundColor Yellow
    Invoke-WebRequest -Uri $url -OutFile $tempZip -UseBasicParsing

    Write-Host "[2/4] Extracting Command-Line Tools..." -ForegroundColor Yellow
    if (Test-Path $tempExtract) { Remove-Item -Recurse -Force $tempExtract }
    Expand-Archive -Path $tempZip -DestinationPath $tempExtract -Force

    New-Item -ItemType Directory -Force -Path "$sdkDir\cmdline-tools" | Out-Null
    if (Test-Path $cmdlineToolsDir) { Remove-Item -Recurse -Force $cmdlineToolsDir }
    Move-Item -Path "$tempExtract\cmdline-tools" -Destination $cmdlineToolsDir

    Remove-Item -Force $tempZip -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempExtract -ErrorAction SilentlyContinue
} else {
    Write-Host "[1/4] Android Command-Line Tools already downloaded." -ForegroundColor Green
}

# Set Environment Variables
Write-Host "[3/4] Configuring Environment Variables..." -ForegroundColor Yellow
[System.Environment]::SetEnvironmentVariable("ANDROID_HOME", $sdkDir, "User")
[System.Environment]::SetEnvironmentVariable("ANDROID_SDK_ROOT", $sdkDir, "User")
$env:ANDROID_HOME = $sdkDir
$env:ANDROID_SDK_ROOT = $sdkDir

# Update PATH
$currentPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
$toolsBin = "$cmdlineToolsDir\bin"
$platTools = "$sdkDir\platform-tools"
if ($currentPath -notlike "*$toolsBin*") {
    [System.Environment]::SetEnvironmentVariable("Path", "$currentPath;$toolsBin;$platTools", "User")
}
$env:PATH = "$env:PATH;$toolsBin;$platTools"

# Install SDK packages: platform-tools, platforms;android-34, build-tools;34.0.0
Write-Host "[4/4] Installing platform-tools, build-tools 34.0.0, and android-34..." -ForegroundColor Yellow
$sdkmanager = "$cmdlineToolsDir\bin\sdkmanager.bat"

# Accept licenses
$processInfo = New-Object System.Diagnostics.ProcessStartInfo
$processInfo.FileName = $sdkmanager
$processInfo.Arguments = "--licenses"
$processInfo.UseShellExecute = $false
$processInfo.RedirectStandardInput = $true
$processInfo.RedirectStandardOutput = $true
$processInfo.RedirectStandardError = $true

$process = [System.Diagnostics.Process]::Start($processInfo)
for ($i = 0; $i -lt 50; $i++) {
    $process.StandardInput.WriteLine("y")
}
$process.StandardInput.Close()
$process.WaitForExit()

# Install required components
& $sdkmanager "platform-tools" "platforms;android-34" "build-tools;34.0.0"

# Configure Flutter
Write-Host "Configuring Flutter with Android SDK..." -ForegroundColor Cyan
& powershell -ExecutionPolicy Bypass -File "$PSScriptRoot\flutter.ps1" config --android-sdk $sdkDir

Write-Host ""
Write-Host "========================================================" -ForegroundColor Green
Write-Host "  Android SDK Setup Completed Successfully!" -ForegroundColor Green
Write-Host "========================================================" -ForegroundColor Green

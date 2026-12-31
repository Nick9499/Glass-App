# Glass Music v0.2 — Windows 11 Build Script
# Requirements:
#   - Rust toolchain (rustup, MSVC target)
#   - Qt 6.5+ for MSVC (Core, Gui, Widgets, Quick, QuickControls2, Network)
#   - CMake 3.22+ and Ninja (or Visual Studio Build Tools 2022)
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
#   Optional: pass -QtDir "C:\Qt\6.8.0\msvc2022_64"

param(
    [string]$QtDir = "",
    [string]$OutDir = "dist\windows"
)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
Set-Location $Root

if (-not $QtDir) {
    $candidates = @(
        "$env:QTDIR",
        "C:\Qt\6.8.2\msvc2022_64",
        "C:\Qt\6.8.1\msvc2022_64",
        "C:\Qt\6.8.0\msvc2022_64",
        "C:\Qt\6.7.3\msvc2022_64"
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c)) {
            $QtDir = $c
            break
        }
    }
}

if (-not $QtDir -or -not (Test-Path $QtDir)) {
    Write-Error "Qt 6 MSVC directory not found. Pass -QtDir 'C:\Qt\<version>\msvc2022_64'."
}

Write-Host "==> Building glassmusicd.exe (Rust release)..." -ForegroundColor Green
cargo build --release
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Configuring glassmusic-ui.exe (CMake + Qt 6 at $QtDir)..." -ForegroundColor Green
$BuildDir = Join-Path $Root "ui\build-win"
cmake -S (Join-Path $Root "ui") -B $BuildDir -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$QtDir"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Building glassmusic-ui.exe..." -ForegroundColor Green
cmake --build $BuildDir --config Release
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Packaging dist bundle into $OutDir..." -ForegroundColor Green
$Stage = Join-Path $Root $OutDir
New-Item -ItemType Directory -Force -Path $Stage | Out-Null

Copy-Item (Join-Path $Root "target\release\glassmusicd.exe") $Stage -Force

$UiExe = Join-Path $BuildDir "Release\glassmusic-ui.exe"
if (-not (Test-Path $UiExe)) {
    $UiExe = Join-Path $BuildDir "glassmusic-ui.exe"
}
Copy-Item $UiExe $Stage -Force

$WinDeploy = Join-Path $QtDir "bin\windeployqt.exe"
if (Test-Path $WinDeploy) {
    Write-Host "==> Running windeployqt..." -ForegroundColor Green
    & $WinDeploy --qmldir (Join-Path $Root "ui\qml") --no-translations (Join-Path $Stage "glassmusic-ui.exe")
}

$Launcher = @"
@echo off
cd /d "%~dp0"
if exist "%LOCALAPPDATA%\glassmusic\soloist.exe" (
    tasklist /FI "IMAGENAME eq soloist.exe" 2>nul | find /I "soloist.exe" >nul
    if errorlevel 1 (
        start "Glass Music Soloist" /MIN "%LOCALAPPDATA%\glassmusic\soloist.exe" -n "Glass Music (Lossless)" --integrator-name glassmusic --ws 127.0.0.1:8912 --cache-size 1024
    )
)
if exist "soloist-mdns-bridge.py" (
    if exist "%LOCALAPPDATA%\Programs\Python\Python312\pythonw.exe" (
        powershell -NoProfile -Command "if (Get-CimInstance Win32_Process | Where-Object { `$_.CommandLine -like '*soloist-mdns-bridge.py*' }) { exit 0 } else { exit 1 }" >nul 2>&1
        if errorlevel 1 (
            start "" "%LOCALAPPDATA%\Programs\Python\Python312\pythonw.exe" "%~dp0soloist-mdns-bridge.py"
        )
    )
)
tasklist /FI "IMAGENAME eq glassmusicd.exe" 2>nul | find /I "glassmusicd.exe" >nul
if errorlevel 1 (
    start "glassmusicd" /MIN glassmusicd.exe
)
timeout /t 1 /nobreak >nul
start "" glassmusic-ui.exe
"@
$BridgeSrc = Join-Path $Root "scripts\soloist-mdns-bridge.py"
if (Test-Path $BridgeSrc) {
    Copy-Item $BridgeSrc $Stage -Force
}
Set-Content -Path (Join-Path $Stage "Start-GlassMusic.bat") -Value $Launcher -Encoding ASCII

Write-Host ""
Write-Host "Done! Launch with: $OutDir\Start-GlassMusic.bat" -ForegroundColor Cyan
Write-Host "Optional Lossless: place soloist.exe in %LOCALAPPDATA%\glassmusic\soloist.exe" -ForegroundColor DarkGray

# Glass Music v0.2 — Windows 11 Build & Packaging Script
# Requirements (build machine only — end users need NOTHING installed):
#   - Rust toolchain (rustup, MSVC target)
#   - Qt 6.5+ for MSVC (Core, Gui, Widgets, Quick, QuickControls2, Network)
#   - CMake 3.22+ and Visual Studio Build Tools 2022 (C++ Desktop workload)
#   - Optional: Inno Setup 6 (iscc) to build dist\GlassMusic-Setup.exe
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
#   Optional: pass -QtDir "C:\Qt\6.8.3\msvc2022_64"

param(
    [string]$QtDir = "",
    [string]$OutDir = "dist\windows",
    [switch]$Zip
)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
Set-Location $Root

if (-not $QtDir) {
    $candidates = @(
        "$env:QTDIR",
        "C:\Qt\6.8.3\msvc2022_64",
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

Write-Host "==> Building glassmusicd.exe (Rust release, built-in mDNS bridge)..." -ForegroundColor Green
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

# Remove legacy Python bridge if present
$OldBridge = Join-Path $Stage "soloist-mdns-bridge.py"
if (Test-Path $OldBridge) { Remove-Item $OldBridge -Force }

Copy-Item (Join-Path $Root "target\release\glassmusicd.exe") $Stage -Force

$UiExe = Join-Path $BuildDir "Release\glassmusic-ui.exe"
if (-not (Test-Path $UiExe)) {
    $UiExe = Join-Path $BuildDir "glassmusic-ui.exe"
}
Copy-Item $UiExe $Stage -Force

$WinDeploy = Join-Path $QtDir "bin\windeployqt.exe"
if (Test-Path $WinDeploy) {
    Write-Host "==> Running windeployqt (--compiler-runtime)..." -ForegroundColor Green
    & $WinDeploy --release --compiler-runtime --qmldir (Join-Path $Root "ui\qml") --no-translations (Join-Path $Stage "glassmusic-ui.exe")
}

if ($Zip) {
    $ZipPath = Join-Path $Root "dist\GlassMusic-Windows-Portable.zip"
    if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
    Write-Host "==> Creating portable archive $ZipPath..." -ForegroundColor Green
    Compress-Archive -Path (Join-Path $Stage "*") -DestinationPath $ZipPath -Force
}

$Iscc = (Get-Command iscc -ErrorAction SilentlyContinue).Source
if (-not $Iscc) {
    foreach ($c in @("C:\Program Files (x86)\Inno Setup 6\ISCC.exe", "C:\Program Files\Inno Setup 6\ISCC.exe")) {
        if (Test-Path $c) { $Iscc = $c; break }
    }
}
if ($Iscc) {
    Write-Host "==> Building Windows installer with Inno Setup..." -ForegroundColor Green
    & $Iscc (Join-Path $Root "scripts\installer.iss")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} else {
    Write-Host "Note: Inno Setup (ISCC.exe) not found — skipped GlassMusic-Setup.exe." -ForegroundColor DarkGray
}

Write-Host ""
Write-Host "Done! Launch directly with: $OutDir\glassmusic-ui.exe (auto-starts glassmusicd.exe + Soloist if installed)" -ForegroundColor Cyan
Write-Host "Optional Lossless: place soloist.exe in %LOCALAPPDATA%\glassmusic\soloist.exe" -ForegroundColor DarkGray

# Glass Music

A native, Liquid Glass Spotify player built with a **zero-dependency Rust daemon** (`glassmusicd`) and a **Qt 6 / QML desktop UI** (`glassmusic-ui`).

Supports **Spotify Soloist** (true up to **24-bit / 44.1 kHz Lossless FLAC** via WebSocket push), **Spotify Web API Personal Tier** (OAuth 2.0 PKCE), **LRCLIB synced lyrics** with smooth letter-by-letter sweep and offline disk caching, **Linux (Wayland/KDE)** and **Windows 11 (DWM Acrylic + rounded corners)**.

![Now Playing](screenshots/now.png)

## Features

- **Zero-dependency Rust daemon** (`glassmusicd`): custom JSON parser, pure-Rust SHA-256 + PKCE OAuth, persistent `soloist ctl trace` WebSocket push watcher, offline lyrics disk cache, and cross-platform IPC (UNIX socket on Linux/macOS, `127.0.0.1:43822` TCP loopback on Windows).
- **Apple Music–style inline Lyrics**: dynamic blurred album-art backdrop, silky sub-pixel letter-by-letter sweep, inline `• • •` intro/interlude/outro dots, click-to-seek, and offline **Japanese Kana → Romaji** toggle (`あ Romaji`).
- **Inline Up Next Queue Drawer**: view and control upcoming tracks alongside Now Playing without leaving fullscreen.
- **Home / Library Overview**: cover-art grid for your playlists plus Recently Played tracks.
- **Audio Visualizer**: subtle pulsing waveform bars reacting to playback.
- **Playlists & Context Menu**: right-click any track row to **Add to Queue**, **Save to Liked Songs**, or **Copy Spotify Link**; create new playlists directly from the sidebar (`+`).
- **Sleep Timer & Volume Normalization**: auto-pause after 15m / 30m / 60m, configure Soloist normalization (`auto / off / quiet / normal / loud`), and automatic amber warning banner when a 90-day Soloist session has under 7 days left.
- **Mini Player**: compact always-light floating mode.
- **Windows 11 Native Polish**: `DwmSetWindowAttribute` dark mode, rounded corners, and Acrylic backdrop.

## Screenshots

| Home | Lyrics | Queue | Settings |
| --- | --- | --- | --- |
| ![Home](screenshots/home.png) | ![Lyrics](screenshots/lyrics.png) | ![Queue](screenshots/queue.png) | ![Settings](screenshots/settings.png) |

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Play / Pause |
| `←` / `→` | Seek ±5 seconds |
| `Ctrl+←` / `Ctrl+→` | Previous / Next track |
| `L` | Toggle inline Lyrics |
| `Q` | Toggle inline Queue |
| `H` | Save / Remove Like |
| `M` | Toggle Mini Player |
| `Ctrl+K` | Open Search |

## Build & Run — Linux

Requirements: Rust toolchain, CMake 3.22+, Qt 6 (Core, Gui, Widgets, Quick, QuickControls2, Network), optional `KF6WindowSystem` for Wayland blur-behind, and `curl`.

```bash
# Build Rust daemon
cargo build --release

# Build Qt 6 UI
cmake -S ui -B ui/build -DCMAKE_BUILD_TYPE=Release
cmake --build ui/build -j$(nproc)

# Run daemon and UI
./target/release/glassmusicd &
./ui/build/glassmusic-ui
```

Preview with mock data (no Spotify account needed):

```bash
./ui/build/glassmusic-ui --mock
```

## Build & Run — Windows 11

Requirements:
- [Rust (MSVC)](https://rustup.rs/)
- [Qt 6.5+ for MSVC](https://www.qt.io/download-open-source) (`msvc2022_64`)
- CMake 3.22+ and Visual Studio Build Tools 2022 (C++ Desktop workload)

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
# Or specify Qt location explicitly:
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1 -QtDir "C:\Qt\6.8.1\msvc2022_64"
```

Launch the packaged app with:

```powershell
dist\windows\Start-GlassMusic.bat
```

## Spotify Setup (OAuth PKCE — No Client Secret Required)

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and create an app.
2. Add this exact **Redirect URI**:
   ```
   http://127.0.0.1:43821/callback
   ```
3. Open **Settings** in Glass Music, paste your **Client ID**, and click **Connect Spotify**.
   Tokens are stored locally only:
   - Linux/macOS: `~/.config/glassmusic/auth.json` (`0600`)
   - Windows: `%APPDATA%\glassmusic\auth.json`

## Optional: Lossless FLAC via Spotify Soloist

If you have Spotify Soloist installed (`soloist` on Linux/macOS or `%LOCALAPPDATA%\glassmusic\soloist.exe` on Windows), run it with WebSocket control enabled on `127.0.0.1:8912`:

```bash
soloist -n "Glass Music (Lossless)" --integrator-name glassmusic --ws 127.0.0.1:8912 --cache-size 1024
```

Glass Music automatically attaches via `soloist ctl trace` for instant updates and displays live bitrate/bit-depth (e.g. `Lossless · 24-bit FLAC`).

## Security

Never commit `auth.json`, API keys (`spak_*`), or personal credentials. See `.gitignore`.

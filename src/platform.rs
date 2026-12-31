//! Cross-platform OS helpers for Linux, macOS, and Windows 11.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

#[cfg(windows)]
pub const IPC_TCP_ADDR: &str = "127.0.0.1:43822";

pub fn config_dir() -> PathBuf {
    #[cfg(windows)]
    let base = std::env::var_os("APPDATA")
        .or_else(|| std::env::var_os("LOCALAPPDATA"))
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));

    #[cfg(not(windows))]
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .unwrap_or_else(|| PathBuf::from("/tmp"));

    let dir = base.join("glassmusic");
    let _ = fs::create_dir_all(&dir);
    dir
}

pub fn cache_dir() -> PathBuf {
    #[cfg(windows)]
    let base = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));

    #[cfg(not(windows))]
    let base = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))
        .unwrap_or_else(|| PathBuf::from("/tmp"));

    let dir = base.join("glassmusic");
    let _ = fs::create_dir_all(&dir);
    dir
}

pub fn lyrics_cache_dir() -> PathBuf {
    let dir = cache_dir().join("lyrics");
    let _ = fs::create_dir_all(&dir);
    dir
}

pub fn restrict_file_perms(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
    }
    #[cfg(not(unix))]
    {
        let _ = path;
    }
}

pub fn open_url(url: &str) -> bool {
    #[cfg(target_os = "windows")]
    {
        Command::new("rundll32")
            .args(["url.dll,FileProtocolHandler", url])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok()
    }
    #[cfg(target_os = "macos")]
    {
        Command::new("open")
            .arg(url)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok()
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        Command::new("xdg-open")
            .arg(url)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok()
    }
}

pub fn find_soloist_bin() -> Option<String> {
    #[cfg(windows)]
    let candidates: Vec<PathBuf> = {
        let mut v = Vec::new();
        if let Some(la) = std::env::var_os("LOCALAPPDATA") {
            let la = PathBuf::from(la);
            v.push(la.join("glassmusic").join("soloist.exe"));
            v.push(la.join("soloist").join("soloist.exe"));
        }
        v.push(PathBuf::from("soloist.exe"));
        v
    };
    #[cfg(not(windows))]
    let candidates: Vec<PathBuf> = {
        let mut v = Vec::new();
        if let Some(h) = std::env::var_os("HOME") {
            let hp = PathBuf::from(h);
            v.push(hp.join(".local/lib/soloist/soloist"));
            v.push(hp.join(".local/bin/soloist"));
        }
        v.push(PathBuf::from("/usr/local/bin/soloist"));
        v
    };

    for c in candidates {
        if c.exists() {
            return Some(c.display().to_string());
        }
    }
    // Check PATH fallback
    let probe = if cfg!(windows) { "where" } else { "which" };
    let name = if cfg!(windows) { "soloist.exe" } else { "soloist" };
    if hide_console(
        Command::new(probe)
            .arg(name)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null()),
    )
    .status()
    .map(|s| s.success())
    .unwrap_or(false)
    {
        return Some(name.to_string());
    }
    None
}

pub fn curl_bin() -> &'static str {
    if cfg!(windows) { "curl.exe" } else { "curl" }
}

/// Prevent console window popups when spawning CLI tools on Windows.
pub fn hide_console(cmd: &mut Command) -> &mut Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

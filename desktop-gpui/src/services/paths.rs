use std::env;
use std::path::{Path, PathBuf};

/// Platform identifier matching the backend API and SQLite schema.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EpicPlatform {
    Windows,
    Mac,
}

impl EpicPlatform {
    pub fn current() -> Self {
        #[cfg(target_os = "macos")]
        {
            Self::Mac
        }
        #[cfg(not(target_os = "macos"))]
        {
            Self::Windows
        }
    }

    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Windows => "Windows",
            Self::Mac => "Mac",
        }
    }
}

/// Resolve the application's userData directory matching Electron's `app.getPath('userData')`:
/// - Windows: `%APPDATA%\egdata.app`
/// - macOS: `~/Library/Application Support/egdata.app`
/// - Overridable via `EGDATA_USER_DATA_DIR` or `--user-data-dir=<path>` for isolated testing.
pub fn resolve_user_data_dir() -> PathBuf {
    for arg in env::args().skip(1) {
        if let Some(dir) = arg.strip_prefix("--user-data-dir=")
            && !dir.trim().is_empty()
        {
            return PathBuf::from(dir);
        }
    }
    if let Ok(dir) = env::var("EGDATA_USER_DATA_DIR")
        && !dir.trim().is_empty()
    {
        return PathBuf::from(dir);
    }

    #[cfg(target_os = "windows")]
    {
        if let Ok(appdata) = env::var("APPDATA")
            && !appdata.trim().is_empty()
        {
            return PathBuf::from(appdata).join("egdata.app");
        }
    }

    #[cfg(target_os = "macos")]
    {
        if let Ok(home) = env::var("HOME")
            && !home.trim().is_empty()
        {
            return PathBuf::from(home)
                .join("Library")
                .join("Application Support")
                .join("egdata.app");
        }
    }

    directories::BaseDirs::new()
        .map(|d| d.config_dir().join("egdata.app"))
        .unwrap_or_else(|| PathBuf::from(".egdata-app"))
}

/// Default Epic Games Launcher legacy `.item` manifests directory.
pub fn resolve_default_manifest_dir(platform: EpicPlatform) -> PathBuf {
    match platform {
        EpicPlatform::Windows => {
            if let Ok(pd) = env::var("ProgramData").or_else(|_| env::var("PROGRAMDATA")) {
                let path = PathBuf::from(&pd);
                if path.is_absolute() {
                    return path
                        .join("Epic")
                        .join("EpicGamesLauncher")
                        .join("Data")
                        .join("Manifests");
                }
            }
            PathBuf::from(r"C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests")
        }
        EpicPlatform::Mac => {
            if let Ok(home) = env::var("HOME") {
                let path = PathBuf::from(&home);
                if path.is_absolute() {
                    return path
                        .join("Library")
                        .join("Application Support")
                        .join("Epic")
                        .join("EpicGamesLauncher")
                        .join("Data")
                        .join("Manifests");
                }
            }
            PathBuf::from("/Users/Shared/Epic/EpicGamesLauncher/Data/Manifests")
        }
    }
}

/// Windows Epic Games Launcher v2 installation index directory (`%LOCALAPPDATA%\com.epicgames.eglv2`).
pub fn resolve_new_launcher_dir(platform: EpicPlatform) -> Option<PathBuf> {
    if platform != EpicPlatform::Windows {
        return None;
    }
    let local_app_data = env::var("LOCALAPPDATA").ok().or_else(|| {
        env::var("USERPROFILE")
            .ok()
            .map(|p| format!(r"{p}\AppData\Local"))
    })?;
    let path = PathBuf::from(local_app_data);
    if !path.is_absolute() {
        return None;
    }
    Some(path.join("com.epicgames.eglv2"))
}

pub fn normalize_install_path(platform: EpicPlatform, raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    match platform {
        EpicPlatform::Windows => {
            let replaced = trimmed.replace('/', "\\");
            let collapsed = collapse_separators(&replaced, '\\');
            collapsed.trim_end_matches('\\').to_lowercase()
        }
        EpicPlatform::Mac => {
            let collapsed = collapse_separators(trimmed, '/');
            collapsed.trim_end_matches('/').to_lowercase()
        }
    }
}

fn collapse_separators(input: &str, sep: char) -> String {
    let mut out = String::with_capacity(input.len());
    let mut prev_sep = false;
    for (idx, ch) in input.chars().enumerate() {
        if ch == sep {
            // Preserve leading UNC `\\` on Windows
            if idx == 1 && sep == '\\' && prev_sep {
                out.push(ch);
            } else if !prev_sep {
                out.push(ch);
            }
            prev_sep = true;
        } else {
            out.push(ch);
            prev_sep = false;
        }
    }
    out
}

/// Check if running inside a Windows MSIX/AppX package.
pub fn is_windows_store_package() -> bool {
    #[cfg(target_os = "windows")]
    {
        // Packaged AppX apps have a Package Family Name available or live under WindowsApps.
        if let Ok(exe) = env::current_exe() {
            let lower = exe.to_string_lossy().to_lowercase();
            if lower.contains("\\windowsapps\\") {
                return true;
            }
        }
        false
    }
    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

pub fn is_packaged_build() -> bool {
    !cfg!(debug_assertions)
}

pub fn user_home_prefix() -> Option<String> {
    directories::UserDirs::new().map(|d| d.home_dir().to_string_lossy().into_owned())
}

pub fn redact_user_prefix(path: &Path) -> String {
    let text = path.to_string_lossy().into_owned();
    if let Some(home) = user_home_prefix() {
        if let Some(rest) = text.strip_prefix(&home) {
            return format!("~{rest}");
        }
    }
    text
}

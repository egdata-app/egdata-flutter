use super::paths::{is_packaged_build, is_windows_store_package};

pub fn launch_at_startup_available() -> bool {
    is_packaged_build()
        && !is_windows_store_package()
        && (cfg!(target_os = "windows") || cfg!(target_os = "macos"))
}

pub fn is_launch_at_startup_enabled() -> bool {
    if !launch_at_startup_available() {
        return false;
    }

    #[cfg(target_os = "windows")]
    {
        use winreg::RegKey;
        use winreg::enums::HKEY_CURRENT_USER;

        let hkcu = RegKey::predef(HKEY_CURRENT_USER);
        if let Ok(run) = hkcu.open_subkey(r"Software\Microsoft\Windows\CurrentVersion\Run") {
            if let Ok(val) = run.get_value::<String, _>("egdata.app") {
                return !val.trim().is_empty();
            }
        }
        false
    }

    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

pub fn set_launch_at_startup(enabled: bool) -> anyhow::Result<()> {
    if !launch_at_startup_available() {
        anyhow::bail!("Launch at startup is unavailable in this build.");
    }

    #[cfg(target_os = "windows")]
    {
        use winreg::RegKey;
        use winreg::enums::{HKEY_CURRENT_USER, KEY_WRITE};

        let hkcu = RegKey::predef(HKEY_CURRENT_USER);
        let run =
            hkcu.open_subkey_with_flags(r"Software\Microsoft\Windows\CurrentVersion\Run", KEY_WRITE)?;
        if enabled {
            let exe = std::env::current_exe()?;
            let cmd = format!("\"{}\" --hidden", exe.display());
            run.set_value("egdata.app", &cmd)?;
        } else {
            let _ = run.delete_value("egdata.app");
        }
        Ok(())
    }

    #[cfg(not(target_os = "windows"))]
    {
        let _ = enabled;
        Ok(())
    }
}

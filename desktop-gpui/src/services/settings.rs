use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UpdateChannel {
    Stable,
    Beta,
}

impl Default for UpdateChannel {
    fn default() -> Self {
        Self::Stable
    }
}

impl UpdateChannel {
    pub fn label(&self) -> &'static str {
        match self {
            Self::Stable => "Stable",
            Self::Beta => "Beta",
        }
    }
}

pub const UPLOAD_INTERVAL_OPTIONS: &[(u32, &str)] = &[
    (60, "Every hour"),
    (180, "Every 3 hours"),
    (360, "Every 6 hours"),
    (720, "Every 12 hours"),
    (1_440, "Every 24 hours"),
    (4_320, "Every 3 days"),
    (10_080, "Every 7 days"),
];

pub fn upload_interval_label(minutes: u32) -> &'static str {
    UPLOAD_INTERVAL_OPTIONS
        .iter()
        .find(|(m, _)| *m == minutes)
        .map(|(_, label)| *label)
        .unwrap_or("Every 6 hours")
}

pub fn valid_upload_interval(minutes: u32) -> u32 {
    if UPLOAD_INTERVAL_OPTIONS.iter().any(|(m, _)| *m == minutes) {
        minutes
    } else {
        360
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowBoundsRecord {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowStateRecord {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub bounds: Option<WindowBoundsRecord>,
    #[serde(default)]
    pub maximized: bool,
}

/// Compatible with Electron's `settings.v1.json` (version 4) so upgrading preserves all settings.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StoredPreferences {
    #[serde(default)]
    pub contribution_consent: bool,
    #[serde(default = "default_true")]
    pub automatic_uploads_enabled: bool,
    #[serde(default = "default_local_interval")]
    pub automatic_local_upload_interval_minutes: u32,
    #[serde(default = "default_cloud_interval")]
    pub automatic_cloud_upload_interval_minutes: u32,
    #[serde(default)]
    pub include_paths_in_diagnostics: bool,
    #[serde(default)]
    pub update_channel: UpdateChannel,
    #[serde(default = "default_true")]
    pub automatically_check_for_updates: bool,
    #[serde(default = "default_true")]
    pub automatically_scan_windows_drives: bool,
    #[serde(default)]
    pub launch_at_startup: bool,
    /// Present in GPUI builds; if a user upgrades from Electron v1.4.x where
    /// `settings.v1.json` already exists on disk, we treat onboarding as completed!
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub onboarding_complete: Option<bool>,
}

fn default_true() -> bool {
    true
}

fn default_local_interval() -> u32 {
    360
}

fn default_cloud_interval() -> u32 {
    1_440
}

impl Default for StoredPreferences {
    fn default() -> Self {
        Self {
            contribution_consent: false,
            automatic_uploads_enabled: true,
            automatic_local_upload_interval_minutes: 360,
            automatic_cloud_upload_interval_minutes: 1_440,
            include_paths_in_diagnostics: false,
            update_channel: UpdateChannel::Stable,
            automatically_check_for_updates: true,
            automatically_scan_windows_drives: true,
            launch_at_startup: false,
            onboarding_complete: Some(false),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SettingsDocument {
    pub version: u32,
    #[serde(default)]
    pub window: WindowStateRecord,
    #[serde(default)]
    pub preferences: StoredPreferences,
}

impl Default for SettingsDocument {
    fn default() -> Self {
        Self {
            version: 4,
            window: WindowStateRecord::default(),
            preferences: StoredPreferences::default(),
        }
    }
}

#[derive(Debug, Clone)]
pub struct SettingsStorage {
    file_path: PathBuf,
}

impl SettingsStorage {
    pub fn new(user_data_dir: &Path) -> Self {
        Self {
            file_path: user_data_dir.join("settings.v1.json"),
        }
    }

    pub fn load(&self) -> SettingsDocument {
        let Ok(raw) = fs::read_to_string(&self.file_path) else {
            return SettingsDocument::default();
        };
        let Ok(mut doc) = serde_json::from_str::<SettingsDocument>(&raw) else {
            return SettingsDocument::default();
        };

        // Migrate v1/v2/v3 -> v4 gracefully while preserving existing choices.
        doc.version = 4;
        doc.preferences.automatic_local_upload_interval_minutes =
            valid_upload_interval(doc.preferences.automatic_local_upload_interval_minutes);
        doc.preferences.automatic_cloud_upload_interval_minutes =
            valid_upload_interval(doc.preferences.automatic_cloud_upload_interval_minutes);

        // If upgrading from Electron (where onboarding_complete was stored in browser localStorage
        // or inferred from an existing settings.v1.json), skip re-onboarding when file existed.
        if doc.preferences.onboarding_complete.is_none() {
            doc.preferences.onboarding_complete = Some(true);
        }
        doc
    }

    pub fn save(&self, doc: &SettingsDocument) -> anyhow::Result<()> {
        if let Some(parent) = self.file_path.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut normalized = doc.clone();
        normalized.version = 4;
        let json = format!("{}\n", serde_json::to_string_pretty(&normalized)?);
        let tmp = self
            .file_path
            .with_extension(format!("json.{}.tmp", std::process::id()));
        fs::write(&tmp, json)?;
        fs::rename(&tmp, &self.file_path)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn loads_electron_v4_settings_without_losing_preferences() {
        let dir = tempdir().unwrap();
        let file = dir.path().join("settings.v1.json");
        fs::write(
            &file,
            r#"{
  "version": 4,
  "window": { "maximized": true },
  "preferences": {
    "contributionConsent": true,
    "automaticUploadsEnabled": true,
    "automaticLocalUploadIntervalMinutes": 180,
    "automaticCloudUploadIntervalMinutes": 4320,
    "includePathsInDiagnostics": true,
    "updateChannel": "beta",
    "automaticallyCheckForUpdates": false,
    "automaticallyScanWindowsDrives": false,
    "launchAtStartup": true
  }
}"#,
        )
        .unwrap();

        let storage = SettingsStorage::new(dir.path());
        let doc = storage.load();
        assert_eq!(doc.version, 4);
        assert!(doc.window.maximized);
        assert!(doc.preferences.contribution_consent);
        assert_eq!(doc.preferences.automatic_local_upload_interval_minutes, 180);
        assert_eq!(doc.preferences.automatic_cloud_upload_interval_minutes, 4320);
        assert_eq!(doc.preferences.update_channel, UpdateChannel::Beta);
        assert_eq!(doc.preferences.onboarding_complete, Some(true));
    }

    #[test]
    fn saves_and_reloads_round_trip() {
        let dir = tempdir().unwrap();
        let storage = SettingsStorage::new(dir.path());
        let mut doc = SettingsDocument::default();
        doc.preferences.contribution_consent = true;
        doc.preferences.onboarding_complete = Some(true);
        doc.preferences.update_channel = UpdateChannel::Beta;
        storage.save(&doc).unwrap();

        let reloaded = storage.load();
        assert!(reloaded.preferences.contribution_consent);
        assert_eq!(reloaded.preferences.onboarding_complete, Some(true));
        assert_eq!(reloaded.preferences.update_channel, UpdateChannel::Beta);
    }
}

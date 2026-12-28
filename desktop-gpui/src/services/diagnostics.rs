use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use chrono::Utc;
use serde::Serialize;

use super::paths::redact_user_prefix;

const MAX_LOG_BYTES: u64 = 1_048_576;
const MAX_ARCHIVES: usize = 2;

#[derive(Debug, Clone, Serialize)]
pub struct DiagnosticEntry {
    pub timestamp: String,
    pub level: String,
    pub scope: String,
    pub message: String,
}

pub struct DiagnosticLogger {
    dir: PathBuf,
    file_path: PathBuf,
    lock: Mutex<()>,
}

impl DiagnosticLogger {
    pub fn new(user_data_dir: &Path) -> Self {
        let dir = user_data_dir.join("diagnostics");
        let file_path = dir.join("egdata.log");
        Self {
            dir,
            file_path,
            lock: Mutex::new(()),
        }
    }

    pub fn log_dir(&self) -> &Path {
        &self.dir
    }

    pub fn log_location_label(&self) -> String {
        self.dir.to_string_lossy().into_owned()
    }

    pub fn info(&self, scope: &str, message: &str) {
        self.write("info", scope, message);
    }

    pub fn warn(&self, scope: &str, message: &str) {
        self.write("warn", scope, message);
    }

    pub fn error(&self, scope: &str, message: &str) {
        self.write("error", scope, message);
    }

    fn write(&self, level: &str, scope: &str, message: &str) {
        let Ok(_guard) = self.lock.lock() else {
            return;
        };
        let _ = fs::create_dir_all(&self.dir);
        if let Ok(meta) = fs::metadata(&self.file_path)
            && meta.len() >= MAX_LOG_BYTES
        {
            self.rotate();
        }
        let entry = DiagnosticEntry {
            timestamp: Utc::now().to_rfc3339(),
            level: level.into(),
            scope: redact_secrets(scope),
            message: redact_secrets(message),
        };
        if let Ok(line) = serde_json::to_string(&entry)
            && let Ok(mut f) = OpenOptions::new()
                .create(true)
                .append(true)
                .open(&self.file_path)
        {
            let _ = writeln!(f, "{line}");
        }
    }

    fn rotate(&self) {
        let oldest = PathBuf::from(format!("{}.{}", self.file_path.display(), MAX_ARCHIVES));
        let _ = fs::remove_file(oldest);
        for idx in (1..MAX_ARCHIVES).rev() {
            let from = PathBuf::from(format!("{}.{}", self.file_path.display(), idx));
            let to = PathBuf::from(format!("{}.{}", self.file_path.display(), idx + 1));
            let _ = fs::rename(from, to);
        }
        let first = PathBuf::from(format!("{}.1", self.file_path.display()));
        let _ = fs::rename(&self.file_path, first);
    }

    pub fn export_to(&self, dest: &Path, include_paths: bool) -> anyhow::Result<()> {
        let content = fs::read_to_string(&self.file_path).unwrap_or_default();
        let exported = if include_paths {
            content
        } else {
            redact_paths_in_text(&content)
        };
        fs::write(dest, exported)?;
        Ok(())
    }

    pub fn reveal_log_dir(&self) -> anyhow::Result<()> {
        fs::create_dir_all(&self.dir)?;
        open::that(&self.dir)?;
        Ok(())
    }
}

pub fn redact_secrets(input: &str) -> String {
    let mut out = input.replace(['\r', '\n', '\t'], " ");
    for token_key in [
        "authorization",
        "access_token",
        "refresh_token",
        "cookie",
        "code=",
    ] {
        if out.to_ascii_lowercase().contains(token_key) {
            out = "[redacted sensitive message]".to_string();
            break;
        }
    }
    out
}

fn redact_paths_in_text(input: &str) -> String {
    if let Some(home) = super::paths::user_home_prefix() {
        let escaped = home.replace('\\', "\\\\");
        input.replace(&home, "~").replace(&escaped, "~")
    } else {
        redact_user_prefix(Path::new("")).clear();
        input.to_string()
    }
}

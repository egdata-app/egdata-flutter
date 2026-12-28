use std::fs;
use std::path::{Path, PathBuf};

use chrono::Utc;
use rusqlite::{Connection, OptionalExtension, params};
use uuid::Uuid;

use super::paths::EpicPlatform;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ManifestConfirmation {
    Uploaded,
    AlreadyUploaded,
}

impl ManifestConfirmation {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Uploaded => "uploaded",
            Self::AlreadyUploaded => "already-uploaded",
        }
    }

    pub fn from_db(value: &str) -> Option<Self> {
        match value {
            "uploaded" => Some(Self::Uploaded),
            "already-uploaded" => Some(Self::AlreadyUploaded),
            _ => None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct KnownManifest {
    pub content_hash: String,
    pub server_manifest_hash: Option<String>,
    pub confirmation: ManifestConfirmation,
    pub first_confirmed_at: String,
    pub last_confirmed_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EpicLibraryItem {
    pub app_name: String,
    pub title: String,
    pub catalog_item_id: String,
    pub namespace: String,
    pub asset_id: String,
    pub build_version: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CloudItemState {
    Pending,
    Running,
    Uploaded,
    AlreadyPresent,
    Failed,
    Skipped,
    Cancelled,
    Removed,
}

impl CloudItemState {
    pub fn as_db_str(&self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Running => "running",
            Self::Uploaded => "uploaded",
            Self::AlreadyPresent => "alreadyUploaded",
            Self::Failed => "failed",
            Self::Skipped => "skipped",
            Self::Cancelled => "cancelled",
            Self::Removed => "removed",
        }
    }

    pub fn from_db_str(value: &str) -> Self {
        match value {
            "pending" => Self::Pending,
            "running" => Self::Running,
            "uploaded" => Self::Uploaded,
            "alreadyUploaded" | "already-uploaded" => Self::AlreadyPresent,
            "failed" => Self::Failed,
            "skipped" => Self::Skipped,
            "cancelled" => Self::Cancelled,
            "removed" => Self::Removed,
            _ => Self::Pending,
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Self::Pending => "Pending",
            Self::Running => "Running",
            Self::Uploaded => "Uploaded",
            Self::AlreadyPresent => "Already present",
            Self::Failed => "Failed",
            Self::Skipped => "Skipped",
            Self::Cancelled => "Cancelled",
            Self::Removed => "Removed",
        }
    }

    pub fn is_retryable(&self) -> bool {
        matches!(self, Self::Failed | Self::Skipped | Self::Cancelled)
    }

    pub fn is_completed(&self) -> bool {
        matches!(
            self,
            Self::Uploaded | Self::AlreadyPresent | Self::Failed | Self::Skipped | Self::Cancelled
        )
    }
}

#[derive(Debug, Clone)]
pub struct CloudQueueRecord {
    pub id: String,
    pub item: EpicLibraryItem,
    pub state: CloudItemState,
    pub attempts: u32,
    pub created_at: String,
    pub started_at: Option<String>,
    pub finished_at: Option<String>,
    pub error_code: Option<String>,
    pub message: Option<String>,
}

impl CloudQueueRecord {
    pub fn display_name(&self) -> &str {
        if self.item.title.trim().is_empty() {
            &self.item.app_name
        } else {
            &self.item.title
        }
    }

    pub fn duration_ms(&self) -> Option<u64> {
        let start = self.started_at.as_deref()?;
        let end = self.finished_at.as_deref()?;
        let s = chrono::DateTime::parse_from_rfc3339(start).ok()?;
        let e = chrono::DateTime::parse_from_rfc3339(end).ok()?;
        let diff = (e - s).num_milliseconds();
        if diff >= 0 { Some(diff as u64) } else { None }
    }
}

/// SQLite-backed manifest & cloud sync cache, schema-compatible with Electron's `manifest-cache.sqlite`.
pub struct ManifestCache {
    file_path: PathBuf,
}

impl ManifestCache {
    pub fn new(user_data_dir: &Path) -> Self {
        Self {
            file_path: user_data_dir.join("manifest-cache.v1.sqlite"),
        }
    }

    fn open(&self) -> anyhow::Result<Connection> {
        if let Some(parent) = self.file_path.parent() {
            fs::create_dir_all(parent)?;
        }
        let conn = Connection::open(&self.file_path)?;
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            CREATE TABLE IF NOT EXISTS known_manifests (
              content_hash TEXT PRIMARY KEY NOT NULL,
              server_manifest_hash TEXT,
              confirmation TEXT NOT NULL CHECK (confirmation IN ('uploaded', 'already-uploaded')),
              first_confirmed_at TEXT NOT NULL,
              last_confirmed_at TEXT NOT NULL
            ) STRICT;
            CREATE TABLE IF NOT EXISTS cloud_library (
              account_id TEXT NOT NULL,
              platform TEXT NOT NULL CHECK (platform IN ('Windows', 'Mac')),
              item_id TEXT NOT NULL,
              app_name TEXT NOT NULL,
              title TEXT NOT NULL,
              catalog_item_id TEXT NOT NULL,
              namespace TEXT NOT NULL,
              asset_id TEXT NOT NULL,
              build_version TEXT,
              state TEXT NOT NULL CHECK (
                state IN (
                  'pending', 'running', 'uploaded', 'alreadyUploaded',
                  'failed', 'skipped', 'cancelled', 'removed'
                )
              ),
              attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
              created_at TEXT NOT NULL,
              started_at TEXT,
              finished_at TEXT,
              error TEXT,
              message TEXT,
              last_seen_generation TEXT NOT NULL,
              PRIMARY KEY (account_id, platform, item_id)
            ) STRICT;
            CREATE TABLE IF NOT EXISTS cloud_library_sync (
              account_id TEXT NOT NULL,
              platform TEXT NOT NULL CHECK (platform IN ('Windows', 'Mac')),
              last_refreshed_at TEXT NOT NULL,
              PRIMARY KEY (account_id, platform)
            ) STRICT;
            PRAGMA user_version = 2;
            ",
        )?;
        Ok(conn)
    }

    pub fn initialize(&self) -> anyhow::Result<()> {
        let _ = self.open()?;
        Ok(())
    }

    pub fn find_known(&self, content_hash: &str) -> Option<KnownManifest> {
        let conn = self.open().ok()?;
        conn.query_row(
            "SELECT content_hash, server_manifest_hash, confirmation, first_confirmed_at, last_confirmed_at
             FROM known_manifests WHERE content_hash = ?1",
            params![content_hash],
            |row| {
                let conf_str: String = row.get(2)?;
                Ok(KnownManifest {
                    content_hash: row.get(0)?,
                    server_manifest_hash: row.get(1)?,
                    confirmation: ManifestConfirmation::from_db(&conf_str)
                        .unwrap_or(ManifestConfirmation::AlreadyUploaded),
                    first_confirmed_at: row.get(3)?,
                    last_confirmed_at: row.get(4)?,
                })
            },
        )
        .optional()
        .ok()
        .flatten()
    }

    pub fn confirm_manifest(
        &self,
        content_hash: &str,
        confirmation: ManifestConfirmation,
        server_manifest_hash: Option<&str>,
    ) {
        let Ok(conn) = self.open() else { return };
        let now = Utc::now().to_rfc3339();
        let _ = conn.execute(
            "INSERT INTO known_manifests (
                content_hash, server_manifest_hash, confirmation, first_confirmed_at, last_confirmed_at
             ) VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(content_hash) DO UPDATE SET
                server_manifest_hash = COALESCE(excluded.server_manifest_hash, server_manifest_hash),
                confirmation = excluded.confirmation,
                last_confirmed_at = excluded.last_confirmed_at",
            params![
                content_hash,
                server_manifest_hash,
                confirmation.as_str(),
                &now,
                &now
            ],
        );
    }

    pub fn has_cloud_snapshot(&self, account_id: &str, platform: EpicPlatform) -> bool {
        let Ok(conn) = self.open() else {
            return false;
        };
        conn.query_row(
            "SELECT 1 FROM cloud_library_sync WHERE account_id = ?1 AND platform = ?2",
            params![account_id, platform.as_str()],
            |_| Ok(true),
        )
        .optional()
        .ok()
        .flatten()
        .unwrap_or(false)
    }

    pub fn load_cloud_queue(
        &self,
        account_id: &str,
        platform: EpicPlatform,
    ) -> anyhow::Result<Vec<CloudQueueRecord>> {
        let conn = self.open()?;
        // Recover interrupted `running` rows to `pending` on load.
        conn.execute(
            "UPDATE cloud_library SET state = 'pending' WHERE account_id = ?1 AND platform = ?2 AND state = 'running'",
            params![account_id, platform.as_str()],
        )?;

        let mut stmt = conn.prepare(
            "SELECT item_id, app_name, title, catalog_item_id, namespace, asset_id,
                    build_version, state, attempts, created_at, started_at,
                    finished_at, error, message
             FROM cloud_library
             WHERE account_id = ?1 AND platform = ?2 AND state <> 'removed'
             ORDER BY title COLLATE NOCASE, item_id",
        )?;
        let rows = stmt.query_map(params![account_id, platform.as_str()], |row| {
            let state_str: String = row.get(7)?;
            Ok(CloudQueueRecord {
                id: row.get(0)?,
                item: EpicLibraryItem {
                    app_name: row.get(1)?,
                    title: row.get(2)?,
                    catalog_item_id: row.get(3)?,
                    namespace: row.get(4)?,
                    asset_id: row.get(5)?,
                    build_version: row.get(6)?,
                },
                state: CloudItemState::from_db_str(&state_str),
                attempts: row.get::<_, i64>(8)?.max(0) as u32,
                created_at: row.get(9)?,
                started_at: row.get(10)?,
                finished_at: row.get(11)?,
                error_code: row.get(12)?,
                message: row.get(13)?,
            })
        })?;

        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn reconcile_cloud_library(
        &self,
        account_id: &str,
        platform: EpicPlatform,
        items: &[EpicLibraryItem],
    ) -> anyhow::Result<Vec<CloudQueueRecord>> {
        let mut conn = self.open()?;
        let generation = Uuid::new_v4().to_string();
        let now = Utc::now().to_rfc3339();
        let tx = conn.transaction()?;

        {
            let mut upsert = tx.prepare(
                "INSERT INTO cloud_library (
                    account_id, platform, item_id, app_name, title, catalog_item_id,
                    namespace, asset_id, build_version, state, attempts, created_at,
                    started_at, finished_at, error, message, last_seen_generation
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 'pending', 0, ?10, NULL, NULL, NULL, NULL, ?11)
                 ON CONFLICT(account_id, platform, item_id) DO UPDATE SET
                    app_name = excluded.app_name,
                    title = excluded.title,
                    catalog_item_id = excluded.catalog_item_id,
                    namespace = excluded.namespace,
                    asset_id = excluded.asset_id,
                    state = CASE
                      WHEN cloud_library.state = 'removed' THEN 'removed'
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN 'pending'
                      ELSE cloud_library.state
                    END,
                    attempts = CASE
                      WHEN cloud_library.state = 'removed' THEN cloud_library.attempts
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN 0
                      ELSE cloud_library.attempts
                    END,
                    started_at = CASE
                      WHEN cloud_library.state = 'removed' THEN cloud_library.started_at
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN NULL
                      ELSE cloud_library.started_at
                    END,
                    finished_at = CASE
                      WHEN cloud_library.state = 'removed' THEN cloud_library.finished_at
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN NULL
                      ELSE cloud_library.finished_at
                    END,
                    error = CASE
                      WHEN cloud_library.state = 'removed' THEN cloud_library.error
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN NULL
                      ELSE cloud_library.error
                    END,
                    message = CASE
                      WHEN cloud_library.state = 'removed' THEN cloud_library.message
                      WHEN cloud_library.build_version IS NOT excluded.build_version THEN NULL
                      ELSE cloud_library.message
                    END,
                    build_version = excluded.build_version,
                    last_seen_generation = excluded.last_seen_generation",
            )?;

            for item in items {
                let item_id = format!(
                    "{}:{}:{}",
                    item.namespace, item.catalog_item_id, item.app_name
                );
                upsert.execute(params![
                    account_id,
                    platform.as_str(),
                    item_id,
                    item.app_name,
                    item.title,
                    item.catalog_item_id,
                    item.namespace,
                    item.asset_id,
                    item.build_version,
                    &now,
                    &generation,
                ])?;
            }
        }

        tx.execute(
            "DELETE FROM cloud_library WHERE account_id = ?1 AND platform = ?2 AND last_seen_generation <> ?3",
            params![account_id, platform.as_str(), &generation],
        )?;
        tx.execute(
            "INSERT INTO cloud_library_sync (account_id, platform, last_refreshed_at)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(account_id, platform) DO UPDATE SET last_refreshed_at = excluded.last_refreshed_at",
            params![account_id, platform.as_str(), &now],
        )?;
        tx.commit()?;

        self.load_cloud_queue(account_id, platform)
    }

    pub fn save_cloud_records(
        &self,
        account_id: &str,
        platform: EpicPlatform,
        records: &[CloudQueueRecord],
    ) {
        let Ok(mut conn) = self.open() else { return };
        let Ok(tx) = conn.transaction() else { return };
        {
            let Ok(mut stmt) = tx.prepare(
                "UPDATE cloud_library
                 SET state = ?1, attempts = ?2, started_at = ?3, finished_at = ?4, error = ?5, message = ?6, build_version = COALESCE(?7, build_version)
                 WHERE account_id = ?8 AND platform = ?9 AND item_id = ?10",
            ) else {
                return;
            };
            for r in records {
                let _ = stmt.execute(params![
                    r.state.as_db_str(),
                    r.attempts as i64,
                    r.started_at,
                    r.finished_at,
                    r.error_code,
                    r.message,
                    r.item.build_version,
                    account_id,
                    platform.as_str(),
                    r.id,
                ]);
            }
        }
        let _ = tx.commit();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn confirms_and_finds_known_manifests() {
        let dir = tempdir().unwrap();
        let cache = ManifestCache::new(dir.path());
        cache.initialize().unwrap();
        assert!(cache.find_known("abc").is_none());

        cache.confirm_manifest("abc", ManifestConfirmation::Uploaded, Some("srv1"));
        let found = cache.find_known("abc").unwrap();
        assert_eq!(found.confirmation, ManifestConfirmation::Uploaded);
        assert_eq!(found.server_manifest_hash.as_deref(), Some("srv1"));
    }

    #[test]
    fn reconciles_cloud_library_and_resets_changed_builds() {
        let dir = tempdir().unwrap();
        let cache = ManifestCache::new(dir.path());
        let item = EpicLibraryItem {
            app_name: "Fortnite".into(),
            title: "Fortnite".into(),
            catalog_item_id: "cat1".into(),
            namespace: "fn".into(),
            asset_id: "asset1".into(),
            build_version: Some("1.0".into()),
        };
        let mut records = cache
            .reconcile_cloud_library("acct1", EpicPlatform::Windows, std::slice::from_ref(&item))
            .unwrap();
        assert_eq!(records.len(), 1);
        assert_eq!(records[0].state, CloudItemState::Pending);

        records[0].state = CloudItemState::Uploaded;
        records[0].attempts = 1;
        cache.save_cloud_records("acct1", EpicPlatform::Windows, &records);

        // Same build version preserves uploaded state
        let same = cache
            .reconcile_cloud_library("acct1", EpicPlatform::Windows, std::slice::from_ref(&item))
            .unwrap();
        assert_eq!(same[0].state, CloudItemState::Uploaded);

        // Changed build version resets to pending
        let updated = EpicLibraryItem {
            build_version: Some("2.0".into()),
            ..item
        };
        let reset = cache
            .reconcile_cloud_library("acct1", EpicPlatform::Windows, &[updated])
            .unwrap();
        assert_eq!(reset[0].state, CloudItemState::Pending);
        assert_eq!(reset[0].attempts, 0);
    }
}

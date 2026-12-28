use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use chrono::Utc;
use gpui::{AsyncApp, Context, WeakEntity};
use reqwest::Client;
use tokio::runtime::Runtime;
use tokio::sync::Semaphore;

use crate::services::diagnostics::DiagnosticLogger;
use crate::services::epic_auth::{AuthStateKind, AuthStatus, EpicAuthService, run_epic_login_webview};
use crate::services::epic_cloud::{
    create_cloud_synthetic_item_json, fetch_cloud_manifest, fetch_epic_library,
};
use crate::services::local_scanner::{LocalScanSnapshot, SourceHealth, scan_local_manifests};
use crate::services::manifest_cache::{CloudItemState, CloudQueueRecord, ManifestCache};
use crate::services::paths::{EpicPlatform, resolve_user_data_dir};
use crate::services::settings::{SettingsDocument, SettingsStorage, UpdateChannel};
use crate::services::startup::{
    is_launch_at_startup_enabled, launch_at_startup_available, set_launch_at_startup,
};
use crate::services::updates::{
    UpdateDelivery, UpdateStateKind, UpdateStatus, check_for_updates,
    download_verified_windows_installer, launch_verified_installer,
};
use crate::services::uploader::{UploadOutcome, UploadPayload, upload_manifest_with_cache};
use crate::ui::components::ScrollbarState;

pub const APP_VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Route {
    Onboarding,
    Local,
    Cloud,
    Settings,
    About,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CloudFilter {
    All,
    Pending,
    Running,
    Uploaded,
    AlreadyPresent,
    Failed,
    Skipped,
    Cancelled,
}

impl CloudFilter {
    pub const ALL: &'static [CloudFilter] = &[
        Self::All,
        Self::Pending,
        Self::Running,
        Self::Uploaded,
        Self::AlreadyPresent,
        Self::Failed,
        Self::Skipped,
        Self::Cancelled,
    ];

    pub fn label(&self) -> &'static str {
        match self {
            Self::All => "All",
            Self::Pending => "Pending",
            Self::Running => "Running",
            Self::Uploaded => "Uploaded",
            Self::AlreadyPresent => "Already present",
            Self::Failed => "Failed",
            Self::Skipped => "Skipped",
            Self::Cancelled => "Cancelled",
        }
    }

    pub fn matches(&self, state: CloudItemState) -> bool {
        match self {
            Self::All => true,
            Self::Pending => state == CloudItemState::Pending,
            Self::Running => state == CloudItemState::Running,
            Self::Uploaded => state == CloudItemState::Uploaded,
            Self::AlreadyPresent => state == CloudItemState::AlreadyPresent,
            Self::Failed => state == CloudItemState::Failed,
            Self::Skipped => state == CloudItemState::Skipped,
            Self::Cancelled => state == CloudItemState::Cancelled,
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct ResultSummary {
    pub uploaded: usize,
    pub already_present: usize,
    pub skipped: usize,
    pub failed: usize,
    pub finished_at: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CloudQueueRunState {
    Idle,
    Fetching,
    Running,
    Pausing,
    Paused,
    Cancelling,
    Complete,
}

impl CloudQueueRunState {
    pub fn label(&self) -> &'static str {
        match self {
            Self::Idle => "Sync list ready",
            Self::Fetching => "Fetching library",
            Self::Running => "Contributing",
            Self::Pausing => "Finishing active items",
            Self::Paused => "Queue paused",
            Self::Cancelling => "Cancelling work",
            Self::Complete => "Sync complete",
        }
    }

    pub fn is_active(&self) -> bool {
        matches!(self, Self::Fetching | Self::Running | Self::Pausing | Self::Cancelling)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OpenDropdown {
    LocalInterval,
    CloudInterval,
    UpdateChannel,
}

pub struct AppState {
    pub route: Route,
    pub platform: EpicPlatform,
    pub user_data_dir: PathBuf,
    pub runtime: Arc<Runtime>,
    pub http: Client,
    pub logger: Arc<DiagnosticLogger>,
    pub settings_storage: SettingsStorage,
    pub settings_doc: SettingsDocument,
    pub manifest_cache: Arc<ManifestCache>,
    pub epic_auth: Arc<EpicAuthService>,

    // Onboarding
    pub onboarding_consent_checked: bool,

    // Local manifests
    pub local_snapshot: LocalScanSnapshot,
    pub local_selected_ids: HashSet<String>,
    pub local_scanning: bool,
    pub local_uploading: bool,
    pub local_last_result: Option<ResultSummary>,
    pub local_error: Option<String>,

    // Cloud manifests
    pub auth_status: AuthStatus,
    pub auth_error: Option<String>,
    pub cloud_run_state: CloudQueueRunState,
    pub cloud_records: Vec<CloudQueueRecord>,
    pub cloud_filter: CloudFilter,
    pub cloud_page: usize,
    pub cloud_selected_id: Option<String>,
    pub cloud_elapsed_ms: u64,
    pub cloud_last_result: Option<ResultSummary>,
    pub cloud_error: Option<String>,
    pub cloud_pause_flag: Arc<AtomicBool>,
    pub cloud_cancel_flag: Arc<AtomicBool>,

    // Settings
    pub launch_at_startup_available: bool,
    pub open_dropdown: Option<OpenDropdown>,
    pub settings_error: Option<String>,
    pub export_feedback: Option<String>,
    pub clear_session_feedback: Option<String>,

    // Updates & About
    pub update_status: UpdateStatus,
    pub update_error: Option<String>,
    pub confirm_install_modal: bool,

    // Scrollbar handles for every scrollable surface
    pub scroll_onboarding: ScrollbarState,
    pub scroll_local_groups: ScrollbarState,
    pub scroll_local_issues: ScrollbarState,
    pub scroll_cloud_page: ScrollbarState,
    pub scroll_cloud_table: ScrollbarState,
    pub scroll_settings: ScrollbarState,
    pub scroll_about: ScrollbarState,
}

impl AppState {
    pub fn new() -> Self {
        let platform = EpicPlatform::current();
        let user_data_dir = resolve_user_data_dir();
        let runtime = Arc::new(
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(4)
                .enable_all()
                .build()
                .expect("create tokio runtime"),
        );
        let http = Client::builder()
            .user_agent(format!("egdata.app/{APP_VERSION}"))
            .build()
            .expect("create reqwest client");
        let logger = Arc::new(DiagnosticLogger::new(&user_data_dir));
        let settings_storage = SettingsStorage::new(&user_data_dir);
        let mut settings_doc = settings_storage.load();
        let startup_avail = launch_at_startup_available();
        if startup_avail {
            settings_doc.preferences.launch_at_startup = is_launch_at_startup_enabled();
        }

        let manifest_cache = Arc::new(ManifestCache::new(&user_data_dir));
        let _ = manifest_cache.initialize();

        let epic_auth = Arc::new(EpicAuthService::new(&user_data_dir, http.clone()));
        let auth_status = epic_auth.status();

        let initial_route = if settings_doc.preferences.onboarding_complete == Some(true) {
            Route::Local
        } else {
            Route::Onboarding
        };

        let mut cloud_records = Vec::new();
        if let Some(account_id) = epic_auth.account_id() {
            if let Ok(loaded) = manifest_cache.load_cloud_queue(&account_id, platform) {
                cloud_records = loaded;
            }
        }

        let update_status =
            UpdateStatus::initial(APP_VERSION, settings_doc.preferences.update_channel);

        logger.info("lifecycle", &format!("egdata.app {APP_VERSION} GPUI initialized"));

        Self {
            route: initial_route,
            platform,
            user_data_dir,
            runtime,
            http,
            logger,
            settings_storage,
            settings_doc,
            manifest_cache,
            epic_auth,
            onboarding_consent_checked: false,
            local_snapshot: LocalScanSnapshot::default(),
            local_selected_ids: HashSet::new(),
            local_scanning: false,
            local_uploading: false,
            local_last_result: None,
            local_error: None,
            auth_status,
            auth_error: None,
            cloud_run_state: CloudQueueRunState::Idle,
            cloud_records,
            cloud_filter: CloudFilter::All,
            cloud_page: 0,
            cloud_selected_id: None,
            cloud_elapsed_ms: 0,
            cloud_last_result: None,
            cloud_error: None,
            cloud_pause_flag: Arc::new(AtomicBool::new(false)),
            cloud_cancel_flag: Arc::new(AtomicBool::new(false)),
            launch_at_startup_available: startup_avail,
            open_dropdown: None,
            settings_error: None,
            export_feedback: None,
            clear_session_feedback: None,
            update_status,
            update_error: None,
            confirm_install_modal: false,
            scroll_onboarding: ScrollbarState::new(),
            scroll_local_groups: ScrollbarState::new(),
            scroll_local_issues: ScrollbarState::new(),
            scroll_cloud_page: ScrollbarState::new(),
            scroll_cloud_table: ScrollbarState::new(),
            scroll_settings: ScrollbarState::new(),
            scroll_about: ScrollbarState::new(),
        }
    }

    pub fn navigate(&mut self, route: Route, cx: &mut Context<Self>) {
        self.route = route;
        self.open_dropdown = None;
        if route == Route::Local && self.local_snapshot.scanned_at.is_none() && !self.local_scanning
        {
            self.trigger_local_scan(cx);
        }
        cx.notify();
    }

    pub fn complete_onboarding(&mut self, consent: bool, cx: &mut Context<Self>) {
        self.settings_doc.preferences.onboarding_complete = Some(true);
        self.settings_doc.preferences.contribution_consent = consent;
        self.persist_settings();
        self.route = Route::Local;
        self.trigger_local_scan(cx);
        cx.notify();
    }

    pub fn persist_settings(&mut self) {
        if let Err(err) = self.settings_storage.save(&self.settings_doc) {
            self.settings_error = Some(format!("Failed to save settings: {err}"));
            self.logger.warn("settings", &err.to_string());
        } else {
            self.settings_error = None;
        }
    }

    pub fn can_contribute(&self) -> bool {
        self.settings_doc.preferences.contribution_consent
    }

    pub fn is_manifest_work_busy(&self) -> bool {
        self.local_scanning || self.local_uploading || self.cloud_run_state.is_active()
    }

    // -------------------------------------------------------------------------
    // Local Manifests
    // -------------------------------------------------------------------------

    pub fn trigger_local_scan(&mut self, cx: &mut Context<Self>) {
        if self.local_scanning {
            return;
        }
        self.local_scanning = true;
        self.local_error = None;
        self.local_snapshot.health = SourceHealth::Scanning;
        cx.notify();

        let platform = self.platform;
        let runtime = self.runtime.clone();
        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let result = runtime
                .spawn_blocking(move || scan_local_manifests(platform))
                .await;
            let _ = weak.update(cx, |this, cx| {
                this.local_scanning = false;
                match result {
                    Ok(snap) => {
                        this.local_snapshot = snap;
                        this.local_selected_ids.clear();
                    }
                    Err(err) => {
                        this.local_error = Some(format!("Scan failed: {err}"));
                        this.local_snapshot.health = SourceHealth::Attention;
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn toggle_local_select(&mut self, id: &str, cx: &mut Context<Self>) {
        if self.local_selected_ids.contains(id) {
            self.local_selected_ids.remove(id);
        } else {
            self.local_selected_ids.insert(id.to_string());
        }
        cx.notify();
    }

    pub fn toggle_select_all_local(&mut self, cx: &mut Context<Self>) {
        let uploadable: Vec<String> = self
            .local_snapshot
            .uploadable_items()
            .into_iter()
            .map(|i| i.id.clone())
            .collect();
        let all_selected = !uploadable.is_empty()
            && uploadable
                .iter()
                .all(|id| self.local_selected_ids.contains(id));
        if all_selected {
            self.local_selected_ids.clear();
        } else {
            self.local_selected_ids = uploadable.into_iter().collect();
        }
        cx.notify();
    }

    pub fn upload_local_ids(&mut self, ids: Vec<String>, cx: &mut Context<Self>) {
        if self.local_uploading || ids.is_empty() || !self.can_contribute() {
            return;
        }
        let items: Vec<_> = ids
            .iter()
            .filter_map(|id| self.local_snapshot.find_item(id).cloned())
            .filter(|i| i.is_uploadable())
            .collect();
        if items.is_empty() {
            return;
        }

        self.local_uploading = true;
        self.local_error = None;
        cx.notify();

        let runtime = self.runtime.clone();
        let http = self.http.clone();
        let cache = self.manifest_cache.clone();
        let platform = self.platform;
        let logger = self.logger.clone();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let summary = runtime
                .spawn(async move {
                    let mut uploaded = 0usize;
                    let mut already_present = 0usize;
                    let mut skipped = 0usize;
                    let mut failed = 0usize;

                    for item in items {
                        let Some(ref path) = item.manifest_path else {
                            skipped += 1;
                            continue;
                        };
                        let bytes = match tokio::fs::read(path).await {
                            Ok(b) => b,
                            Err(_) => {
                                failed += 1;
                                continue;
                            }
                        };
                        let payload = UploadPayload {
                            item_id: &item.id,
                            raw_item_text: &item.raw_item_text,
                            manifest_bytes: &bytes,
                            manifest_file_name: item.manifest_file_name.as_deref(),
                            installation_guid: &item.installation_guid,
                        };
                        let res = upload_manifest_with_cache(
                            &http,
                            Some(cache.as_ref()),
                            &payload,
                            platform,
                            None,
                        )
                        .await;
                        match res.outcome {
                            UploadOutcome::Uploaded => uploaded += 1,
                            UploadOutcome::AlreadyUploaded => already_present += 1,
                            UploadOutcome::Failed | UploadOutcome::Cancelled => {
                                logger.warn("local-upload", &res.message);
                                failed += 1;
                            }
                        }
                    }

                    ResultSummary {
                        uploaded,
                        already_present,
                        skipped,
                        failed,
                        finished_at: Some(Utc::now().to_rfc3339()),
                    }
                })
                .await;

            let _ = weak.update(cx, |this, cx| {
                this.local_uploading = false;
                match summary {
                    Ok(s) => {
                        this.local_last_result = Some(s);
                        this.local_selected_ids.clear();
                    }
                    Err(err) => {
                        this.local_error = Some(format!("Upload stopped: {err}"));
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    // -------------------------------------------------------------------------
    // Epic Auth & Cloud Sync
    // -------------------------------------------------------------------------

    pub fn connect_epic(&mut self, cx: &mut Context<Self>) {
        if self.auth_status.state == AuthStateKind::Connecting {
            return;
        }
        if !self.epic_auth.is_configured() {
            self.auth_error = Some("Epic sign-in is disabled in this configuration.".into());
            cx.notify();
            return;
        }
        self.auth_status.state = AuthStateKind::Connecting;
        self.auth_error = None;
        cx.notify();

        let login_url = self.epic_auth.login_url();
        let webview_dir = self.epic_auth.webview_data_dir();
        let epic_auth = self.epic_auth.clone();
        let runtime = self.runtime.clone();
        let cache = self.manifest_cache.clone();
        let platform = self.platform;
        let http = self.http.clone();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let result = runtime
                .spawn(async move {
                    let code = tokio::task::spawn_blocking(move || {
                        run_epic_login_webview(login_url, webview_dir)
                    })
                    .await??;
                    let status = epic_auth.exchange_authorization_code(&code).await?;
                    let account_id = status.account_id.clone().unwrap_or_default();
                    let records = if cache.has_cloud_snapshot(&account_id, platform) {
                        cache.load_cloud_queue(&account_id, platform)?
                    } else {
                        let library = fetch_epic_library(&http, &epic_auth, platform).await?;
                        cache.reconcile_cloud_library(&account_id, platform, &library)?
                    };
                    Ok::<_, anyhow::Error>((status, records))
                })
                .await;

            let _ = weak.update(cx, |this, cx| {
                match result {
                    Ok(Ok((status, records))) => {
                        this.auth_status = status;
                        this.cloud_records = records;
                        this.auth_error = None;
                        this.cloud_error = None;
                    }
                    Ok(Err(err)) => {
                        this.auth_status = this.epic_auth.status();
                        this.auth_error = Some(err.to_string());
                    }
                    Err(err) => {
                        this.auth_status = this.epic_auth.status();
                        this.auth_error = Some(err.to_string());
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn disconnect_epic(&mut self, cx: &mut Context<Self>) {
        self.cloud_cancel_flag.store(true, Ordering::SeqCst);
        self.epic_auth.logout();
        self.auth_status = AuthStatus::default();
        self.cloud_records.clear();
        self.cloud_selected_id = None;
        self.cloud_run_state = CloudQueueRunState::Idle;
        self.clear_session_feedback = Some("Epic session cleared.".into());
        cx.notify();
    }

    pub fn refresh_cloud_library(&mut self, cx: &mut Context<Self>) {
        if self.cloud_run_state.is_active() {
            return;
        }
        let Some(account_id) = self.epic_auth.account_id() else {
            return;
        };
        self.cloud_run_state = CloudQueueRunState::Fetching;
        self.cloud_error = None;
        cx.notify();

        let runtime = self.runtime.clone();
        let http = self.http.clone();
        let auth = self.epic_auth.clone();
        let cache = self.manifest_cache.clone();
        let platform = self.platform;

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let res = runtime
                .spawn(async move {
                    let lib = fetch_epic_library(&http, &auth, platform).await?;
                    cache.reconcile_cloud_library(&account_id, platform, &lib)
                })
                .await;

            let _ = weak.update(cx, |this, cx| {
                this.cloud_run_state = CloudQueueRunState::Idle;
                match res {
                    Ok(Ok(records)) => {
                        this.cloud_records = records;
                        this.cloud_page = 0;
                    }
                    Ok(Err(err)) => {
                        this.cloud_error = Some(err.to_string());
                        this.auth_status = this.epic_auth.status();
                    }
                    Err(err) => this.cloud_error = Some(err.to_string()),
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn start_or_resume_cloud_sync(&mut self, cx: &mut Context<Self>) {
        if !self.can_contribute() || self.cloud_run_state.is_active() {
            return;
        }
        let Some(account_id) = self.epic_auth.account_id() else {
            return;
        };

        let pending_ids: Vec<String> = self
            .cloud_records
            .iter()
            .filter(|r| r.state == CloudItemState::Pending)
            .map(|r| r.id.clone())
            .collect();
        if pending_ids.is_empty() {
            return;
        }

        self.cloud_pause_flag.store(false, Ordering::SeqCst);
        self.cloud_cancel_flag.store(false, Ordering::SeqCst);
        self.cloud_run_state = CloudQueueRunState::Running;
        self.cloud_error = None;
        cx.notify();

        let runtime = self.runtime.clone();
        let http = self.http.clone();
        let auth = self.epic_auth.clone();
        let cache = self.manifest_cache.clone();
        let platform = self.platform;
        let pause_flag = self.cloud_pause_flag.clone();
        let cancel_flag = self.cloud_cancel_flag.clone();
        let records_to_run: Vec<CloudQueueRecord> = self
            .cloud_records
            .iter()
            .filter(|r| r.state == CloudItemState::Pending)
            .cloned()
            .collect();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let started_instant = Instant::now();
            let semaphore = Arc::new(Semaphore::new(5));

            for record in records_to_run {
                if cancel_flag.load(Ordering::SeqCst) || pause_flag.load(Ordering::SeqCst) {
                    break;
                }
                let Ok(permit) = semaphore.clone().acquire_owned().await else {
                    break;
                };

                let mut running_rec = record.clone();
                running_rec.state = CloudItemState::Running;
                running_rec.attempts += 1;
                running_rec.started_at = Some(Utc::now().to_rfc3339());
                running_rec.finished_at = None;
                running_rec.error_code = None;
                running_rec.message = None;

                let running_id = running_rec.id.clone();
                let _ = weak.update(cx, |this, cx| {
                    if let Some(slot) = this.cloud_records.iter_mut().find(|r| r.id == running_id) {
                        *slot = running_rec.clone();
                    }
                    this.cloud_elapsed_ms = started_instant.elapsed().as_millis() as u64;
                    cx.notify();
                });

                let http = http.clone();
                let auth = auth.clone();
                let cache = cache.clone();
                let account_id = account_id.clone();
                let cancel_inner = cancel_flag.clone();

                let finished = runtime
                    .spawn(async move {
                        let _permit = permit;
                        if cancel_inner.load(Ordering::SeqCst) {
                            running_rec.state = CloudItemState::Cancelled;
                            running_rec.finished_at = Some(Utc::now().to_rfc3339());
                            return running_rec;
                        }
                        match fetch_cloud_manifest(&http, &auth, &running_rec.item, platform).await
                        {
                            Ok(None) => {
                                running_rec.state = CloudItemState::Skipped;
                                running_rec.error_code = Some("EPIC_MANIFEST_UNAVAILABLE".into());
                                running_rec.message =
                                    Some("No cloud manifest is available for this platform.".into());
                            }
                            Ok(Some(dl)) => {
                                if let Some(bv) = &dl.build_version {
                                    running_rec.item.build_version = Some(bv.clone());
                                }
                                let item_json = create_cloud_synthetic_item_json(
                                    &running_rec.item,
                                    dl.build_version.as_deref(),
                                    platform,
                                );
                                let fname = format!("{}.manifest", running_rec.item.asset_id);
                                let payload = UploadPayload {
                                    item_id: &running_rec.id,
                                    raw_item_text: &item_json,
                                    manifest_bytes: &dl.bytes,
                                    manifest_file_name: Some(&fname),
                                    installation_guid: &running_rec.item.asset_id,
                                };
                                let up = upload_manifest_with_cache(
                                    &http,
                                    Some(cache.as_ref()),
                                    &payload,
                                    platform,
                                    None,
                                )
                                .await;
                                match up.outcome {
                                    UploadOutcome::Uploaded => {
                                        running_rec.state = CloudItemState::Uploaded;
                                        running_rec.message = Some(up.message);
                                    }
                                    UploadOutcome::AlreadyUploaded => {
                                        running_rec.state = CloudItemState::AlreadyPresent;
                                        running_rec.message = Some(up.message);
                                    }
                                    UploadOutcome::Cancelled => {
                                        running_rec.state = CloudItemState::Cancelled;
                                        running_rec.error_code = up.error_code;
                                        running_rec.message = Some(up.message);
                                    }
                                    UploadOutcome::Failed => {
                                        running_rec.state = CloudItemState::Failed;
                                        running_rec.error_code = up.error_code;
                                        running_rec.message = Some(up.message);
                                    }
                                }
                            }
                            Err(err) => {
                                running_rec.state = CloudItemState::Failed;
                                running_rec.error_code = Some("EPIC_MANIFEST_DOWNLOAD_FAILED".into());
                                running_rec.message = Some(err.to_string());
                            }
                        }
                        running_rec.finished_at = Some(Utc::now().to_rfc3339());
                        cache.save_cloud_records(
                            &account_id,
                            platform,
                            std::slice::from_ref(&running_rec),
                        );
                        running_rec
                    })
                    .await;

                if let Ok(done_rec) = finished {
                    let done_id = done_rec.id.clone();
                    let _ = weak.update(cx, |this, cx| {
                        if let Some(slot) = this.cloud_records.iter_mut().find(|r| r.id == done_id)
                        {
                            *slot = done_rec;
                        }
                        this.cloud_elapsed_ms = started_instant.elapsed().as_millis() as u64;
                        this.recompute_cloud_summary();
                        cx.notify();
                    });
                }
            }

            let _ = weak.update(cx, |this, cx| {
                if cancel_flag.load(Ordering::SeqCst) {
                    for rec in &mut this.cloud_records {
                        if rec.state == CloudItemState::Pending {
                            rec.state = CloudItemState::Cancelled;
                        }
                    }
                    this.cloud_run_state = CloudQueueRunState::Idle;
                } else if pause_flag.load(Ordering::SeqCst) {
                    this.cloud_run_state = CloudQueueRunState::Paused;
                } else {
                    this.cloud_run_state = CloudQueueRunState::Complete;
                }
                this.recompute_cloud_summary();
                cx.notify();
            });
        })
        .detach();
    }

    pub fn pause_cloud_sync(&mut self, cx: &mut Context<Self>) {
        if self.cloud_run_state == CloudQueueRunState::Running {
            self.cloud_pause_flag.store(true, Ordering::SeqCst);
            self.cloud_run_state = CloudQueueRunState::Pausing;
            cx.notify();
        }
    }

    pub fn cancel_cloud_sync(&mut self, cx: &mut Context<Self>) {
        if self.cloud_run_state.is_active() {
            self.cloud_cancel_flag.store(true, Ordering::SeqCst);
            self.cloud_run_state = CloudQueueRunState::Cancelling;
            cx.notify();
        }
    }

    pub fn retry_cloud_items(&mut self, only_id: Option<&str>, cx: &mut Context<Self>) {
        if self.cloud_run_state.is_active() {
            return;
        }
        let mut changed = Vec::new();
        for rec in &mut self.cloud_records {
            let matches_id = only_id.map(|id| id == rec.id).unwrap_or(true);
            if matches_id && rec.state.is_retryable() {
                rec.state = CloudItemState::Pending;
                rec.error_code = None;
                rec.message = None;
                changed.push(rec.clone());
            }
        }
        if !changed.is_empty()
            && let Some(acct) = self.epic_auth.account_id()
        {
            self.manifest_cache
                .save_cloud_records(&acct, self.platform, &changed);
        }
        cx.notify();
    }

    pub fn remove_cloud_item(&mut self, id: &str, cx: &mut Context<Self>) {
        if let Some(pos) = self.cloud_records.iter().position(|r| r.id == id) {
            if self.cloud_records[pos].state == CloudItemState::Running {
                return;
            }
            let mut removed = self.cloud_records.remove(pos);
            removed.state = CloudItemState::Removed;
            if let Some(acct) = self.epic_auth.account_id() {
                self.manifest_cache.save_cloud_records(
                    &acct,
                    self.platform,
                    std::slice::from_ref(&removed),
                );
            }
            if self.cloud_selected_id.as_deref() == Some(id) {
                self.cloud_selected_id = None;
            }
            cx.notify();
        }
    }

    pub fn clear_completed_cloud_items(&mut self, cx: &mut Context<Self>) {
        if self.cloud_run_state.is_active() {
            return;
        }
        let mut removed = Vec::new();
        self.cloud_records.retain(|r| {
            if r.state == CloudItemState::Uploaded || r.state == CloudItemState::AlreadyPresent {
                let mut copy = r.clone();
                copy.state = CloudItemState::Removed;
                removed.push(copy);
                false
            } else {
                true
            }
        });
        if !removed.is_empty()
            && let Some(acct) = self.epic_auth.account_id()
        {
            self.manifest_cache
                .save_cloud_records(&acct, self.platform, &removed);
        }
        cx.notify();
    }

    fn recompute_cloud_summary(&mut self) {
        let mut s = ResultSummary {
            finished_at: Some(Utc::now().to_rfc3339()),
            ..Default::default()
        };
        for r in &self.cloud_records {
            match r.state {
                CloudItemState::Uploaded => s.uploaded += 1,
                CloudItemState::AlreadyPresent => s.already_present += 1,
                CloudItemState::Skipped => s.skipped += 1,
                CloudItemState::Failed => s.failed += 1,
                _ => {}
            }
        }
        self.cloud_last_result = Some(s);
    }

    // -------------------------------------------------------------------------
    // Settings & Diagnostics
    // -------------------------------------------------------------------------

    pub fn set_launch_at_startup_pref(&mut self, enabled: bool, cx: &mut Context<Self>) {
        match set_launch_at_startup(enabled) {
            Ok(()) => {
                self.settings_doc.preferences.launch_at_startup = enabled;
                self.persist_settings();
            }
            Err(err) => {
                self.settings_error = Some(err.to_string());
            }
        }
        cx.notify();
    }

    pub fn set_update_channel(&mut self, channel: UpdateChannel, cx: &mut Context<Self>) {
        self.settings_doc.preferences.update_channel = channel;
        self.open_dropdown = None;
        self.persist_settings();
        self.update_status = UpdateStatus::initial(APP_VERSION, channel);
        cx.notify();
    }

    pub fn open_log_location(&mut self, cx: &mut Context<Self>) {
        if let Err(err) = self.logger.reveal_log_dir() {
            self.settings_error = Some(format!("Could not open log folder: {err}"));
            cx.notify();
        }
    }

    pub fn export_diagnostics(&mut self, cx: &mut Context<Self>) {
        let include_paths = self.settings_doc.preferences.include_paths_in_diagnostics;
        let logger = self.logger.clone();
        let runtime = self.runtime.clone();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let res = runtime
                .spawn_blocking(move || {
                    let chosen = rfd::FileDialog::new()
                        .set_file_name("egdata-diagnostics.log")
                        .add_filter("Log files", &["log", "txt"])
                        .save_file();
                    match chosen {
                        Some(path) => {
                            logger.export_to(&path, include_paths)?;
                            Ok::<_, anyhow::Error>(Some(path))
                        }
                        None => Ok(None),
                    }
                })
                .await;

            let _ = weak.update(cx, |this, cx| {
                match res {
                    Ok(Ok(Some(path))) => {
                        this.export_feedback =
                            Some(format!("Diagnostics exported to {}.", path.display()));
                    }
                    Ok(Ok(None)) => {
                        this.export_feedback = Some("Export cancelled.".into());
                    }
                    Ok(Err(err)) => {
                        this.settings_error = Some(format!("Export failed: {err}"));
                    }
                    Err(err) => {
                        this.settings_error = Some(format!("Export failed: {err}"));
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    // -------------------------------------------------------------------------
    // Updates
    // -------------------------------------------------------------------------

    pub fn check_updates(&mut self, cx: &mut Context<Self>) {
        if self.update_status.delivery == UpdateDelivery::Store
            || matches!(
                self.update_status.state,
                UpdateStateKind::Checking
                    | UpdateStateKind::Downloading
                    | UpdateStateKind::Installing
            )
        {
            return;
        }
        self.update_status.state = UpdateStateKind::Checking;
        self.update_error = None;
        cx.notify();

        let http = self.http.clone();
        let channel = self.settings_doc.preferences.update_channel;
        let delivery = self.update_status.delivery;
        let runtime = self.runtime.clone();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let status = runtime
                .spawn(async move { check_for_updates(&http, APP_VERSION, channel, delivery).await })
                .await;

            let _ = weak.update(cx, |this, cx| {
                match status {
                    Ok(st) => {
                        let should_download = st.state == UpdateStateKind::Available
                            && st.delivery == UpdateDelivery::Managed;
                        this.update_status = st;
                        if should_download {
                            this.download_update(cx);
                        }
                    }
                    Err(err) => {
                        this.update_error = Some(err.to_string());
                        this.update_status.state = UpdateStateKind::Error;
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn download_update(&mut self, cx: &mut Context<Self>) {
        let (Some(tag), Some(version)) = (
            self.update_status.available_tag.clone(),
            self.update_status.available_version.clone(),
        ) else {
            return;
        };
        self.update_status.state = UpdateStateKind::Downloading;
        self.update_status.progress_percent = Some(0);
        self.update_status.message = Some(format!("Downloading egdata.app {version}…"));
        cx.notify();

        let http = self.http.clone();
        let user_data = self.user_data_dir.clone();
        let runtime = self.runtime.clone();

        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let res = runtime
                .spawn(async move {
                    download_verified_windows_installer(
                        &http,
                        &user_data,
                        APP_VERSION,
                        &tag,
                        &version,
                        |_pct| {},
                    )
                    .await
                })
                .await;

            let _ = weak.update(cx, |this, cx| {
                match res {
                    Ok(Ok((path, sha256))) => {
                        let v = this
                            .update_status
                            .available_version
                            .clone()
                            .unwrap_or_default();
                        this.update_status.state = UpdateStateKind::Downloaded;
                        this.update_status.progress_percent = Some(100);
                        this.update_status.message =
                            Some(format!("Version {v} is verified and ready to install."));
                        this.update_status.downloaded_installer_path = Some(path);
                        this.update_status.expected_sha256 = Some(sha256);
                    }
                    Ok(Err(err)) => {
                        this.update_status.state = UpdateStateKind::Error;
                        this.update_status.message = Some(err.to_string());
                        this.update_error = Some(err.to_string());
                    }
                    Err(err) => {
                        this.update_status.state = UpdateStateKind::Error;
                        this.update_error = Some(err.to_string());
                    }
                }
                cx.notify();
            });
        })
        .detach();
    }

    pub fn request_install_update(&mut self, cancel_active: bool, cx: &mut Context<Self>) {
        if self.is_manifest_work_busy() && !cancel_active {
            self.confirm_install_modal = true;
            cx.notify();
            return;
        }
        if cancel_active {
            self.cloud_cancel_flag.store(true, Ordering::SeqCst);
        }
        let (Some(path), Some(sha)) = (
            self.update_status.downloaded_installer_path.clone(),
            self.update_status.expected_sha256.clone(),
        ) else {
            return;
        };

        self.confirm_install_modal = false;
        self.update_status.state = UpdateStateKind::Installing;
        cx.notify();

        match launch_verified_installer(&path, &sha) {
            Ok(()) => {
                cx.quit();
            }
            Err(err) => {
                self.update_status.state = UpdateStateKind::Downloaded;
                self.update_error = Some(err.to_string());
                cx.notify();
            }
        }
    }

    /// Background startup tasks: automatic update check + periodic scheduled uploads.
    pub fn start_background_tasks(&mut self, cx: &mut Context<Self>) {
        if self.settings_doc.preferences.automatically_check_for_updates {
            self.check_updates(cx);
        }
        if self.route == Route::Local {
            self.trigger_local_scan(cx);
        }

        // Low-impact periodic background scheduler
        cx.spawn(async move |weak: WeakEntity<Self>, cx: &mut AsyncApp| {
            let mut last_local = Instant::now();
            loop {
                cx.background_executor().timer(Duration::from_secs(60)).await;
                let should_scan = weak
                    .update(cx, |this, cx| {
                        if !this.settings_doc.preferences.contribution_consent
                            || !this.settings_doc.preferences.automatic_uploads_enabled
                            || this.is_manifest_work_busy()
                        {
                            return false;
                        }
                        let interval = Duration::from_secs(
                            this.settings_doc
                                .preferences
                                .automatic_local_upload_interval_minutes as u64
                                * 60,
                        );
                        if last_local.elapsed() >= interval {
                            last_local = Instant::now();
                            this.trigger_local_scan(cx);
                            return true;
                        }
                        false
                    })
                    .unwrap_or(false);
                if !should_scan && weak.upgrade().is_none() {
                    break;
                }
            }
        })
        .detach();
    }
}

pub fn format_timestamp_short(iso: Option<&str>) -> String {
    let Some(raw) = iso else {
        return "No run yet".into();
    };
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(raw) {
        let local = dt.with_timezone(&chrono::Local);
        return local.format("%d %b %Y, %H:%M").to_string();
    }
    raw.to_string()
}

pub fn format_duration_ms(ms: Option<u64>) -> String {
    let Some(ms) = ms else {
        return "—".into();
    };
    if ms < 1_000 {
        format!("{ms} ms")
    } else if ms < 60_000 {
        format!("{:.1} s", ms as f64 / 1000.0)
    } else {
        let mins = ms / 60_000;
        let secs = (ms % 60_000) / 1000;
        format!("{mins}m {secs}s")
    }
}

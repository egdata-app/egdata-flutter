use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::Deserialize;
use serde_json::Value;
use sha2::{Digest, Sha256};
use uuid::Uuid;

use super::paths::{
    EpicPlatform, normalize_install_path, resolve_default_manifest_dir, resolve_new_launcher_dir,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LocalItemKind {
    Base,
    Addon,
}

#[derive(Debug, Clone)]
pub struct LocalIssue {
    pub id: String,
    pub code: String,
    pub file_name: String,
    pub message: String,
}

#[derive(Debug, Clone)]
pub struct LocalManifestItem {
    pub id: String,
    pub display_name: String,
    pub app_name: String,
    pub catalog_namespace: String,
    pub catalog_item_id: String,
    pub installation_guid: String,
    pub main_game_namespace: String,
    pub main_game_catalog_id: String,
    pub main_game_app_name: String,
    pub install_location: String,
    pub launch_executable: String,
    pub install_size: u64,
    pub kind: LocalItemKind,
    pub source_file: String,
    pub version: Option<String>,
    pub raw_item_text: String,
    pub manifest_path: Option<PathBuf>,
    pub manifest_file_name: Option<String>,
    pub issue: Option<(String, String)>,
}

impl LocalManifestItem {
    pub fn is_uploadable(&self) -> bool {
        self.manifest_path.is_some() && self.issue.is_none()
    }
}

#[derive(Debug, Clone)]
pub struct LocalManifestGroup {
    pub id: String,
    pub display_name: String,
    pub base: Option<LocalManifestItem>,
    pub addons: Vec<LocalManifestItem>,
}

impl LocalManifestGroup {
    pub fn all_items(&self) -> Vec<&LocalManifestItem> {
        let mut out = Vec::with_capacity(1 + self.addons.len());
        if let Some(base) = &self.base {
            out.push(base);
        }
        out.extend(self.addons.iter());
        out
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SourceHealth {
    Healthy,
    Attention,
    Scanning,
}

#[derive(Debug, Clone)]
pub struct LocalScanSnapshot {
    pub health: SourceHealth,
    pub source_label: String,
    pub scanned_at: Option<String>,
    pub groups: Vec<LocalManifestGroup>,
    pub issues: Vec<LocalIssue>,
}

impl Default for LocalScanSnapshot {
    fn default() -> Self {
        Self {
            health: SourceHealth::Attention,
            source_label: "Epic Launcher default manifest directory".into(),
            scanned_at: None,
            groups: Vec::new(),
            issues: Vec::new(),
        }
    }
}

impl LocalScanSnapshot {
    pub fn all_items(&self) -> Vec<&LocalManifestItem> {
        self.groups.iter().flat_map(|g| g.all_items()).collect()
    }

    pub fn uploadable_items(&self) -> Vec<&LocalManifestItem> {
        self.all_items()
            .into_iter()
            .filter(|item| item.is_uploadable())
            .collect()
    }

    pub fn find_item(&self, id: &str) -> Option<&LocalManifestItem> {
        self.all_items().into_iter().find(|item| item.id == id)
    }
}

struct DiscoveredRecord {
    source_name: String,
    raw_item_text: String,
    parsed: ParsedItem,
    exact_binary: bool,
}

struct ParsedItem {
    display_name: String,
    app_name: String,
    catalog_namespace: String,
    catalog_item_id: String,
    installation_guid: String,
    install_location: String,
    manifest_location: String,
    app_version: String,
    launch_executable: String,
    install_size: u64,
    main_game_namespace: String,
    main_game_catalog_id: String,
    main_game_app_name: String,
    app_categories: Vec<String>,
}

fn json_str(v: &Value, key: &str) -> String {
    v.get(key)
        .and_then(|x| x.as_str())
        .map(|s| s.trim().to_string())
        .unwrap_or_default()
}

fn parse_item_json(raw: &str) -> Result<ParsedItem, ()> {
    let val: Value = serde_json::from_str(raw).map_err(|_| ())?;
    if !val.is_object() {
        return Err(());
    }
    let app_categories = val
        .get("AppCategories")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|x| x.as_str().map(|s| s.trim().to_string()))
                .collect()
        })
        .unwrap_or_default();

    let install_size = val
        .get("InstallSize")
        .and_then(|v| v.as_u64())
        .unwrap_or(0);

    let app_name = json_str(&val, "AppName");
    let display_name = {
        let d = json_str(&val, "DisplayName");
        if d.is_empty() {
            if app_name.is_empty() {
                "Unnamed Epic item".to_string()
            } else {
                app_name.clone()
            }
        } else {
            d
        }
    };

    Ok(ParsedItem {
        display_name,
        app_name,
        catalog_namespace: json_str(&val, "CatalogNamespace"),
        catalog_item_id: json_str(&val, "CatalogItemId"),
        installation_guid: json_str(&val, "InstallationGuid"),
        install_location: json_str(&val, "InstallLocation"),
        manifest_location: json_str(&val, "ManifestLocation"),
        app_version: json_str(&val, "AppVersionString"),
        launch_executable: json_str(&val, "LaunchExecutable"),
        install_size,
        main_game_namespace: json_str(&val, "MainGameCatalogNamespace"),
        main_game_catalog_id: json_str(&val, "MainGameCatalogItemId"),
        main_game_app_name: json_str(&val, "MainGameAppName"),
        app_categories,
    })
}

fn valid_install_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewLauncherRecord {
    installation_id: String,
    complete: bool,
    dir: String,
    platform: String,
    namespace: String,
    item_id: String,
    artifact_id: String,
    #[serde(default)]
    version: Option<String>,
    #[serde(default)]
    pending_version: Option<String>,
    #[serde(default)]
    parent_installation_id: Option<String>,
    #[serde(default)]
    launch_command: String,
    #[serde(default)]
    launch_executable: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NewLauncherTombstone {
    installation_id: String,
    deleted: bool,
}

fn parse_new_launcher_index(text: &str) -> (Vec<DiscoveredRecord>, Vec<LocalIssue>) {
    let mut sources = Vec::new();
    let mut issues = Vec::new();
    let mut records: BTreeMap<String, NewLauncherRecord> = BTreeMap::new();

    let clean = text.strip_prefix('\u{feff}').unwrap_or(text);
    let lines: Vec<&str> = clean.lines().collect();

    let push_invalid = |issues: &mut Vec<LocalIssue>, line_no: usize| {
        issues.push(LocalIssue {
            id: Uuid::new_v4().to_string(),
            code: "LOCAL_ITEM_INVALID_JSON".into(),
            file_name: format!("installations.jsonl:{line_no}"),
            message: "The Epic installation record is invalid.".into(),
        });
    };

    let Some(header_idx) = lines.iter().position(|l| !l.trim().is_empty()) else {
        push_invalid(&mut issues, 1);
        return (sources, issues);
    };

    let header_ok = serde_json::from_str::<Value>(lines[header_idx])
        .ok()
        .and_then(|v| v.get("version")?.as_u64())
        == Some(1);
    if !header_ok {
        push_invalid(&mut issues, header_idx + 1);
        return (sources, issues);
    }

    for (idx, line) in lines.iter().enumerate().skip(header_idx + 1) {
        if line.trim().is_empty() {
            continue;
        }
        if let Ok(tomb) = serde_json::from_str::<NewLauncherTombstone>(line)
            && tomb.deleted
            && valid_install_id(&tomb.installation_id)
        {
            records.remove(&tomb.installation_id.to_lowercase());
            continue;
        }
        match serde_json::from_str::<NewLauncherRecord>(line) {
            Ok(rec)
                if valid_install_id(&rec.installation_id)
                    && !rec.dir.is_empty()
                    && !rec.namespace.is_empty()
                    && !rec.item_id.is_empty()
                    && !rec.artifact_id.is_empty()
                    && (!rec.complete || rec.version.is_some())
                    && rec
                        .parent_installation_id
                        .as_deref()
                        .map(valid_install_id)
                        .unwrap_or(true) =>
            {
                records.insert(rec.installation_id.to_lowercase(), rec);
            }
            _ => push_invalid(&mut issues, idx + 1),
        }
    }

    for rec in records.values() {
        if !rec.complete || rec.platform != "Windows" {
            continue;
        }
        let version_str = rec
            .version
            .as_deref()
            .or(rec.pending_version.as_deref())
            .unwrap_or("");
        let parent = rec
            .parent_installation_id
            .as_deref()
            .and_then(|pid| records.get(&pid.to_lowercase()));
        let manifest_path = format!(r"{}\.egstore\{}.manifest", rec.dir, rec.installation_id);
        let categories = if rec.parent_installation_id.is_some() {
            vec!["addons"]
        } else {
            vec!["games"]
        };
        let synth = serde_json::json!({
            "InstallationGuid": rec.installation_id,
            "InstallLocation": rec.dir,
            "ManifestLocation": manifest_path,
            "AppName": rec.artifact_id,
            "CatalogNamespace": rec.namespace,
            "CatalogItemId": rec.item_id,
            "AppVersionString": version_str,
            "DisplayName": rec.artifact_id,
            "BuildLabel": "Live",
            "LaunchExecutable": rec.launch_executable,
            "LaunchCommand": rec.launch_command,
            "AppCategories": categories,
            "MainGameCatalogNamespace": parent.map(|p| p.namespace.as_str()).unwrap_or(""),
            "MainGameCatalogItemId": parent.map(|p| p.item_id.as_str()).unwrap_or(""),
            "MainGameAppName": parent.map(|p| p.artifact_id.as_str()).unwrap_or(""),
        });
        let raw_item_text = synth.to_string();
        if let Ok(parsed) = parse_item_json(&raw_item_text) {
            sources.push(DiscoveredRecord {
                source_name: format!("{}.manifest", rec.installation_id),
                raw_item_text,
                parsed,
                exact_binary: true,
            });
        }
    }

    (sources, issues)
}

fn is_readable_file(path: &Path) -> Result<bool, bool> {
    match fs::metadata(path) {
        Ok(meta) if meta.is_file() => match fs::File::open(path) {
            Ok(_) => Ok(true),
            Err(err) if err.kind() == std::io::ErrorKind::PermissionDenied => Err(true),
            Err(_) => Ok(false),
        },
        Ok(_) => Ok(false),
        Err(err) if err.kind() == std::io::ErrorKind::PermissionDenied => Err(true),
        Err(_) => Ok(false),
    }
}

fn resolve_binary_manifest(parsed: &ParsedItem) -> (Option<PathBuf>, Option<String>, bool) {
    let requested = parsed.manifest_location.trim();
    if !requested.is_empty() {
        let req_path = PathBuf::from(requested);
        match is_readable_file(&req_path) {
            Ok(true) => {
                let name = req_path
                    .file_name()
                    .map(|s| s.to_string_lossy().into_owned());
                return (Some(req_path), name, false);
            }
            Err(true) => return (None, None, true),
            _ => {}
        }
        if valid_install_id(&parsed.installation_guid) {
            let candidate = req_path.join(format!("{}.manifest", parsed.installation_guid));
            match is_readable_file(&candidate) {
                Ok(true) => {
                    let name = candidate
                        .file_name()
                        .map(|s| s.to_string_lossy().into_owned());
                    return (Some(candidate), name, false);
                }
                Err(true) => return (None, None, true),
                _ => {}
            }
        }
    }

    if !parsed.install_location.is_empty() && valid_install_id(&parsed.installation_guid) {
        let candidate = PathBuf::from(&parsed.install_location)
            .join(".egstore")
            .join(format!("{}.manifest", parsed.installation_guid));
        match is_readable_file(&candidate) {
            Ok(true) => {
                let name = candidate
                    .file_name()
                    .map(|s| s.to_string_lossy().into_owned());
                return (Some(candidate), name, false);
            }
            Err(true) => return (None, None, true),
            _ => {}
        }
    }

    if !parsed.install_location.trim().is_empty() {
        let egstore = PathBuf::from(&parsed.install_location).join(".egstore");
        if let Ok(entries) = fs::read_dir(&egstore) {
            let mut manifests: Vec<PathBuf> = entries
                .filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| {
                    p.is_file()
                        && p.extension()
                            .and_then(|ext| ext.to_str())
                            .map(|ext| ext.eq_ignore_ascii_case("manifest"))
                            .unwrap_or(false)
                })
                .collect();
            manifests.sort();
            for candidate in manifests {
                match is_readable_file(&candidate) {
                    Ok(true) => {
                        let name = candidate
                            .file_name()
                            .map(|s| s.to_string_lossy().into_owned());
                        return (Some(candidate), name, false);
                    }
                    Err(true) => return (None, None, true),
                    _ => {}
                }
            }
        }
    }

    (None, None, false)
}

fn is_main_game(p: &ParsedItem) -> bool {
    let cat_match = !p.main_game_catalog_id.is_empty()
        && p.catalog_item_id
            .eq_ignore_ascii_case(&p.main_game_catalog_id);
    let app_match =
        !p.main_game_app_name.is_empty() && p.app_name.eq_ignore_ascii_case(&p.main_game_app_name);
    cat_match || app_match
}

fn is_base_game(p: &ParsedItem) -> bool {
    is_main_game(p)
        || p.app_categories
            .iter()
            .any(|c| c.eq_ignore_ascii_case("games"))
}

fn group_key(item: &LocalManifestItem, platform: EpicPlatform) -> String {
    let mn = item.main_game_namespace.trim().to_lowercase();
    let mc = item.main_game_catalog_id.trim().to_lowercase();
    let ma = item.main_game_app_name.trim().to_lowercase();
    if !mn.is_empty() && !mc.is_empty() && !ma.is_empty() {
        return format!("main:{mn}:{mc}:{ma}");
    }

    let n = item.catalog_namespace.trim().to_lowercase();
    let c = item.catalog_item_id.trim().to_lowercase();
    let a = item.app_name.trim().to_lowercase();
    if !n.is_empty() && !c.is_empty() && !a.is_empty() {
        return format!("main:{n}:{c}:{a}");
    }
    if !n.is_empty() && !c.is_empty() {
        return format!("catalog:{n}:{c}");
    }
    let norm = normalize_install_path(platform, &item.install_location);
    if !norm.is_empty() {
        return format!("path:{norm}");
    }
    let g = item.installation_guid.trim().to_lowercase();
    format!("guid:{}", if g.is_empty() { &item.id } else { &g })
}

fn compare_representative(a: &LocalManifestItem, b: &LocalManifestItem) -> std::cmp::Ordering {
    let a_main = (!a.main_game_catalog_id.is_empty()
        && a.catalog_item_id
            .eq_ignore_ascii_case(&a.main_game_catalog_id))
        || (!a.main_game_app_name.is_empty()
            && a.app_name.eq_ignore_ascii_case(&a.main_game_app_name));
    let b_main = (!b.main_game_catalog_id.is_empty()
        && b.catalog_item_id
            .eq_ignore_ascii_case(&b.main_game_catalog_id))
        || (!b.main_game_app_name.is_empty()
            && b.app_name.eq_ignore_ascii_case(&b.main_game_app_name));

    b_main
        .cmp(&a_main)
        .then_with(|| {
            (!b.launch_executable.is_empty()).cmp(&(!a.launch_executable.is_empty()))
        })
        .then_with(|| {
            (b.kind == LocalItemKind::Base).cmp(&(a.kind == LocalItemKind::Base))
        })
        .then_with(|| b.install_size.cmp(&a.install_size))
        .then_with(|| {
            a.display_name
                .to_lowercase()
                .cmp(&b.display_name.to_lowercase())
        })
}

pub fn scan_local_manifests(platform: EpicPlatform) -> LocalScanSnapshot {
    let legacy_dir = resolve_default_manifest_dir(platform);
    let new_dir = resolve_new_launcher_dir(platform);
    scan_local_manifests_in_dirs(platform, &legacy_dir, new_dir.as_deref())
}

pub fn scan_local_manifests_in_dirs(
    platform: EpicPlatform,
    legacy_dir: &Path,
    new_dir: Option<&Path>,
) -> LocalScanSnapshot {
    let mut discovered = Vec::new();
    let mut issues = Vec::new();

    // 1. Legacy .item directory
    let legacy_available = match fs::read_dir(legacy_dir) {
        Ok(entries) => {
            let mut files: Vec<(String, PathBuf)> = entries
                .filter_map(|e| e.ok())
                .filter_map(|e| {
                    let path = e.path();
                    if path.is_file()
                        && path
                            .extension()
                            .and_then(|ext| ext.to_str())
                            .map(|ext| ext.eq_ignore_ascii_case("item"))
                            .unwrap_or(false)
                    {
                        Some((e.file_name().to_string_lossy().into_owned(), path))
                    } else {
                        None
                    }
                })
                .collect();
            files.sort_by(|a, b| a.0.cmp(&b.0));

            for (file_name, path) in files {
                match fs::read_to_string(&path) {
                    Ok(raw) => match parse_item_json(&raw) {
                        Ok(parsed) => discovered.push(DiscoveredRecord {
                            source_name: file_name,
                            raw_item_text: raw,
                            parsed,
                            exact_binary: false,
                        }),
                        Err(_) => issues.push(LocalIssue {
                            id: Uuid::new_v4().to_string(),
                            code: "LOCAL_ITEM_INVALID_JSON".into(),
                            file_name,
                            message: "The Epic item file contains malformed JSON.".into(),
                        }),
                    },
                    Err(_) => issues.push(LocalIssue {
                        id: Uuid::new_v4().to_string(),
                        code: "LOCAL_ITEM_PERMISSION_DENIED".into(),
                        file_name,
                        message: "The Epic item file could not be read.".into(),
                    }),
                }
            }
            true
        }
        Err(err) => {
            if err.kind() != std::io::ErrorKind::NotFound {
                issues.push(LocalIssue {
                    id: Uuid::new_v4().to_string(),
                    code: "LOCAL_ITEM_PERMISSION_DENIED".into(),
                    file_name: legacy_dir.to_string_lossy().into_owned(),
                    message: "The Epic manifest directory could not be read.".into(),
                });
            }
            false
        }
    };

    // 2. Windows new launcher v2 installations.jsonl
    let mut new_available = false;
    if platform == EpicPlatform::Windows
        && let Some(dir) = new_dir
    {
        let index_path = dir.join("installations.jsonl");
        match fs::metadata(&index_path) {
            Ok(meta) => {
                new_available = true;
                if meta.len() > 16 * 1024 * 1024 {
                    issues.push(LocalIssue {
                        id: Uuid::new_v4().to_string(),
                        code: "LOCAL_ITEM_INVALID_JSON".into(),
                        file_name: "installations.jsonl".into(),
                        message: "The Epic installation index is too large.".into(),
                    });
                } else {
                    match fs::read_to_string(&index_path) {
                        Ok(text) => {
                            let (mut found, mut errs) = parse_new_launcher_index(&text);
                            discovered.append(&mut found);
                            issues.append(&mut errs);
                        }
                        Err(_) => issues.push(LocalIssue {
                            id: Uuid::new_v4().to_string(),
                            code: "LOCAL_ITEM_PERMISSION_DENIED".into(),
                            file_name: "installations.jsonl".into(),
                            message: "The Epic installation index could not be read.".into(),
                        }),
                    }
                }
            }
            Err(err) if err.kind() != std::io::ErrorKind::NotFound => {
                issues.push(LocalIssue {
                    id: Uuid::new_v4().to_string(),
                    code: "LOCAL_ITEM_PERMISSION_DENIED".into(),
                    file_name: "installations.jsonl".into(),
                    message: "The Epic installation index could not be read.".into(),
                });
            }
            _ => {}
        }
    }

    let directory_available = legacy_available || new_available;
    if !directory_available && issues.is_empty() {
        issues.push(LocalIssue {
            id: Uuid::new_v4().to_string(),
            code: "LOCAL_MANIFEST_DIRECTORY_MISSING".into(),
            file_name: "Manifests".into(),
            message: "The Epic manifest directory was not found.".into(),
        });
    }

    // Deduplicate identical installation/build entries (preferring legacy .item)
    let mut seen_identities = HashSet::new();
    let mut items = Vec::new();
    for disc in discovered {
        let identity = format!(
            "{}\0{}\0{}\0{}\0{}\0{}",
            disc.parsed.installation_guid.to_lowercase(),
            normalize_install_path(platform, &disc.parsed.install_location),
            disc.parsed.catalog_namespace,
            disc.parsed.catalog_item_id,
            disc.parsed.app_name,
            disc.parsed.app_version,
        );
        if !disc.parsed.installation_guid.is_empty() && !seen_identities.insert(identity) {
            continue;
        }

        let (manifest_path, manifest_file_name, denied) = if disc.exact_binary {
            let p = PathBuf::from(&disc.parsed.manifest_location);
            match is_readable_file(&p) {
                Ok(true) => {
                    let name = p.file_name().map(|s| s.to_string_lossy().into_owned());
                    (Some(p), name, false)
                }
                Err(true) => (None, None, true),
                _ => (None, None, false),
            }
        } else {
            resolve_binary_manifest(&disc.parsed)
        };

        let item_issue = if denied {
            issues.push(LocalIssue {
                id: Uuid::new_v4().to_string(),
                code: "LOCAL_ITEM_PERMISSION_DENIED".into(),
                file_name: disc.source_name.clone(),
                message: "The binary manifest could not be read.".into(),
            });
            Some((
                "LOCAL_ITEM_PERMISSION_DENIED".into(),
                "The binary manifest could not be read.".into(),
            ))
        } else if manifest_path.is_none() {
            issues.push(LocalIssue {
                id: Uuid::new_v4().to_string(),
                code: "LOCAL_BINARY_MANIFEST_MISSING".into(),
                file_name: disc.source_name.clone(),
                message: "No binary manifest was found for this item.".into(),
            });
            Some((
                "LOCAL_BINARY_MANIFEST_MISSING".into(),
                "Binary missing".into(),
            ))
        } else {
            None
        };

        let kind = if is_base_game(&disc.parsed) {
            LocalItemKind::Base
        } else {
            LocalItemKind::Addon
        };
        let version = if disc.parsed.app_version.is_empty() {
            None
        } else {
            Some(disc.parsed.app_version)
        };

        items.push(LocalManifestItem {
            id: Uuid::new_v4().to_string(),
            display_name: disc.parsed.display_name,
            app_name: disc.parsed.app_name,
            catalog_namespace: disc.parsed.catalog_namespace,
            catalog_item_id: disc.parsed.catalog_item_id,
            installation_guid: disc.parsed.installation_guid,
            main_game_namespace: disc.parsed.main_game_namespace,
            main_game_catalog_id: disc.parsed.main_game_catalog_id,
            main_game_app_name: disc.parsed.main_game_app_name,
            install_location: disc.parsed.install_location,
            launch_executable: disc.parsed.launch_executable,
            install_size: disc.parsed.install_size,
            kind,
            source_file: disc.source_name,
            version,
            raw_item_text: disc.raw_item_text,
            manifest_path,
            manifest_file_name,
            issue: item_issue,
        });
    }

    // Group base games + add-ons matching Electron's grouping.ts
    let mut base_keys_by_ns: HashMap<String, Vec<String>> = HashMap::new();
    for item in &items {
        if item.kind == LocalItemKind::Base {
            let ns = item.catalog_namespace.trim().to_lowercase();
            if !ns.is_empty() {
                base_keys_by_ns
                    .entry(ns)
                    .or_default()
                    .push(group_key(item, platform));
            }
        }
    }

    let mut buckets: HashMap<String, Vec<LocalManifestItem>> = HashMap::new();
    for item in items {
        let key = if item.kind == LocalItemKind::Addon {
            let ns = item.catalog_namespace.trim().to_lowercase();
            if let Some(keys) = base_keys_by_ns.get(&ns)
                && keys.len() == 1
            {
                keys[0].clone()
            } else {
                group_key(&item, platform)
            }
        } else {
            group_key(&item, platform)
        };
        buckets.entry(key).or_default().push(item);
    }

    let mut groups: Vec<LocalManifestGroup> = buckets
        .into_iter()
        .map(|(key, mut bucket)| {
            bucket.sort_by(compare_representative);
            let mut hasher = Sha256::new();
            hasher.update(key.as_bytes());
            let group_id = hex::encode(hasher.finalize())[..20].to_string();
            let first = bucket.remove(0);
            let display_name = first.display_name.clone();
            let (base, addons) = if first.kind == LocalItemKind::Base || bucket.is_empty() {
                (Some(first), bucket)
            } else {
                bucket.insert(0, first);
                (None, bucket)
            };
            LocalManifestGroup {
                id: group_id,
                display_name,
                base,
                addons,
            }
        })
        .collect();

    groups.sort_by(|a, b| {
        a.display_name
            .to_lowercase()
            .cmp(&b.display_name.to_lowercase())
    });

    let health = if directory_available && issues.is_empty() {
        SourceHealth::Healthy
    } else {
        SourceHealth::Attention
    };

    LocalScanSnapshot {
        health,
        source_label: "Epic Launcher default manifest directory".into(),
        scanned_at: Some(Utc::now().to_rfc3339()),
        groups,
        issues,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn scans_legacy_item_and_groups_addon_with_base_game() {
        let dir = tempdir().unwrap();
        let manifests_dir = dir.path().join("Manifests");
        let game_dir = dir.path().join("Games").join("TestGame");
        let egstore = game_dir.join(".egstore");
        fs::create_dir_all(&manifests_dir).unwrap();
        fs::create_dir_all(&egstore).unwrap();

        let base_manifest = egstore.join("BASE123.manifest");
        let addon_manifest = egstore.join("ADDON456.manifest");
        fs::write(&base_manifest, b"binary-base-manifest").unwrap();
        fs::write(&addon_manifest, b"binary-addon-manifest").unwrap();

        fs::write(
            manifests_dir.join("base.item"),
            serde_json::json!({
                "DisplayName": "Test Game",
                "AppName": "TestGameApp",
                "CatalogNamespace": "ns1",
                "CatalogItemId": "catBase",
                "InstallationGuid": "BASE123",
                "InstallLocation": game_dir.to_string_lossy(),
                "ManifestLocation": base_manifest.to_string_lossy(),
                "AppVersionString": "1.2.3",
                "AppCategories": ["games"]
            })
            .to_string(),
        )
        .unwrap();

        fs::write(
            manifests_dir.join("addon.item"),
            serde_json::json!({
                "DisplayName": "Test Game DLC",
                "AppName": "TestGameDlc",
                "CatalogNamespace": "ns1",
                "CatalogItemId": "catDlc",
                "MainGameCatalogNamespace": "ns1",
                "MainGameCatalogItemId": "catBase",
                "MainGameAppName": "TestGameApp",
                "InstallationGuid": "ADDON456",
                "InstallLocation": game_dir.to_string_lossy(),
                "ManifestLocation": addon_manifest.to_string_lossy(),
                "AppVersionString": "1.2.3-dlc",
                "AppCategories": ["addons"]
            })
            .to_string(),
        )
        .unwrap();

        let snap = scan_local_manifests_in_dirs(EpicPlatform::Windows, &manifests_dir, None);
        assert_eq!(snap.health, SourceHealth::Healthy);
        assert_eq!(snap.groups.len(), 1);
        assert_eq!(snap.groups[0].display_name, "Test Game");
        assert!(snap.groups[0].base.is_some());
        assert_eq!(snap.groups[0].addons.len(), 1);
        assert_eq!(snap.uploadable_items().len(), 2);
    }

    #[test]
    fn parses_new_launcher_incomplete_pending_version_without_errors() {
        let index = concat!(
            "{\"version\":1,\"writtenAt\":\"2026-12-19T12:11:27Z\",\"entries\":2}\n",
            "{\"installationId\":\"7C3C6919717BE4C4A52C9C939206A0EB\",\"complete\":false,\"dir\":\"K:\\\\Epic Games\\\\UE_5.9\",\"platform\":\"Windows\",\"namespace\":\"ue\",\"itemId\":\"bcb2\",\"artifactId\":\"UE_5.9\",\"pendingVersion\":\"5.9.0\"}\n",
            "{\"installationId\":\"7C3C6919717BE4C4A52C9C939206A0EB\",\"complete\":true,\"dir\":\"K:\\\\Epic Games\\\\UE_5.9\",\"platform\":\"Windows\",\"namespace\":\"ue\",\"itemId\":\"bcb2\",\"artifactId\":\"UE_5.9\",\"version\":\"5.9.0\"}\n",
            "{\"installationId\":\"D3EEF41C9CCCD2586461AEEAFDA11BFA\",\"complete\":false,\"dir\":\"K:\\\\Epic Games\\\\PendingGame\",\"platform\":\"Windows\",\"namespace\":\"ns2\",\"itemId\":\"it2\",\"artifactId\":\"PendingApp\",\"pendingVersion\":\"1.0.0\"}\n",
        );
        let (sources, issues) = parse_new_launcher_index(index);
        assert!(issues.is_empty(), "unexpected issues: {issues:?}");
        assert_eq!(sources.len(), 1);
        assert_eq!(sources[0].parsed.app_name, "UE_5.9");
        assert_eq!(sources[0].parsed.app_version, "5.9.0");
    }
}

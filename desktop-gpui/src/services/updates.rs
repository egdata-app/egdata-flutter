use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Duration;

use reqwest::Client;
use semver::Version;
use serde::Deserialize;
use sha2::{Digest, Sha256};

use super::paths::{EpicPlatform, is_packaged_build, is_windows_store_package};
use super::settings::UpdateChannel;

const GITHUB_API_ROOT: &str = "https://api.github.com/repos/egdata-app/egdata-flutter";
pub const GITHUB_RELEASES_URL: &str = "https://github.com/egdata-app/egdata-flutter/releases";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdateDelivery {
    Managed,
    Manual,
    Store,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UpdateStateKind {
    Idle,
    Checking,
    NotAvailable,
    Available,
    Downloading,
    Downloaded,
    Installing,
    Error,
}

impl UpdateStateKind {
    pub fn title(&self) -> &'static str {
        match self {
            Self::Idle => "Ready to check",
            Self::Checking => "Checking GitHub releases",
            Self::NotAvailable => "egdata.app is up to date",
            Self::Available => "Update available",
            Self::Downloading => "Downloading update",
            Self::Downloaded => "Update ready to install",
            Self::Installing => "Preparing installation",
            Self::Error => "Update status unavailable",
        }
    }
}

#[derive(Debug, Clone)]
pub struct UpdateStatus {
    pub state: UpdateStateKind,
    pub current_version: String,
    pub channel: UpdateChannel,
    pub delivery: UpdateDelivery,
    pub available_version: Option<String>,
    pub available_tag: Option<String>,
    pub progress_percent: Option<u8>,
    pub release_notes_url: Option<String>,
    pub message: Option<String>,
    pub downloaded_installer_path: Option<PathBuf>,
    pub expected_sha256: Option<String>,
}

impl UpdateStatus {
    pub fn initial(current_version: &str, channel: UpdateChannel) -> Self {
        let delivery = if is_windows_store_package() {
            UpdateDelivery::Store
        } else if EpicPlatform::current() == EpicPlatform::Windows && is_packaged_build() {
            UpdateDelivery::Managed
        } else {
            UpdateDelivery::Manual
        };

        let message = if delivery == UpdateDelivery::Store {
            Some("Updates for this installation are delivered by Microsoft Store.".into())
        } else {
            None
        };

        Self {
            state: UpdateStateKind::Idle,
            current_version: current_version.to_string(),
            channel,
            delivery,
            available_version: None,
            available_tag: None,
            progress_percent: None,
            release_notes_url: None,
            message,
            downloaded_installer_path: None,
            expected_sha256: None,
        }
    }
}

#[derive(Debug, Deserialize)]
struct GitHubAsset {
    name: String,
    size: u64,
    #[serde(default)]
    digest: Option<String>,
    browser_download_url: String,
}

#[derive(Debug, Deserialize)]
struct GitHubRelease {
    tag_name: String,
    html_url: String,
    draft: bool,
    prerelease: bool,
    assets: Vec<GitHubAsset>,
}

pub async fn check_for_updates(
    http: &Client,
    current_version: &str,
    channel: UpdateChannel,
    delivery: UpdateDelivery,
) -> UpdateStatus {
    let mut base = UpdateStatus::initial(current_version, channel);
    base.delivery = delivery;

    if delivery == UpdateDelivery::Store {
        return base;
    }

    let current = match Version::parse(current_version) {
        Ok(v) => v,
        Err(_) => {
            base.state = UpdateStateKind::Error;
            base.message = Some("The installed version is not valid SemVer.".into());
            return base;
        }
    };

    let url = match channel {
        UpdateChannel::Stable => format!("{GITHUB_API_ROOT}/releases/latest"),
        UpdateChannel::Beta => format!("{GITHUB_API_ROOT}/releases?per_page=20"),
    };

    let resp = match http
        .get(&url)
        .timeout(Duration::from_secs(15))
        .header(reqwest::header::ACCEPT, "application/vnd.github+json")
        .header("X-GitHub-Api-Version", "2026-03-10")
        .header(
            reqwest::header::USER_AGENT,
            format!("egdata.app/{current_version}"),
        )
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r,
        _ => {
            base.state = UpdateStateKind::Error;
            base.release_notes_url = Some(GITHUB_RELEASES_URL.into());
            base.message = Some("The GitHub update service could not be reached.".into());
            return base;
        }
    };

    let selected: Option<(Version, GitHubRelease)> = match channel {
        UpdateChannel::Stable => resp.json::<GitHubRelease>().await.ok().and_then(|rel| {
            if rel.draft || rel.prerelease {
                return None;
            }
            let ver = Version::parse(rel.tag_name.trim_start_matches('v')).ok()?;
            Some((ver, rel))
        }),
        UpdateChannel::Beta => resp.json::<Vec<GitHubRelease>>().await.ok().and_then(|list| {
            list.into_iter()
                .filter(|r| !r.draft)
                .filter_map(|r| {
                    let ver = Version::parse(r.tag_name.trim_start_matches('v')).ok()?;
                    Some((ver, r))
                })
                .max_by(|a, b| a.0.cmp(&b.0))
        }),
    };

    let Some((remote_ver, rel)) = selected else {
        base.state = UpdateStateKind::Error;
        base.release_notes_url = Some(GITHUB_RELEASES_URL.into());
        base.message = Some("GitHub did not return a valid published release.".into());
        return base;
    };

    base.release_notes_url = Some(rel.html_url);

    if remote_ver <= current {
        base.state = UpdateStateKind::NotAvailable;
        base.message = Some(format!(
            "Version {current_version} is up to date on the {} channel.",
            match channel {
                UpdateChannel::Stable => "stable",
                UpdateChannel::Beta => "beta",
            }
        ));
        return base;
    }

    base.state = UpdateStateKind::Available;
    base.available_version = Some(remote_ver.to_string());
    base.available_tag = Some(rel.tag_name);
    base.message = Some(if delivery == UpdateDelivery::Manual {
        format!("Version {remote_ver} is available from GitHub.")
    } else {
        format!("Version {remote_ver} is available and ready to download.")
    });
    base
}

pub async fn download_verified_windows_installer(
    http: &Client,
    user_data_dir: &Path,
    current_version: &str,
    tag: &str,
    version: &str,
    on_progress: impl Fn(u8) + Send + Sync + 'static,
) -> anyhow::Result<(PathBuf, String)> {
    let installer_name = format!("egdata-app-{version}-setup.exe");
    let checksum_name = format!("{installer_name}.sha256");

    let rel_url = format!("{GITHUB_API_ROOT}/releases/tags/{tag}");
    let rel: GitHubRelease = http
        .get(&rel_url)
        .timeout(Duration::from_secs(15))
        .header(reqwest::header::ACCEPT, "application/vnd.github+json")
        .header(
            reqwest::header::USER_AGENT,
            format!("egdata.app/{current_version}"),
        )
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let installer_asset = rel
        .assets
        .iter()
        .find(|a| a.name == installer_name)
        .ok_or_else(|| anyhow::anyhow!("Release is missing {installer_name}."))?;
    let checksum_asset = rel
        .assets
        .iter()
        .find(|a| a.name == checksum_name)
        .ok_or_else(|| anyhow::anyhow!("Release is missing {checksum_name}."))?;

    let checksum_text = http
        .get(&checksum_asset.browser_download_url)
        .timeout(Duration::from_secs(15))
        .header(
            reqwest::header::USER_AGENT,
            format!("egdata.app/{current_version}"),
        )
        .send()
        .await?
        .error_for_status()?
        .text()
        .await?;

    let expected_hash = checksum_text
        .split_whitespace()
        .next()
        .filter(|h| h.len() == 64 && h.chars().all(|c| c.is_ascii_hexdigit()))
        .map(|s| s.to_ascii_lowercase())
        .ok_or_else(|| anyhow::anyhow!("The published checksum file is malformed."))?;

    if let Some(digest) = &installer_asset.digest
        && let Some(gh_hash) = digest.strip_prefix("sha256:")
        && !gh_hash.eq_ignore_ascii_case(&expected_hash)
    {
        anyhow::bail!("The published installer checksums do not agree.");
    }

    let updates_dir = user_data_dir.join("updates").join(version);
    fs::create_dir_all(&updates_dir)?;
    let final_path = updates_dir.join(&installer_name);
    let partial_path = updates_dir.join(format!("{installer_name}.{}.partial", std::process::id()));

    let mut resp = http
        .get(&installer_asset.browser_download_url)
        .timeout(Duration::from_secs(30 * 60))
        .header(
            reqwest::header::USER_AGENT,
            format!("egdata.app/{current_version}"),
        )
        .send()
        .await?
        .error_for_status()?;

    let mut file = File::create(&partial_path)?;
    let mut hasher = Sha256::new();
    let mut received: u64 = 0;
    let total = installer_asset.size.max(1);
    let mut last_pct: u8 = 0;

    while let Some(chunk) = resp.chunk().await? {
        file.write_all(&chunk)?;
        hasher.update(&chunk);
        received += chunk.len() as u64;
        let pct = ((received * 100) / total).min(100) as u8;
        if pct != last_pct {
            last_pct = pct;
            on_progress(pct);
        }
    }
    file.sync_all()?;
    drop(file);

    let actual_hash = hex::encode(hasher.finalize());
    if actual_hash != expected_hash {
        let _ = fs::remove_file(&partial_path);
        anyhow::bail!("The downloaded installer failed SHA-256 verification.");
    }

    let _ = fs::remove_file(&final_path);
    fs::rename(&partial_path, &final_path)?;
    Ok((final_path, expected_hash))
}

pub fn launch_verified_installer(path: &Path, expected_sha256: &str) -> anyhow::Result<()> {
    let bytes = fs::read(path)?;
    let actual = hex::encode(Sha256::digest(&bytes));
    if !actual.eq_ignore_ascii_case(expected_sha256) {
        anyhow::bail!("The update installer changed after it was downloaded.");
    }
    open::that(path)?;
    Ok(())
}

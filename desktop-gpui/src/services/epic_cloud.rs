use std::collections::HashSet;
use std::time::Duration;

use reqwest::Client;
use serde_json::Value;
use url::Url;

use super::epic_auth::{EPIC_LAUNCHER_USER_AGENT, EpicAuthService};
use super::manifest_cache::EpicLibraryItem;
use super::paths::EpicPlatform;

const LIBRARY_URL: &str =
    "https://library-service.live.use1a.on.epicgames.com/library/api/public/items";
const ASSET_ROOT: &str = "https://launcher-public-service-prod06.ol.epicgames.com";
const MAX_PAGES: usize = 100;
const PAGE_LIMIT: usize = 200;
const MAX_MANIFEST_BYTES: usize = 256 * 1024 * 1024;

pub struct DownloadedCloudManifest {
    pub bytes: Vec<u8>,
    pub build_version: Option<String>,
}

async fn authorized_get_with_refresh(
    http: &Client,
    auth: &EpicAuthService,
    url: &str,
    timeout: Duration,
) -> anyhow::Result<reqwest::Response> {
    if auth.needs_refresh() {
        let _ = auth.refresh_tokens().await;
    }
    let token = auth
        .access_token()
        .ok_or_else(|| anyhow::anyhow!("Not authenticated with Epic Games."))?;

    let resp = http
        .get(url)
        .timeout(timeout)
        .header(reqwest::header::AUTHORIZATION, format!("Bearer {token}"))
        .header(reqwest::header::USER_AGENT, EPIC_LAUNCHER_USER_AGENT)
        .send()
        .await?;

    if resp.status().as_u16() == 401 {
        auth.refresh_tokens().await?;
        let refreshed = auth
            .access_token()
            .ok_or_else(|| anyhow::anyhow!("Epic session expired."))?;
        let retry = http
            .get(url)
            .timeout(timeout)
            .header(reqwest::header::AUTHORIZATION, format!("Bearer {refreshed}"))
            .header(reqwest::header::USER_AGENT, EPIC_LAUNCHER_USER_AGENT)
            .send()
            .await?;
        return Ok(retry);
    }

    Ok(resp)
}

pub async fn fetch_epic_library(
    http: &Client,
    auth: &EpicAuthService,
    platform: EpicPlatform,
) -> anyhow::Result<Vec<EpicLibraryItem>> {
    let mut items = Vec::new();
    let mut seen_keys = HashSet::new();
    let mut seen_cursors = HashSet::new();
    let mut cursor: Option<String> = None;

    for _ in 0..MAX_PAGES {
        let mut url = Url::parse(LIBRARY_URL)?;
        {
            let mut pairs = url.query_pairs_mut();
            pairs.append_pair("includeMetadata", "true");
            pairs.append_pair("platform", platform.as_str());
            pairs.append_pair("excludeNs", "ue");
            pairs.append_pair("limit", &PAGE_LIMIT.to_string());
            if let Some(ref c) = cursor {
                pairs.append_pair("cursor", c);
            }
        }

        let resp =
            authorized_get_with_refresh(http, auth, url.as_str(), Duration::from_secs(20)).await?;
        if !resp.status().is_success() {
            anyhow::bail!("Epic library request failed (HTTP {}).", resp.status().as_u16());
        }
        let payload: Value = resp.json().await?;
        let records = payload
            .get("records")
            .and_then(|v| v.as_array())
            .ok_or_else(|| anyhow::anyhow!("Invalid Epic library response."))?;

        for rec in records {
            let Some(obj) = rec.as_object() else { continue };
            let record_type = obj
                .get("recordType")
                .and_then(|v| v.as_str())
                .unwrap_or("APPLICATION")
                .to_ascii_uppercase();
            let app_name = obj
                .get("appName")
                .and_then(|v| v.as_str())
                .map(|s| s.trim())
                .unwrap_or("");
            let catalog_item_id = obj
                .get("catalogItemId")
                .and_then(|v| v.as_str())
                .map(|s| s.trim())
                .unwrap_or("");
            let namespace = obj
                .get("namespace")
                .and_then(|v| v.as_str())
                .map(|s| s.trim())
                .unwrap_or("");

            if record_type != "APPLICATION"
                || app_name.is_empty()
                || catalog_item_id.is_empty()
                || namespace.eq_ignore_ascii_case("ue")
            {
                continue;
            }

            let key = format!("{namespace}\0{catalog_item_id}\0{app_name}");
            if !seen_keys.insert(key) {
                continue;
            }

            let title = obj
                .get("title")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .unwrap_or_default();
            let asset_id = obj
                .get("productId")
                .or_else(|| obj.get("assetId"))
                .and_then(|v| v.as_str())
                .map(|s| s.trim())
                .filter(|s| !s.is_empty())
                .unwrap_or(app_name)
                .to_string();
            let build_version = obj
                .get("buildVersion")
                .and_then(|v| v.as_str())
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());

            items.push(EpicLibraryItem {
                app_name: app_name.to_string(),
                title,
                catalog_item_id: catalog_item_id.to_string(),
                namespace: namespace.to_string(),
                asset_id,
                build_version,
            });
        }

        let next = payload
            .get("responseMetadata")
            .and_then(|m| m.get("nextCursor"))
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        match next {
            None => return Ok(items),
            Some(next_cursor) => {
                if !seen_cursors.insert(next_cursor.clone()) {
                    anyhow::bail!("Epic library pagination repeated a cursor.");
                }
                cursor = Some(next_cursor);
            }
        }
    }

    anyhow::bail!("Epic library pagination exceeded limit.")
}

pub async fn fetch_cloud_manifest(
    http: &Client,
    auth: &EpicAuthService,
    item: &EpicLibraryItem,
    platform: EpicPlatform,
) -> anyhow::Result<Option<DownloadedCloudManifest>> {
    let mut url = Url::parse(ASSET_ROOT)?;
    {
        let mut segs = url.path_segments_mut().map_err(|_| anyhow::anyhow!("bad url"))?;
        segs.extend([
            "launcher",
            "api",
            "public",
            "assets",
            "v2",
            "platform",
            platform.as_str(),
            "namespace",
            &item.namespace,
            "catalogItem",
            &item.catalog_item_id,
            "app",
            &item.app_name,
            "label",
            "Live",
        ]);
    }

    let resp =
        authorized_get_with_refresh(http, auth, url.as_str(), Duration::from_secs(20)).await?;
    if resp.status().as_u16() == 404 {
        return Ok(None);
    }
    if !resp.status().is_success() {
        anyhow::bail!(
            "Epic launcher asset request failed (HTTP {}).",
            resp.status().as_u16()
        );
    }

    let payload: Value = resp.json().await?;
    let (download_url, build_version) = select_manifest_url(&payload)?;

    let dl = http
        .get(download_url)
        .timeout(Duration::from_secs(60))
        .send()
        .await?;
    if !dl.status().is_success() {
        anyhow::bail!(
            "Manifest download failed (HTTP {}).",
            dl.status().as_u16()
        );
    }
    if let Some(len) = dl.content_length()
        && len as usize > MAX_MANIFEST_BYTES
    {
        anyhow::bail!("Manifest download exceeds size limit.");
    }
    let bytes = dl.bytes().await?.to_vec();
    if bytes.is_empty() || bytes.len() > MAX_MANIFEST_BYTES {
        anyhow::bail!("Manifest download was empty or too large.");
    }

    Ok(Some(DownloadedCloudManifest {
        bytes,
        build_version,
    }))
}

fn select_manifest_url(payload: &Value) -> anyhow::Result<(Url, Option<String>)> {
    let elements = payload
        .get("elements")
        .and_then(|v| v.as_array())
        .ok_or_else(|| anyhow::anyhow!("Invalid launcher asset response."))?;

    for el in elements {
        let Some(manifests) = el.get("manifests").and_then(|v| v.as_array()) else {
            continue;
        };
        let build_version = el
            .get("buildVersion")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        for m in manifests {
            let Some(uri) = m.get("uri").and_then(|v| v.as_str()).filter(|s| !s.trim().is_empty())
            else {
                continue;
            };
            let Ok(mut url) = Url::parse(uri) else {
                continue;
            };
            if url.scheme() != "https" {
                continue;
            }
            if let Some(qparams) = m.get("queryParams").and_then(|v| v.as_array()) {
                let mut existing: Vec<(String, String)> = url
                    .query_pairs()
                    .map(|(k, v)| (k.into_owned(), v.into_owned()))
                    .collect();
                for param in qparams {
                    if let (Some(name), Some(value)) = (
                        param.get("name").and_then(|v| v.as_str()),
                        param.get("value").and_then(|v| v.as_str()),
                    ) && !name.is_empty()
                    {
                        if let Some(entry) = existing.iter_mut().find(|(k, _)| k == name) {
                            entry.1 = value.to_string();
                        } else {
                            existing.push((name.to_string(), value.to_string()));
                        }
                    }
                }
                url.query_pairs_mut().clear().extend_pairs(existing);
            }
            return Ok((url, build_version));
        }
    }

    anyhow::bail!("No valid manifest URL found in launcher asset response.")
}

pub fn create_cloud_synthetic_item_json(
    item: &EpicLibraryItem,
    build_version: Option<&str>,
    platform: EpicPlatform,
) -> String {
    let safe_name: String = item
        .app_name
        .trim()
        .chars()
        .map(|c| {
            if c < ' ' || matches!(c, '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*') {
                '_'
            } else {
                c
            }
        })
        .collect();
    let safe_name = if safe_name.is_empty() {
        "EpicGame".to_string()
    } else {
        safe_name
    };

    let install_location = match platform {
        EpicPlatform::Windows => format!(r"C:\Program Files\Epic Games\{safe_name}"),
        EpicPlatform::Mac => format!("/Applications/{safe_name}.app"),
    };
    let display_name = if item.title.trim().is_empty() {
        item.app_name.as_str()
    } else {
        item.title.trim()
    };
    let version = build_version
        .or(item.build_version.as_deref())
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .unwrap_or("1.0.0");

    serde_json::json!({
        "InstallLocation": install_location,
        "AppName": item.app_name,
        "CatalogItemId": item.catalog_item_id,
        "CatalogNamespace": item.namespace,
        "InstallationGuid": item.asset_id,
        "DisplayName": display_name,
        "BuildLabel": "Live",
        "AppVersionString": version,
        "MainGameCatalogNamespace": item.namespace,
        "MainGameCatalogItemId": item.catalog_item_id,
        "MainGameAppName": item.app_name,
        "AppCategories": ["games"],
    })
    .to_string()
}

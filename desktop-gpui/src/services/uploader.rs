use std::time::Duration;

use reqwest::Client;
use serde_json::Value;
use sha2::{Digest, Sha256};
use uuid::Uuid;

use super::manifest_cache::{ManifestCache, ManifestConfirmation};
use super::paths::EpicPlatform;

pub const DEFAULT_UPLOAD_ENDPOINT: &str =
    "https://egdata-builds-api.snpm.workers.dev/upload-manifest";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UploadOutcome {
    Uploaded,
    AlreadyUploaded,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone)]
pub struct UploadResult {
    pub outcome: UploadOutcome,
    pub message: String,
    pub error_code: Option<String>,
    pub content_hash: String,
    pub server_manifest_hash: Option<String>,
}

pub struct UploadPayload<'a> {
    pub item_id: &'a str,
    pub raw_item_text: &'a str,
    pub manifest_bytes: &'a [u8],
    pub manifest_file_name: Option<&'a str>,
    pub installation_guid: &'a str,
}

pub fn manifest_content_hash(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}

pub fn safe_manifest_filename(
    supplied: Option<&str>,
    installation_guid: &str,
    item_id: &str,
) -> String {
    let base = match supplied {
        Some(name) if name.to_ascii_lowercase().ends_with(".manifest") => name.to_string(),
        _ => {
            let id = if installation_guid.is_empty() {
                item_id
            } else {
                installation_guid
            };
            format!("{id}.manifest")
        }
    };
    let sanitized: String = base
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
                c
            } else {
                '_'
            }
        })
        .collect();
    if sanitized.is_empty() || sanitized == ".manifest" {
        format!("{item_id}.manifest")
    } else {
        sanitized
    }
}

pub struct BuiltMultipart {
    pub content_type: String,
    pub body: Vec<u8>,
}

/// Builds the exact multipart/form-data payload expected by `egdata-builds-api`:
/// - `item`: original `.item` JSON text (untouched)
/// - `os`: `Windows` or `Mac`
/// - `manifest`: raw binary `.manifest` bytes (`application/octet-stream`)
pub fn build_multipart(payload: &UploadPayload<'_>, platform: EpicPlatform) -> BuiltMultipart {
    let boundary = format!("----egdata-{}", Uuid::new_v4());
    let filename = safe_manifest_filename(
        payload.manifest_file_name,
        payload.installation_guid,
        payload.item_id,
    );

    let mut body = Vec::with_capacity(payload.raw_item_text.len() + payload.manifest_bytes.len() + 512);
    // item part
    body.extend_from_slice(format!("--{boundary}\r\n").as_bytes());
    body.extend_from_slice(b"Content-Disposition: form-data; name=\"item\"\r\n\r\n");
    body.extend_from_slice(payload.raw_item_text.as_bytes());
    body.extend_from_slice(b"\r\n");

    // os part
    body.extend_from_slice(format!("--{boundary}\r\n").as_bytes());
    body.extend_from_slice(b"Content-Disposition: form-data; name=\"os\"\r\n\r\n");
    body.extend_from_slice(platform.as_str().as_bytes());
    body.extend_from_slice(b"\r\n");

    // manifest file part
    body.extend_from_slice(format!("--{boundary}\r\n").as_bytes());
    body.extend_from_slice(
        format!(
            "Content-Disposition: form-data; name=\"manifest\"; filename=\"{filename}\"\r\n\
             Content-Type: application/octet-stream\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(payload.manifest_bytes);
    body.extend_from_slice(b"\r\n");

    // closing boundary
    body.extend_from_slice(format!("--{boundary}--\r\n").as_bytes());

    BuiltMultipart {
        content_type: format!("multipart/form-data; boundary={boundary}"),
        body,
    }
}

pub fn classify_upload_response(
    status_code: u16,
    body_text: &str,
    content_hash: String,
) -> UploadResult {
    if status_code == 409 {
        return UploadResult {
            outcome: UploadOutcome::AlreadyUploaded,
            message: "Manifest already exists.".into(),
            error_code: None,
            content_hash,
            server_manifest_hash: None,
        };
    }

    let decoded = serde_json::from_str::<Value>(body_text).ok();
    let obj = decoded.as_ref().and_then(|v| v.as_object());
    let data = obj.and_then(|o| o.get("data")).and_then(|v| v.as_object());

    let success_flag = obj
        .and_then(|o| o.get("success"))
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let has_job = data
        .and_then(|d| d.get("job"))
        .or_else(|| obj.and_then(|o| o.get("job")))
        .and_then(|j| j.as_object())
        .map(|j| {
            j.get("jobId").and_then(|v| v.as_str()).is_some()
                && j.get("workflowId").and_then(|v| v.as_str()).is_some()
        })
        .unwrap_or(false);

    let status_field = obj
        .and_then(|o| o.get("status"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_ascii_lowercase());
    let message = obj
        .and_then(|o| o.get("message"))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().chars().take(300).collect::<String>());
    let server_manifest_hash = obj
        .and_then(|o| o.get("manifest_hash"))
        .or_else(|| data.and_then(|d| d.get("manifest_hash")))
        .or_else(|| data.and_then(|d| d.get("manifestHash")))
        .or_else(|| data.and_then(|d| d.get("fileHash")))
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string());

    if status_code == 200 || status_code == 201 {
        if success_flag && has_job {
            return UploadResult {
                outcome: UploadOutcome::Uploaded,
                message: message.unwrap_or_else(|| "Manifest uploaded.".into()),
                error_code: None,
                content_hash,
                server_manifest_hash,
            };
        }
        match status_field.as_deref() {
            Some("uploaded" | "success" | "created" | "ok") => UploadResult {
                outcome: UploadOutcome::Uploaded,
                message: message.unwrap_or_else(|| "Manifest uploaded.".into()),
                error_code: None,
                content_hash,
                server_manifest_hash,
            },
            Some("already_uploaded" | "exists" | "duplicate") => UploadResult {
                outcome: UploadOutcome::AlreadyUploaded,
                message: message.unwrap_or_else(|| "Manifest already exists.".into()),
                error_code: None,
                content_hash,
                server_manifest_hash,
            },
            Some("failed" | "error") => UploadResult {
                outcome: UploadOutcome::Failed,
                message: message
                    .unwrap_or_else(|| "The upload service rejected the manifest.".into()),
                error_code: Some("UPLOAD_REJECTED".into()),
                content_hash,
                server_manifest_hash: None,
            },
            _ => UploadResult {
                outcome: UploadOutcome::Failed,
                message: "The upload service returned an invalid response.".into(),
                error_code: Some("UPLOAD_RESPONSE_INVALID".into()),
                content_hash,
                server_manifest_hash: None,
            },
        }
    } else {
        UploadResult {
            outcome: UploadOutcome::Failed,
            message: format!("Upload failed with HTTP status {status_code}."),
            error_code: Some("UPLOAD_REJECTED".into()),
            content_hash,
            server_manifest_hash: None,
        }
    }
}

pub async fn upload_manifest_with_cache(
    client: &Client,
    cache: Option<&ManifestCache>,
    payload: &UploadPayload<'_>,
    platform: EpicPlatform,
    endpoint: Option<&str>,
) -> UploadResult {
    let content_hash = manifest_content_hash(payload.manifest_bytes);

    if let Some(cache) = cache
        && let Some(known) = cache.find_known(&content_hash)
    {
        return UploadResult {
            outcome: UploadOutcome::AlreadyUploaded,
            message: "Manifest already confirmed locally.".into(),
            error_code: None,
            content_hash,
            server_manifest_hash: known.server_manifest_hash,
        };
    }

    let mp = build_multipart(payload, platform);
    let url = endpoint.unwrap_or(DEFAULT_UPLOAD_ENDPOINT);
    let response = client
        .post(url)
        .timeout(Duration::from_secs(30))
        .header(reqwest::header::CONTENT_TYPE, mp.content_type)
        .body(mp.body)
        .send()
        .await;

    let result = match response {
        Ok(resp) => {
            let status = resp.status().as_u16();
            let text = resp.text().await.unwrap_or_default();
            let bounded: String = text.chars().take(4096).collect();
            classify_upload_response(status, &bounded, content_hash)
        }
        Err(err) if err.is_timeout() => UploadResult {
            outcome: UploadOutcome::Failed,
            message: "The manifest upload timed out.".into(),
            error_code: Some("UPLOAD_TIMEOUT".into()),
            content_hash,
            server_manifest_hash: None,
        },
        Err(_) => UploadResult {
            outcome: UploadOutcome::Failed,
            message: "The manifest upload could not reach the service.".into(),
            error_code: Some("UPLOAD_REJECTED".into()),
            content_hash,
            server_manifest_hash: None,
        },
    };

    if let Some(cache) = cache {
        match result.outcome {
            UploadOutcome::Uploaded => cache.confirm_manifest(
                &result.content_hash,
                ManifestConfirmation::Uploaded,
                result.server_manifest_hash.as_deref(),
            ),
            UploadOutcome::AlreadyUploaded => cache.confirm_manifest(
                &result.content_hash,
                ManifestConfirmation::AlreadyUploaded,
                result.server_manifest_hash.as_deref(),
            ),
            _ => {}
        }
    }

    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn multipart_preserves_original_item_text_and_binary_bytes() {
        let raw_item = r#"{"DisplayName":"Exact","UnknownField":42}"#;
        let bin = [0x01u8, 0x00, 0xff, 0x42];
        let payload = UploadPayload {
            item_id: "id1",
            raw_item_text: raw_item,
            manifest_bytes: &bin,
            manifest_file_name: Some("ABC.manifest"),
            installation_guid: "ABC",
        };
        let built = build_multipart(&payload, EpicPlatform::Windows);
        assert!(built.content_type.starts_with("multipart/form-data; boundary=----egdata-"));
        let as_lossy = String::from_utf8_lossy(&built.body);
        assert!(as_lossy.contains(raw_item));
        assert!(as_lossy.contains("name=\"os\"\r\n\r\nWindows\r\n"));
        assert!(as_lossy.contains("filename=\"ABC.manifest\""));
        assert!(built.body.windows(bin.len()).any(|w| w == bin));
    }

    #[test]
    fn classifies_backend_responses_consistently() {
        let r409 = classify_upload_response(409, "", "h".into());
        assert_eq!(r409.outcome, UploadOutcome::AlreadyUploaded);

        let r_job = classify_upload_response(
            200,
            r#"{"success":true,"data":{"manifestHash":"mh1","job":{"jobId":"j1","workflowId":"w1","statusUrl":"/s","deduplicated":false}}}"#,
            "h".into(),
        );
        assert_eq!(r_job.outcome, UploadOutcome::Uploaded);
        assert_eq!(r_job.server_manifest_hash.as_deref(), Some("mh1"));

        let r_dup = classify_upload_response(200, r#"{"status":"duplicate"}"#, "h".into());
        assert_eq!(r_dup.outcome, UploadOutcome::AlreadyUploaded);

        let r_bad = classify_upload_response(200, "not-json", "h".into());
        assert_eq!(r_bad.outcome, UploadOutcome::Failed);
        assert_eq!(r_bad.error_code.as_deref(), Some("UPLOAD_RESPONSE_INVALID"));
    }
}

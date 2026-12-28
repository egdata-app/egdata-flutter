use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

use base64::Engine;
use chrono::{DateTime, Utc};
use reqwest::Client;
use serde::{Deserialize, Serialize};
use url::Url;

const TOKEN_ENDPOINT: &str =
    "https://account-public-service-prod.ol.epicgames.com/account/api/oauth/token";
const LOGIN_ORIGIN: &str = "https://www.epicgames.com";
const LOGIN_PATH: &str = "/id/login";
const REDIRECT_PATH: &str = "/id/api/redirect";

// Epic's launcher client credentials matching desktop/src/main/auth/epic-auth-service.ts
pub const EPIC_LAUNCHER_CLIENT_ID: &str = "34a02cf8f4414e29b15921876da36f9a";
const EPIC_LAUNCHER_CLIENT_SECRET: &str = "daafbccc737745039dffe53d94fc76cf";
pub const EPIC_LAUNCHER_USER_AGENT: &str =
    "UELauncher/11.0.1-14907503+++Portal+Release-Live Windows/10.0.19045.1.256.64bit";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TokenEnvelope {
    pub version: u32,
    pub access_token: String,
    pub refresh_token: String,
    pub account_id: String,
    #[serde(default)]
    pub display_name: Option<String>,
    pub expires_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AuthStateKind {
    SignedOut,
    Connecting,
    SignedIn,
    Expired,
}

#[derive(Debug, Clone)]
pub struct AuthStatus {
    pub state: AuthStateKind,
    pub account_id: Option<String>,
    pub display_name: Option<String>,
    pub expires_at: Option<String>,
}

impl Default for AuthStatus {
    fn default() -> Self {
        Self {
            state: AuthStateKind::SignedOut,
            account_id: None,
            display_name: None,
            expires_at: None,
        }
    }
}

pub struct EpicAuthService {
    token_file: PathBuf,
    webview_data_dir: PathBuf,
    client_id: String,
    client_secret: String,
    http: Client,
    tokens: Mutex<Option<TokenEnvelope>>,
}

impl EpicAuthService {
    pub fn new(user_data_dir: &Path, http: Client) -> Self {
        let client_id = env::var("EPIC_CLIENT_ID")
            .unwrap_or_else(|_| EPIC_LAUNCHER_CLIENT_ID.to_string())
            .trim()
            .to_string();
        let client_secret = env::var("EPIC_CLIENT_SECRET")
            .unwrap_or_else(|_| EPIC_LAUNCHER_CLIENT_SECRET.to_string())
            .trim()
            .to_string();

        let service = Self {
            token_file: user_data_dir.join("epic-session.gpui.dat"),
            webview_data_dir: user_data_dir.join("epic-auth-webview"),
            client_id,
            client_secret,
            http,
            tokens: Mutex::new(None),
        };
        service.load_persisted();
        service
    }

    pub fn webview_data_dir(&self) -> PathBuf {
        self.webview_data_dir.clone()
    }

    pub fn is_configured(&self) -> bool {
        !self.client_id.is_empty() && !self.client_secret.is_empty()
    }

    pub fn status(&self) -> AuthStatus {
        let guard = self.tokens.lock().unwrap();
        match guard.as_ref() {
            Some(tok) => AuthStatus {
                state: AuthStateKind::SignedIn,
                account_id: Some(tok.account_id.clone()),
                display_name: tok
                    .display_name
                    .clone()
                    .or_else(|| Some(format!("Account {}", &tok.account_id[..tok.account_id.len().min(8)]))),
                expires_at: Some(tok.expires_at.clone()),
            },
            None => AuthStatus::default(),
        }
    }

    pub fn access_token(&self) -> Option<String> {
        self.tokens
            .lock()
            .unwrap()
            .as_ref()
            .map(|t| t.access_token.clone())
    }

    pub fn account_id(&self) -> Option<String> {
        self.tokens
            .lock()
            .unwrap()
            .as_ref()
            .map(|t| t.account_id.clone())
    }

    pub fn needs_refresh(&self) -> bool {
        let guard = self.tokens.lock().unwrap();
        let Some(tok) = guard.as_ref() else {
            return false;
        };
        let Ok(exp) = DateTime::parse_from_rfc3339(&tok.expires_at) else {
            return true;
        };
        exp.with_timezone(&Utc) <= Utc::now() + chrono::Duration::minutes(5)
    }

    fn load_persisted(&self) {
        let Ok(raw_b64) = fs::read_to_string(&self.token_file) else {
            return;
        };
        let Ok(encrypted) = base64::engine::general_purpose::STANDARD.decode(raw_b64.trim()) else {
            return;
        };
        let Ok(plain) = unprotect_bytes(&encrypted) else {
            let _ = fs::remove_file(&self.token_file);
            return;
        };
        if let Ok(env) = serde_json::from_slice::<TokenEnvelope>(&plain)
            && !env.access_token.is_empty()
            && !env.refresh_token.is_empty()
            && !env.account_id.is_empty()
        {
            *self.tokens.lock().unwrap() = Some(env);
        }
    }

    fn save_persisted(&self, envelope: &TokenEnvelope) -> anyhow::Result<()> {
        if let Some(parent) = self.token_file.parent() {
            fs::create_dir_all(parent)?;
        }
        let plain = serde_json::to_vec(envelope)?;
        let encrypted = protect_bytes(&plain)?;
        let encoded = base64::engine::general_purpose::STANDARD.encode(encrypted);
        let tmp = self
            .token_file
            .with_extension(format!("dat.{}.tmp", std::process::id()));
        fs::write(&tmp, encoded)?;
        fs::rename(&tmp, &self.token_file)?;
        Ok(())
    }

    pub fn logout(&self) {
        *self.tokens.lock().unwrap() = None;
        let _ = fs::remove_file(&self.token_file);
        let _ = fs::remove_dir_all(&self.webview_data_dir);
    }

    pub async fn exchange_authorization_code(&self, code: &str) -> anyhow::Result<AuthStatus> {
        if !self.is_configured() {
            anyhow::bail!("Epic sign-in is disabled in this configuration.");
        }
        let env = self
            .exchange_form(&[
                ("grant_type", "authorization_code"),
                ("code", code),
                ("token_type", "eg1"),
            ])
            .await?;
        self.save_persisted(&env)?;
        *self.tokens.lock().unwrap() = Some(env);
        Ok(self.status())
    }

    pub async fn refresh_tokens(&self) -> anyhow::Result<()> {
        if !self.is_configured() {
            anyhow::bail!("Epic sign-in is disabled in this configuration.");
        }
        let refresh_token = self
            .tokens
            .lock()
            .unwrap()
            .as_ref()
            .map(|t| t.refresh_token.clone())
            .ok_or_else(|| anyhow::anyhow!("Not authenticated with Epic Games."))?;

        match self
            .exchange_form(&[
                ("grant_type", "refresh_token"),
                ("refresh_token", &refresh_token),
                ("token_type", "eg1"),
            ])
            .await
        {
            Ok(env) => {
                self.save_persisted(&env)?;
                *self.tokens.lock().unwrap() = Some(env);
                Ok(())
            }
            Err(err) => {
                self.logout();
                Err(err)
            }
        }
    }

    async fn exchange_form(&self, fields: &[(&str, &str)]) -> anyhow::Result<TokenEnvelope> {
        let creds = base64::engine::general_purpose::STANDARD
            .encode(format!("{}:{}", self.client_id, self.client_secret));
        let body: String = url::form_urlencoded::Serializer::new(String::new())
            .extend_pairs(fields.iter().copied())
            .finish();
        let resp = self
            .http
            .post(TOKEN_ENDPOINT)
            .timeout(Duration::from_secs(20))
            .header(reqwest::header::AUTHORIZATION, format!("Basic {creds}"))
            .header(reqwest::header::USER_AGENT, EPIC_LAUNCHER_USER_AGENT)
            .header(
                reqwest::header::CONTENT_TYPE,
                "application/x-www-form-urlencoded",
            )
            .body(body)
            .send()
            .await?;

        if !resp.status().is_success() {
            anyhow::bail!("Epic token exchange failed (HTTP {}).", resp.status().as_u16());
        }

        let json: serde_json::Value = resp.json().await?;
        let access_token = json
            .get("access_token")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| anyhow::anyhow!("Invalid Epic token response"))?
            .to_string();
        let refresh_token = json
            .get("refresh_token")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| anyhow::anyhow!("Invalid Epic token response"))?
            .to_string();
        let account_id = json
            .get("account_id")
            .and_then(|v| v.as_str())
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| anyhow::anyhow!("Invalid Epic token response"))?
            .to_string();
        let display_name = json
            .get("displayName")
            .and_then(|v| v.as_str())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        let expires_at = json
            .get("expires_at")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string())
            .unwrap_or_else(|| {
                let secs = json
                    .get("expires_in")
                    .and_then(|v| v.as_i64())
                    .unwrap_or(7200)
                    .max(60);
                (Utc::now() + chrono::Duration::seconds(secs)).to_rfc3339()
            });

        Ok(TokenEnvelope {
            version: 1,
            access_token,
            refresh_token,
            account_id,
            display_name,
            expires_at,
        })
    }

    pub fn login_url(&self) -> String {
        let mut redirect = Url::parse(&format!("{LOGIN_ORIGIN}{REDIRECT_PATH}")).unwrap();
        redirect
            .query_pairs_mut()
            .append_pair("clientId", &self.client_id)
            .append_pair("responseType", "code");
        let mut login = Url::parse(&format!("{LOGIN_ORIGIN}{LOGIN_PATH}")).unwrap();
        login
            .query_pairs_mut()
            .append_pair("redirectUrl", redirect.as_str());
        login.into()
    }
}

/// Launches a short-lived helper subprocess (`egdata.app.exe --epic-auth-window`) that hosts
/// the OS WebView2/WKWebView on its own main thread. As soon as the authorization code is
/// captured or the window is closed, the helper exits immediately so the window never freezes
/// ("Not responding") and 100% of WebView memory is reclaimed by the OS.
pub fn run_epic_login_webview(login_url: String, webview_data_dir: PathBuf) -> anyhow::Result<String> {
    use std::process::{Command, Stdio};

    let exe = env::current_exe()?;
    let mut cmd = Command::new(exe);
    cmd.arg("--epic-auth-window")
        .env("EGDATA_AUTH_LOGIN_URL", &login_url)
        .env("EGDATA_AUTH_WEBVIEW_DIR", &webview_data_dir)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    #[cfg(target_os = "windows")]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let output = cmd.output()?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    for line in stdout.lines() {
        if let Some(code) = line.strip_prefix("EGDATA_AUTH_CODE:") {
            let trimmed = code.trim();
            if !trimmed.is_empty() {
                return Ok(trimmed.to_string());
            }
        }
    }

    if output.status.code() == Some(2) {
        anyhow::bail!("Epic Games sign-in was cancelled.");
    }
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
    if !stderr.is_empty() {
        anyhow::bail!("Epic Games sign-in failed: {stderr}");
    }
    anyhow::bail!("Epic Games sign-in was cancelled.")
}

/// Entrypoint executed inside the `--epic-auth-window` helper subprocess on its main thread.
pub fn run_epic_auth_helper_process() -> ! {
    use std::io::Write;
    use tao::dpi::LogicalSize;
    use tao::event::{Event, WindowEvent};
    use tao::event_loop::{ControlFlow, EventLoopBuilder};
    use tao::window::WindowBuilder;
    use wry::{WebContext, WebViewBuilder};

    let login_url = match env::var("EGDATA_AUTH_LOGIN_URL") {
        Ok(u) if !u.trim().is_empty() => u,
        _ => std::process::exit(1),
    };
    let webview_data_dir = match env::var("EGDATA_AUTH_WEBVIEW_DIR") {
        Ok(d) if !d.trim().is_empty() => PathBuf::from(d),
        _ => std::process::exit(1),
    };

    if let Err(err) = fs::create_dir_all(&webview_data_dir) {
        eprintln!("Could not prepare WebView data directory: {err}");
        std::process::exit(1);
    }

    let mut web_context = WebContext::new(Some(webview_data_dir));
    let event_loop = EventLoopBuilder::<String>::with_user_event().build();
    let proxy_nav = event_loop.create_proxy();
    let proxy_ipc = event_loop.create_proxy();

    let window = match WindowBuilder::new()
        .with_title("Sign in to Epic Games")
        .with_inner_size(LogicalSize::new(520.0, 720.0))
        .build(&event_loop)
    {
        Ok(w) => w,
        Err(err) => {
            eprintln!("Could not open sign-in window: {err}");
            std::process::exit(1);
        }
    };

    let init_script = r#"
      (function() {
        var sent = false;
        function checkRedirectBody() {
          if (sent) return;
          try {
            if (location.origin === 'https://www.epicgames.com' && location.pathname === '/id/api/redirect') {
              var text = (document.body && (document.body.innerText || document.body.textContent)) || '';
              if (text.trim().startsWith('{')) {
                sent = true;
                window.ipc.postMessage(text);
              }
            }
          } catch (_) {}
        }
        window.addEventListener('DOMContentLoaded', checkRedirectBody);
        window.addEventListener('load', checkRedirectBody);
        setInterval(checkRedirectBody, 250);
      })();
    "#;

    let _webview = match WebViewBuilder::new_with_web_context(&mut web_context)
        .with_url(&login_url)
        .with_initialization_script(init_script)
        .with_navigation_handler(move |raw_url| {
            let Ok(parsed) = Url::parse(&raw_url) else {
                return false;
            };
            if parsed.scheme() != "https" {
                return false;
            }
            if parsed.origin().ascii_serialization() == LOGIN_ORIGIN
                && parsed.path() == REDIRECT_PATH
            {
                for (k, v) in parsed.query_pairs() {
                    if (k == "code" || k == "authorizationCode") && !v.trim().is_empty() {
                        let _ = proxy_nav.send_event(v.into_owned());
                        return false;
                    }
                }
            }
            true
        })
        .with_ipc_handler(move |req| {
            if let Ok(json) = serde_json::from_str::<serde_json::Value>(req.body()) {
                let code = json
                    .get("authorizationCode")
                    .or_else(|| json.get("code"))
                    .and_then(|v| v.as_str())
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty());
                if let Some(c) = code {
                    let _ = proxy_ipc.send_event(c);
                }
            }
        })
        .build(&window)
    {
        Ok(wv) => wv,
        Err(err) => {
            eprintln!("WebView initialization failed: {err}");
            std::process::exit(1);
        }
    };

    event_loop.run(move |event, _, control_flow| {
        *control_flow = ControlFlow::Wait;
        let _ = &_webview;
        match event {
            Event::UserEvent(code) => {
                window.set_visible(false);
                let mut stdout = std::io::stdout().lock();
                let _ = writeln!(stdout, "EGDATA_AUTH_CODE:{code}");
                let _ = stdout.flush();
                std::process::exit(0);
            }
            Event::WindowEvent {
                event: WindowEvent::CloseRequested,
                ..
            } => {
                window.set_visible(false);
                std::process::exit(2);
            }
            _ => {}
        }
    });
}

// OS-level encryption: Windows DPAPI (CurrentUser) so tokens are encrypted at rest by the OS.
#[cfg(target_os = "windows")]
fn protect_bytes(plain: &[u8]) -> anyhow::Result<Vec<u8>> {
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData,
    };
    use windows_sys::Win32::Foundation::LocalFree;

    let input = CRYPT_INTEGER_BLOB {
        cbData: plain.len() as u32,
        pbData: plain.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    let ok = unsafe {
        CryptProtectData(
            &input,
            std::ptr::null(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 {
        anyhow::bail!("Windows DPAPI encryption failed.");
    }
    let slice = unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize) };
    let result = slice.to_vec();
    unsafe {
        LocalFree(output.pbData as _);
    }
    Ok(result)
}

#[cfg(target_os = "windows")]
fn unprotect_bytes(cipher: &[u8]) -> anyhow::Result<Vec<u8>> {
    use windows_sys::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptUnprotectData,
    };
    use windows_sys::Win32::Foundation::LocalFree;

    let input = CRYPT_INTEGER_BLOB {
        cbData: cipher.len() as u32,
        pbData: cipher.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    let ok = unsafe {
        CryptUnprotectData(
            &input,
            std::ptr::null_mut(),
            std::ptr::null(),
            std::ptr::null_mut(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if ok == 0 {
        anyhow::bail!("Windows DPAPI decryption failed.");
    }
    let slice = unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize) };
    let result = slice.to_vec();
    unsafe {
        LocalFree(output.pbData as _);
    }
    Ok(result)
}

#[cfg(not(target_os = "windows"))]
fn protect_bytes(plain: &[u8]) -> anyhow::Result<Vec<u8>> {
    Ok(plain.to_vec())
}

#[cfg(not(target_os = "windows"))]
fn unprotect_bytes(cipher: &[u8]) -> anyhow::Result<Vec<u8>> {
    Ok(cipher.to_vec())
}

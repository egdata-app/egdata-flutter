# egdata.app `/v1` Mobile Authentication Contract

This document defines the edge authentication contract between the `egdata.app` mobile client (`egdata_flutter`) and the Cloudflare Worker `/v1` API gateway (mirroring the existing `egw_` web ephemeral token implementation in `egdata-api/dashboard/worker/v1.ts`).

---

## Overview

All `/v1/*` routes on `https://api.egdata.app/v1` (except `/v1/health`, `/v1/open-api.json`, and `POST /v1/auth/mobile-token`) require authentication via either `Authorization: Bearer <token>` or `X-API-Key: <key>`.

The `egdata.app` mobile app authenticates using short-lived, HMAC-signed `egm_` ephemeral mobile tokens minted by the Cloudflare Worker after verifying a Firebase App Check attestation token.

For local development, integration tests, or CI builds, the client also supports compile-time overrides via `--dart-define`:

- `EGDATA_API_BASE_URL` (default: `https://api.egdata.app/v1`)
- `EGDATA_API_KEY` (default: empty). When set:
  - If the value starts with `egm_`, the client sends `Authorization: Bearer <value>`.
  - Otherwise, the client sends `X-API-Key: <value>`.

---

## 1. Token Exchange Endpoint

### Request

```http
POST /v1/auth/mobile-token HTTP/1.1
Host: api.egdata.app
Accept: application/json
X-Firebase-AppCheck: <firebase-app-check-jwt>
User-Agent: egdata.app/1.2.1 (mobile)
```

- **Auth requirement**: Public edge endpoint (must be bypassed ahead of the `/v1` API key check in `handleV1ApiProxy`, rate-limited per IP/App ID).
- **Headers**:
  - `X-Firebase-AppCheck` (required): JWT issued by Firebase App Check (Play Integrity on Android, App Attest / DeviceCheck on iOS, or Debug provider in dev builds).
  - `Accept`: `application/json`
  - `User-Agent`: `egdata.app/<version> (mobile)`

### Worker Verification Steps

1. Extract `X-Firebase-AppCheck` header. If missing or empty, return `401` with `code: "MISSING_APP_CHECK_TOKEN"`.
2. Verify the JWT signature (`RS256`) against Google's Firebase App Check JWKS endpoint (`https://firebaseappcheck.googleapis.com/v1/jwks`), cached at the edge (respecting `Cache-Control` / `kid` rotation).
3. Validate JWT claims:
   - `iss` MUST equal `https://firebaseappcheck.googleapis.com/<FIREBASE_PROJECT_NUMBER>`.
   - `aud` MUST include `projects/<FIREBASE_PROJECT_NUMBER>`.
   - `exp` MUST be in the future; `iat` MUST not be unreasonably far in the future.
   - `sub` (Firebase App ID) MUST be in `env.MOBILE_ALLOWED_APP_IDS` (comma-separated allowlist of first-party `egdata.app` Android/iOS App IDs). If not allowed, return `403` with `code: "FORBIDDEN_APP_ID"`.
4. Confirm the system mobile API key (`env.MOBILE_KEY_ID || "key_egdata_mobile_app"`) is active and not revoked in KV/D1 (mirroring `resolveWebBrowserKeyState`).
5. Mint an `egm_` token signed with `env.MOBILE_EPHEMERAL_KEY_SECRET` (minimum 32 bytes, HMAC-SHA256).

### Success Response (`200 OK`)

```json
{
  "data": {
    "token": "egm_<base64url(payload)>.<base64url(hmacSha256)>",
    "expiresAt": "2026-12-02T12:00:00.000Z"
  },
  "meta": {
    "ttlSeconds": 3600
  }
}
```

- Recommended TTL: `3600` seconds (1 hour) — long enough to minimize App Check round-trips and keep Android home widgets / Wear OS tiles working across background refreshes, while short enough to limit leaked-token impact.
- `Cache-Control: private, no-store`, `CDN-Cache-Control: no-store`.
- Client compatibility: `MobileAuthService` parses `{ data: { token, expiresAt } }` as well as flat `{ token, expiresAt }`, and accepts `expiresAt` as an ISO-8601 string, epoch milliseconds, or epoch seconds (with `expiresIn` seconds as fallback).

---

## 2. `egm_` Token Format & Edge Verification

Mirrors `signWebEphemeralToken` / `verifyWebEphemeralToken` in `egdata-api/dashboard/worker/v1.ts`:

```text
egm_<payloadB64>.<sigB64>
```

### Payload JSON

```json
{
  "exp": 1796212800000,
  "appId": "1:1234567890:android:abcdef0123456789"
}
```

| Field | Type | Description |
| --- | --- | --- |
| `exp` | `number` | Expiration timestamp in Unix epoch milliseconds (seconds `< 1e12` normalized `* 1000`). |
| `appId` | `string` | Verified Firebase App ID (`sub` from the App Check JWT). |

> **Why IP subnet binding is omitted for `egm_`:** Unlike browser tabs using `egw_`, mobile devices frequently transition between Wi-Fi and cellular networks (and dual-stack IPv4/IPv6). Binding `egm_` to an IP subnet would cause frequent spurious `401` failures during normal mobile use. Attestation and abuse control are enforced via Firebase App Check, `MOBILE_ALLOWED_APP_IDS`, and project-level rate limits.

### Signature

- Algorithm: `HMAC-SHA256` over UTF-8 bytes of `payloadB64` using `env.MOBILE_EPHEMERAL_KEY_SECRET`.
- Encoding: Base64URL without padding.
- Verification: Constant-time comparison (`timingSafeStringEqual`).

### Request Verification in `handleV1ApiProxy`

When `credentials.rawKey?.startsWith("egm_")`:

1. Do **not** require browser `Origin` or `Sec-Fetch-Site` headers.
2. Verify format (`egm_<payloadB64>.<sigB64>`), HMAC-SHA256 signature, payload schema (`exp`, `appId`), expiration (`expMs > Date.now()`), and `appId` allowlist membership.
3. Resolve key state via KV/D1 (`resolveMobileAppKeyState(env, mobileKeyId)`):
   - Default `mobileKeyId`: `env.MOBILE_KEY_ID || "key_egdata_mobile_app"`
   - Default `mobileProjectId`: `env.MOBILE_PROJECT_ID || "prj_egdata_mobile"`
   - Default `mobileOwnerEpicId`: `env.MOBILE_OWNER_EPIC_ID`
   - If KV/D1 lookup fails -> `503 ACCOUNT_STATUS_UNAVAILABLE` with `Retry-After: 30`.
   - If key is revoked -> `401 INVALID_API_KEY`.
4. Populate `CachedKeyMetadata`:
   - `name: "egdata.app Mobile (Ephemeral)"`
   - `tier: "enterprise"` (or dedicated mobile project entitlement)
   - `scopes: [...API_SCOPES]`
   - `allowedMethods: ["GET", "HEAD", "POST"]`
5. Record telemetry with `policyFamily: "mobile_token"`.

---

## 3. RFC 9457 Error Responses

All error responses from `/v1/auth/mobile-token` and `/v1/*` MUST use `Content-Type: application/problem+json` with `X-Request-Id`:

```json
{
  "type": "https://api.egdata.app/problems/expired-mobile-token",
  "title": "Unauthorized",
  "status": 401,
  "detail": "The mobile ephemeral token has expired.",
  "instance": "/v1/offers/top-sellers",
  "code": "EXPIRED_MOBILE_TOKEN",
  "requestId": "req_0123456789abcdef"
}
```

| HTTP Status | Error `code` | Trigger | Client Behavior |
| --- | --- | --- | --- |
| `401` | `MISSING_APP_CHECK_TOKEN` | No `X-Firebase-AppCheck` header on `/v1/auth/mobile-token` | Throw `MobileAuthException` |
| `401` | `INVALID_APP_CHECK_TOKEN` | Bad JWT signature, expired, or wrong `iss`/`aud` | Throw `MobileAuthException` |
| `403` | `FORBIDDEN_APP_ID` | `sub` not in `MOBILE_ALLOWED_APP_IDS` | Throw `MobileAuthException` |
| `401` | `INVALID_MOBILE_TOKEN` | Malformed or bad HMAC signature on `egm_` | Clear token, refresh once with `forceRefresh: true`, retry once |
| `401` | `EXPIRED_MOBILE_TOKEN` | `egm_` `exp` <= now | Clear token, refresh once with `forceRefresh: true`, retry once |
| `401` | `INVALID_API_KEY` | System mobile key revoked or disabled | Clear token, retry once; surface `ApiException` if still `401` |
| `429` | `RATE_LIMITED` | Rate limit exceeded (`Retry-After` header set) | Surface `ApiException` with `retryAfter` duration |
| `503` | `ACCOUNT_STATUS_UNAVAILABLE` | D1/KV state unavailable (`Retry-After: 30`) | Surface `ApiException` with `retryAfter` duration |

---

## 4. Client Lifecycle & Native Background Sharing

Implemented in `lib/services/mobile_auth_service.dart` and `lib/services/api_service.dart`:

1. **Proactive refresh buffer**: Cached tokens are reused only while `expiresAt > now + 60s`.
2. **Single-flight exchange**: Concurrent requests that find no valid cached token share a single `Completer` so only one `POST /v1/auth/mobile-token` call is issued.
3. **One-shot 401 retry**: If any `/v1` request returns HTTP `401`, `ApiService` calls `clearCachedToken()`, requests fresh headers with `forceRefresh: true` (which also forces a fresh Firebase App Check token), and retries the request **once**.
4. **Shared persistence for native Android callers**:
   - `MobileAuthService` persists the active `egm_` token and epoch-millisecond expiry in `SharedPreferences` under keys `egdata_v1_mobile_token` and `egdata_v1_mobile_token_exp`.
   - On Android, Flutter's `shared_preferences` plugin stores these in `FlutterSharedPreferences` as `flutter.egdata_v1_mobile_token` and `flutter.egdata_v1_mobile_token_exp`.
   - Native Android background callers (`WidgetUpdateWorker`, `CustomFirebaseMessagingService`, `NotificationTestHelper`, and Wear OS `FreeGamesTileService`) read `flutter.egdata_v1_mobile_token` and attach `Authorization: Bearer <token>` plus `User-Agent: egdata.app/1.2.1 (android)` when calling `/v1/free-games` or `/v1/offers/{id}`.

---

## 5. Worker Environment Variables

| Variable | Required | Example / Default |
| --- | --- | --- |
| `MOBILE_EPHEMERAL_KEY_SECRET` | Yes (Secret) | >= 32-byte random secret for `egm_` HMAC-SHA256 |
| `FIREBASE_PROJECT_NUMBER` | Yes | Numeric Google Cloud / Firebase project number |
| `MOBILE_ALLOWED_APP_IDS` | Yes | Comma-separated Android & iOS Firebase App IDs |
| `MOBILE_KEY_ID` | No | `key_egdata_mobile_app` |
| `MOBILE_PROJECT_ID` | No | `prj_egdata_mobile` |
| `MOBILE_OWNER_EPIC_ID` | No | First-party owner Epic ID |

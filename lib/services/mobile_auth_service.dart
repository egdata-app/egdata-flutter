// Dart libraries
import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Package imports
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Exception thrown when egdata.app mobile API authentication fails.
class MobileAuthException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  const MobileAuthException(this.message, {this.statusCode, this.code});

  @override
  String toString() {
    final details = <String>[
      if (statusCode != null) 'status: $statusCode',
      if (code != null && code!.isNotEmpty) 'code: $code',
    ];
    return 'MobileAuthException: $message'
        '${details.isNotEmpty ? ' (${details.join(', ')})' : ''}';
  }
}

/// Manages authentication headers for the egdata.app `/v1` API on mobile.
///
/// Supports two modes:
/// 1. Explicit API key / token mode via constructor [apiKey] or
///    `--dart-define=EGDATA_API_KEY=...` (`X-API-Key` for standard keys, or
///    `Authorization: Bearer` when the value starts with `egm_`).
/// 2. Ephemeral mobile token mode via Firebase App Check attestation exchanged
///    at `POST <baseUrl>/auth/mobile-token`, cached in memory and persisted to
///    `SharedPreferences` for native Android background callers.
class MobileAuthService {
  static const String defaultBaseUrl = String.fromEnvironment(
    'EGDATA_API_BASE_URL',
    defaultValue: 'https://api.egdata.app/v1',
  );
  static const String buildApiKey = String.fromEnvironment(
    'EGDATA_API_KEY',
    defaultValue: '',
  );
  static const String tokenPrefKey = 'egdata_v1_mobile_token';
  static const String tokenExpiryPrefKey = 'egdata_v1_mobile_token_exp';
  static const String userAgent = 'egdata.app/1.4.0 (mobile)';
  static const Duration expiryBuffer = Duration(seconds: 60);

  /// Shared singleton used by default [ApiService] instances so all screens
  /// share a single in-memory token cache and single-flight token exchange.
  static final MobileAuthService instance = MobileAuthService();

  final http.Client _client;
  final bool _ownsClient;
  final String baseUrl;
  final String _apiKey;
  final Future<String?> Function({bool forceRefresh})? _appCheckTokenProvider;
  final Future<SharedPreferences> Function() _prefsProvider;
  final DateTime Function() _now;

  String? _cachedToken;
  DateTime? _cachedExpiry;
  Completer<Map<String, String>>? _inFlightExchange;

  MobileAuthService({
    http.Client? client,
    String? baseUrl,
    String? apiKey,
    Future<String?> Function({bool forceRefresh})? appCheckTokenProvider,
    Future<SharedPreferences> Function()? prefsProvider,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl),
       _apiKey = (apiKey ?? buildApiKey).trim(),
       _appCheckTokenProvider = appCheckTokenProvider,
       _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
       _now = now ?? DateTime.now;

  static String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Returns authentication headers for an outgoing `/v1` API request.
  ///
  /// When [forceRefresh] is `true`, bypasses cached tokens and exchanges a new
  /// ephemeral mobile token using a fresh Firebase App Check token.
  Future<Map<String, String>> getAuthHeaders({
    bool forceRefresh = false,
  }) async {
    if (_apiKey.isNotEmpty) {
      if (_apiKey.startsWith('egm_')) {
        return {'Authorization': 'Bearer $_apiKey'};
      }
      return {'X-API-Key': _apiKey};
    }

    final threshold = _now().toUtc().add(expiryBuffer);

    if (!forceRefresh) {
      if (_cachedToken != null &&
          _cachedToken!.isNotEmpty &&
          _cachedExpiry != null &&
          _cachedExpiry!.isAfter(threshold)) {
        return {'Authorization': 'Bearer $_cachedToken'};
      }

      final prefs = await _prefsProvider();
      final storedToken = prefs.getString(tokenPrefKey)?.trim();
      final storedExpiry = _readStoredExpiry(prefs);
      if (storedToken != null &&
          storedToken.isNotEmpty &&
          storedExpiry != null &&
          storedExpiry.isAfter(threshold)) {
        _cachedToken = storedToken;
        _cachedExpiry = storedExpiry;
        return {'Authorization': 'Bearer $storedToken'};
      }
    }

    final existing = _inFlightExchange;
    if (existing != null) {
      return existing.future;
    }

    final completer = Completer<Map<String, String>>();
    _inFlightExchange = completer;

    _exchangeMobileToken(forceRefresh: forceRefresh).then(
      (headers) {
        if (identical(_inFlightExchange, completer)) {
          _inFlightExchange = null;
        }
        if (!completer.isCompleted) {
          completer.complete(headers);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_inFlightExchange, completer)) {
          _inFlightExchange = null;
        }
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );

    return completer.future;
  }

  /// Clears any cached ephemeral token from memory and persistent storage.
  Future<void> clearCachedToken() async {
    _cachedToken = null;
    _cachedExpiry = null;
    final prefs = await _prefsProvider();
    await prefs.remove(tokenPrefKey);
    await prefs.remove(tokenExpiryPrefKey);
  }

  /// Releases the underlying HTTP client if owned by this service.
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<Map<String, String>> _exchangeMobileToken({
    required bool forceRefresh,
  }) async {
    String? appCheckToken;
    try {
      if (_appCheckTokenProvider != null) {
        appCheckToken = await _appCheckTokenProvider(
          forceRefresh: forceRefresh,
        );
      } else {
        appCheckToken = await FirebaseAppCheck.instance.getToken(forceRefresh);
      }
    } on MobileAuthException {
      rethrow;
    } catch (e) {
      throw MobileAuthException(
        'Failed to obtain Firebase App Check token: $e',
        code: 'APP_CHECK_ERROR',
      );
    }

    if (appCheckToken == null || appCheckToken.trim().isEmpty) {
      throw const MobileAuthException(
        'Firebase App Check returned an empty token.',
        code: 'APP_CHECK_EMPTY_TOKEN',
      );
    }

    final uri = Uri.parse('$baseUrl/auth/mobile-token');
    http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: {
          'X-Firebase-AppCheck': appCheckToken.trim(),
          'Accept': 'application/json',
          'User-Agent': userAgent,
        },
      );
    } on SocketException catch (e) {
      throw MobileAuthException(
        'Network error exchanging mobile token: ${e.message}',
        code: 'NETWORK_ERROR',
      );
    } on http.ClientException catch (e) {
      throw MobileAuthException(
        'HTTP client error exchanging mobile token: ${e.message}',
        code: 'CLIENT_ERROR',
      );
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      String message = 'Mobile token exchange failed';
      String? code;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          message =
              (decoded['detail'] as String?) ??
              (decoded['title'] as String?) ??
              (decoded['message'] as String?) ??
              message;
          code = decoded['code'] as String?;
        }
      } catch (_) {
        // Non-JSON error body; keep default message.
      }
      throw MobileAuthException(
        message,
        statusCode: response.statusCode,
        code: code,
      );
    }

    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object');
      }
      final data = decoded['data'];
      payload = data is Map<String, dynamic> ? data : decoded;
    } catch (e) {
      throw MobileAuthException(
        'Invalid mobile token response payload: $e',
        statusCode: response.statusCode,
        code: 'INVALID_TOKEN_RESPONSE',
      );
    }

    final token = (payload['token'] as String?)?.trim();
    if (token == null || token.isEmpty) {
      throw MobileAuthException(
        'Mobile token response did not include a token.',
        statusCode: response.statusCode,
        code: 'MISSING_TOKEN',
      );
    }

    final expiry = _parseExpiry(payload);
    if (expiry == null) {
      throw MobileAuthException(
        'Mobile token response did not include a valid expiresAt timestamp.',
        statusCode: response.statusCode,
        code: 'INVALID_TOKEN_EXPIRY',
      );
    }

    _cachedToken = token;
    _cachedExpiry = expiry;

    final prefs = await _prefsProvider();
    await prefs.setString(tokenPrefKey, token);
    await prefs.setInt(tokenExpiryPrefKey, expiry.millisecondsSinceEpoch);

    return {'Authorization': 'Bearer $token'};
  }

  DateTime? _readStoredExpiry(SharedPreferences prefs) {
    final raw = prefs.get(tokenExpiryPrefKey);
    if (raw is int) {
      final ms = raw < 1000000000000 ? raw * 1000 : raw;
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }
    if (raw is String) {
      return DateTime.tryParse(raw)?.toUtc();
    }
    return null;
  }

  DateTime? _parseExpiry(Map<String, dynamic> payload) {
    final rawExpiresAt = payload['expiresAt'];
    if (rawExpiresAt is String && rawExpiresAt.trim().isNotEmpty) {
      return DateTime.tryParse(rawExpiresAt.trim())?.toUtc();
    }
    if (rawExpiresAt is num) {
      final value = rawExpiresAt.toInt();
      final ms = value < 1000000000000 ? value * 1000 : value;
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }
    final rawExpiresIn = payload['expiresIn'];
    if (rawExpiresIn is num && rawExpiresIn > 0) {
      return _now().toUtc().add(Duration(seconds: rawExpiresIn.toInt()));
    }
    return null;
  }
}

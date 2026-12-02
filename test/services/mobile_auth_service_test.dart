import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:egdata_flutter/services/mobile_auth_service.dart';

void main() {
  group('MobileAuthService', () {
    const baseUrl = 'https://api.egdata.app/v1';

    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('returns X-API-Key header when apiKey is configured', () async {
      var httpCalls = 0;
      final client = MockClient((request) async {
        httpCalls++;
        return http.Response('{}', 200);
      });

      final service = MobileAuthService(
        client: client,
        baseUrl: baseUrl,
        apiKey: 'egk_test_static_key',
        appCheckTokenProvider: ({bool forceRefresh = false}) async {
          fail('App Check should not be called when apiKey is configured');
        },
      );

      final headers = await service.getAuthHeaders();

      expect(headers, {'X-API-Key': 'egk_test_static_key'});
      expect(httpCalls, 0);
    });

    test(
      'returns Authorization Bearer header when apiKey starts with egm_',
      () async {
        final service = MobileAuthService(
          client: MockClient((_) async => http.Response('{}', 200)),
          baseUrl: baseUrl,
          apiKey: 'egm_dev_token.signature',
        );

        final headers = await service.getAuthHeaders();

        expect(headers, {'Authorization': 'Bearer egm_dev_token.signature'});
      },
    );

    test(
      'exchanges App Check token for egm_ token and caches in memory and prefs',
      () async {
        var exchangeCalls = 0;
        var appCheckCalls = 0;
        final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
        final expiresAt = now.add(const Duration(hours: 1));

        final client = MockClient((request) async {
          exchangeCalls++;
          expect(request.method, 'POST');
          expect(request.url.toString(), '$baseUrl/auth/mobile-token');
          expect(request.headers['X-Firebase-AppCheck'], 'app-check-jwt-1');
          expect(request.headers['Accept'], 'application/json');
          expect(request.headers['User-Agent'], 'egdata.app/1.4.0 (mobile)');

          return http.Response(
            jsonEncode({
              'data': {
                'token': 'egm_payload.sig1',
                'expiresAt': expiresAt.toIso8601String(),
              },
              'meta': {'ttlSeconds': 3600},
            }),
            200,
          );
        });

        final service = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => now,
          appCheckTokenProvider: ({bool forceRefresh = false}) async {
            appCheckCalls++;
            return 'app-check-jwt-1';
          },
        );

        final first = await service.getAuthHeaders();
        final second = await service.getAuthHeaders();

        expect(first, {'Authorization': 'Bearer egm_payload.sig1'});
        expect(second, {'Authorization': 'Bearer egm_payload.sig1'});
        expect(exchangeCalls, 1);
        expect(appCheckCalls, 1);

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(MobileAuthService.tokenPrefKey),
          'egm_payload.sig1',
        );
        expect(
          prefs.getInt(MobileAuthService.tokenExpiryPrefKey),
          expiresAt.millisecondsSinceEpoch,
        );

        // New instance should reuse persisted SharedPreferences token.
        final secondService = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => now,
          appCheckTokenProvider: ({bool forceRefresh = false}) async {
            fail('Should reuse SharedPreferences cached token');
          },
        );
        final fromPrefs = await secondService.getAuthHeaders();
        expect(fromPrefs, {'Authorization': 'Bearer egm_payload.sig1'});
        expect(exchangeCalls, 1);
      },
    );

    test('supports flat { token, expiresAt } exchange response', () async {
      final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
      final expiresAt = now.add(const Duration(minutes: 30));

      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'token': 'egm_flat.sig',
            'expiresAt': expiresAt.millisecondsSinceEpoch,
          }),
          200,
        );
      });

      final service = MobileAuthService(
        client: client,
        baseUrl: baseUrl,
        apiKey: '',
        now: () => now,
        appCheckTokenProvider: ({bool forceRefresh = false}) async =>
            'app-check-flat',
      );

      final headers = await service.getAuthHeaders();
      expect(headers, {'Authorization': 'Bearer egm_flat.sig'});
    });

    test('deduplicates concurrent token exchanges (single-flight)', () async {
      var exchangeCalls = 0;
      var appCheckCalls = 0;
      final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
      final responseGate = Completer<void>();

      final client = MockClient((request) async {
        exchangeCalls++;
        await responseGate.future;
        return http.Response(
          jsonEncode({
            'data': {
              'token': 'egm_shared.sig',
              'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
            },
          }),
          200,
        );
      });

      final service = MobileAuthService(
        client: client,
        baseUrl: baseUrl,
        apiKey: '',
        now: () => now,
        appCheckTokenProvider: ({bool forceRefresh = false}) async {
          appCheckCalls++;
          return 'app-check-concurrent';
        },
      );

      final futures = [
        service.getAuthHeaders(),
        service.getAuthHeaders(),
        service.getAuthHeaders(),
      ];

      // Allow all calls to enter getAuthHeaders before completing HTTP exchange.
      await Future<void>.delayed(Duration.zero);
      responseGate.complete();

      final results = await Future.wait(futures);
      for (final headers in results) {
        expect(headers, {'Authorization': 'Bearer egm_shared.sig'});
      }
      expect(exchangeCalls, 1);
      expect(appCheckCalls, 1);
    });

    test(
      'refreshes token proactively when within 60-second expiry buffer',
      () async {
        var currentTime = DateTime.utc(2026, 12, 2, 10, 0, 0);
        var exchangeCount = 0;

        final client = MockClient((request) async {
          exchangeCount++;
          final expiry = currentTime.add(const Duration(minutes: 10));
          return http.Response(
            jsonEncode({
              'data': {
                'token': 'egm_token_$exchangeCount',
                'expiresAt': expiry.toIso8601String(),
              },
            }),
            200,
          );
        });

        final service = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => currentTime,
          appCheckTokenProvider: ({bool forceRefresh = false}) async =>
              'app-check-$exchangeCount',
        );

        final first = await service.getAuthHeaders();
        expect(first, {'Authorization': 'Bearer egm_token_1'});
        expect(exchangeCount, 1);

        // Advance to 50 seconds before expiry (inside 60s buffer).
        currentTime = currentTime.add(const Duration(minutes: 9, seconds: 10));

        final refreshed = await service.getAuthHeaders();
        expect(refreshed, {'Authorization': 'Bearer egm_token_2'});
        expect(exchangeCount, 2);
      },
    );

    test(
      'forceRefresh bypasses cache and requests fresh App Check token',
      () async {
        final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
        final forceFlags = <bool>[];
        var counter = 0;

        final client = MockClient((request) async {
          counter++;
          return http.Response(
            jsonEncode({
              'data': {
                'token': 'egm_forced_$counter',
                'expiresAt': now
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              },
            }),
            200,
          );
        });

        final service = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => now,
          appCheckTokenProvider: ({bool forceRefresh = false}) async {
            forceFlags.add(forceRefresh);
            return 'app-check-force-$forceRefresh';
          },
        );

        final first = await service.getAuthHeaders();
        final second = await service.getAuthHeaders(forceRefresh: true);

        expect(first, {'Authorization': 'Bearer egm_forced_1'});
        expect(second, {'Authorization': 'Bearer egm_forced_2'});
        expect(forceFlags, [false, true]);
      },
    );

    test(
      'clearCachedToken removes token from memory and SharedPreferences',
      () async {
        final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
        var counter = 0;

        final client = MockClient((request) async {
          counter++;
          return http.Response(
            jsonEncode({
              'data': {
                'token': 'egm_clear_$counter',
                'expiresAt': now
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              },
            }),
            200,
          );
        });

        final service = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => now,
          appCheckTokenProvider: ({bool forceRefresh = false}) async =>
              'app-check',
        );

        final first = await service.getAuthHeaders();
        expect(first, {'Authorization': 'Bearer egm_clear_1'});

        await service.clearCachedToken();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(MobileAuthService.tokenPrefKey), isNull);
        expect(prefs.getInt(MobileAuthService.tokenExpiryPrefKey), isNull);

        final afterClear = await service.getAuthHeaders();
        expect(afterClear, {'Authorization': 'Bearer egm_clear_2'});
        expect(counter, 2);
      },
    );

    test(
      'throws MobileAuthException when App Check returns null or throws',
      () async {
        final nullService = MobileAuthService(
          client: MockClient((_) async => http.Response('{}', 200)),
          baseUrl: baseUrl,
          apiKey: '',
          appCheckTokenProvider: ({bool forceRefresh = false}) async => null,
        );

        await expectLater(
          nullService.getAuthHeaders(),
          throwsA(
            isA<MobileAuthException>().having(
              (e) => e.code,
              'code',
              'APP_CHECK_EMPTY_TOKEN',
            ),
          ),
        );

        final errorService = MobileAuthService(
          client: MockClient((_) async => http.Response('{}', 200)),
          baseUrl: baseUrl,
          apiKey: '',
          appCheckTokenProvider: ({bool forceRefresh = false}) async {
            throw StateError('Play Integrity unavailable');
          },
        );

        await expectLater(
          errorService.getAuthHeaders(),
          throwsA(
            isA<MobileAuthException>().having(
              (e) => e.code,
              'code',
              'APP_CHECK_ERROR',
            ),
          ),
        );
      },
    );

    test(
      'throws MobileAuthException with RFC 9457 detail on HTTP error',
      () async {
        final client = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'type': 'https://api.egdata.app/problems/forbidden-app-id',
              'title': 'Forbidden',
              'status': 403,
              'detail': 'App ID is not allowed.',
              'code': 'FORBIDDEN_APP_ID',
            }),
            403,
            headers: {'content-type': 'application/problem+json'},
          );
        });

        final service = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          appCheckTokenProvider: ({bool forceRefresh = false}) async =>
              'bad-app-check',
        );

        await expectLater(
          service.getAuthHeaders(),
          throwsA(
            isA<MobileAuthException>()
                .having((e) => e.statusCode, 'statusCode', 403)
                .having((e) => e.code, 'code', 'FORBIDDEN_APP_ID')
                .having((e) => e.message, 'message', 'App ID is not allowed.'),
          ),
        );
      },
    );
  });
}

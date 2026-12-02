import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:egdata_flutter/services/api_service.dart';
import 'package:egdata_flutter/services/mobile_auth_service.dart';

void main() {
  group('ApiService (/v1)', () {
    const baseUrl = 'https://api.egdata.app/v1';

    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    Map<String, dynamic> sampleOfferJson({
      String id = 'offer1',
      String title = 'Awesome Game',
      String offerType = 'BASE_GAME',
      int? position,
    }) {
      return {
        'id': id,
        'title': title,
        'namespace': 'ns1',
        'description': 'Description',
        'effectiveDate': '2023-01-01T00:00:00.000Z',
        'offerType': offerType,
        'keyImages': [],
        'seller': {'id': 's1', 'name': 'Seller 1'},
        'productSlug': 'slug1',
        'urlSlug': 'url1',
        'items': [],
        'customAttributes': <String, dynamic>{},
        'categories': <String>[],
        'tags': <dynamic>[],
        'price': {
          'currencyCode': 'USD',
          'precision': 2,
          'originalPrice': 2000,
          'discountPrice': 1000,
          'price': {
            'currencyCode': 'USD',
            'precision': 2,
            'originalPrice': 2000,
            'discountPrice': 1000,
          },
        },
        if (position != null) 'position': position,
      };
    }

    test(
      'getFreeGames unwraps v1 envelope and sends standard headers',
      () async {
        final mockEnvelope = {
          'data': [
            {
              'id': 'game1',
              'title': 'Free Game 1',
              'namespace': 'ns1',
              'description': 'Desc 1',
              'effectiveDate': '2023-01-01T00:00:00.000Z',
              'creationDate': '2023-01-01T00:00:00.000Z',
              'lastModifiedDate': '2023-01-01T00:00:00.000Z',
              'offerType': 'BASE_GAME',
              'viewableDate': '2023-01-01T00:00:00.000Z',
              'isCodeRedemptionOnly': false,
              'keyImages': [],
              'seller': {'id': 's1', 'name': 'Seller 1'},
              'productSlug': 'slug1',
              'urlSlug': 'url1',
              'items': [],
              'categories': [],
              'tags': [],
              'price': {
                'currencyCode': 'USD',
                'originalPrice': 1999,
                'discountPrice': 0,
                'price': {
                  'currencyCode': 'USD',
                  'originalPrice': 1999,
                  'discountPrice': 0,
                },
              },
              'giveaway': {
                'id': 'game1',
                'offerId': 'game1',
                'startDate': '2026-12-01T16:00:00.000Z',
                'endDate': '2026-12-08T16:00:00.000Z',
                'platform': null,
              },
            },
          ],
          'meta': {'country': 'US', 'region': 'US', 'count': 1},
        };

        final client = MockClient((request) async {
          expect(request.url.toString(), '$baseUrl/free-games?country=US');
          expect(request.method, 'GET');
          expect(request.headers['Accept'], 'application/json');
          expect(request.headers['User-Agent'], 'egdata.app/1.4.0 (mobile)');
          return http.Response(jsonEncode(mockEnvelope), 200);
        });

        final apiService = ApiService(client: client);
        final freeGames = await apiService.getFreeGames(country: 'US');

        expect(freeGames, hasLength(1));
        expect(freeGames.first.title, 'Free Game 1');
        expect(freeGames.first.price?.originalPrice, 1999);
        expect(freeGames.first.giveaway?.offerId, 'game1');
      },
    );

    test('getOffer unwraps v1 envelope and forwards country', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), '$baseUrl/offers/offer1?country=ES');
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode({
            'data': sampleOfferJson(),
            'meta': {'country': 'ES'},
          }),
          200,
        );
      });

      final apiService = ApiService(client: client);
      final offer = await apiService.getOffer('offer1', country: 'ES');

      expect(offer.id, 'offer1');
      expect(offer.title, 'Awesome Game');
      expect(offer.price?.totalPrice?.discountPrice, 1000);
    });

    test(
      'getOfferPrice unwraps v1 data.price and returns null on 404',
      () async {
        final client = MockClient((request) async {
          if (request.url.path.contains('missing')) {
            return http.Response(
              jsonEncode({
                'status': 404,
                'code': 'PRICE_NOT_FOUND',
                'detail': 'No US price is available for this offer.',
              }),
              404,
              headers: {'content-type': 'application/problem+json'},
            );
          }
          expect(
            request.url.toString(),
            '$baseUrl/offers/offer1/price?country=US',
          );
          return http.Response(
            jsonEncode({
              'data': {
                'offerId': 'offer1',
                'region': 'US',
                'currencyCode': 'USD',
                'precision': 2,
                'originalPrice': 2000,
                'discountPrice': 1000,
                'price': {
                  'currencyCode': 'USD',
                  'precision': 2,
                  'originalPrice': 2000,
                  'discountPrice': 1000,
                },
              },
              'meta': {'country': 'US', 'region': 'US'},
            }),
            200,
          );
        });

        final apiService = ApiService(client: client);
        final price = await apiService.getOfferPrice('offer1');
        expect(price?.currencyCode, 'USD');
        expect(price?.discountPrice, 1000);

        final missing = await apiService.getOfferPrice('missing');
        expect(missing, isNull);
      },
    );

    test(
      'search uses GET /v1/search with flat query params, cursor, fields=card, and parses meta',
      () async {
        final client = MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/v1/search');
          expect(request.url.queryParameters, {
            'title': 'cyber',
            'offerType': 'BASE_GAME',
            'tags': '1216,1370',
            'categories': 'games',
            'seller': 'seller-1',
            'developerDisplayName': 'Dev Studio',
            'publisherDisplayName': 'Pub Corp',
            'priceMin': '500',
            'priceMax': '3000',
            'onSale': 'true',
            'isLowestPrice': 'true',
            'isLowestPriceEver': 'true',
            'pastGiveaways': 'false',
            'excludeBlockchain': 'true',
            'sortBy': 'discountPercent',
            'sortDir': 'desc',
            'limit': '20',
            'cursor': 'cur_page_1',
            'country': 'US',
            'fields': 'card',
          });

          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'card-1',
                  'namespace': 'ns-card',
                  'title': 'Cyber Card',
                  'offerType': 'BASE_GAME',
                  'keyImages': [
                    {'type': 'OfferImageTall', 'url': 'https://img/1.jpg'},
                  ],
                  'seller': {'id': 's1', 'name': 'Seller'},
                  'tags': [
                    {'id': '1216', 'name': 'Action'},
                  ],
                  'prePurchase': false,
                  'releaseDate': '2025-05-01T00:00:00.000Z',
                  'price': {
                    'currencyCode': 'USD',
                    'precision': 2,
                    'originalPrice': 4999,
                    'discountPrice': 1999,
                  },
                },
              ],
              'meta': {
                'country': 'US',
                'region': 'US',
                'pagination': {
                  'limit': 20,
                  'hasMore': true,
                  'nextCursor': 'cur_page_2',
                  'total': 142,
                },
                'facets': {
                  'priceStats': {
                    'min': 0,
                    'max': 9999,
                    'avg': 1999.5,
                    'count': 142,
                  },
                  'offerType': {
                    'buckets': [
                      {'key': 'BASE_GAME', 'doc_count': 120},
                    ],
                  },
                },
                'result': {'tookMs': 18, 'timedOut': false},
              },
            }),
            200,
          );
        });

        final apiService = ApiService(client: client);
        final response = await apiService.search(
          const SearchRequest(
            title: 'cyber',
            offerType: SearchOfferType.baseGame,
            tags: ['1216', '1370'],
            categories: ['games'],
            seller: 'seller-1',
            developerDisplayName: 'Dev Studio',
            publisherDisplayName: 'Pub Corp',
            price: PriceRange(min: 500, max: 3000),
            onSale: true,
            isLowestPrice: true,
            isLowestPriceEver: true,
            pastGiveaways: false,
            excludeBlockchain: true,
            sortBy: SearchSortBy.discountPercent,
            sortDir: SearchSortDir.desc,
            limit: 20,
            cursor: 'cur_page_1',
          ),
          country: 'US',
          fields: 'card',
        );

        expect(response.total, 142);
        expect(response.limit, 20);
        expect(response.hasMore, isTrue);
        expect(response.nextCursor, 'cur_page_2');
        expect(response.offers, hasLength(1));
        expect(response.offers.first.id, 'card-1');
        expect(response.offers.first.price?.totalPrice?.discountPrice, 1999);
        expect(response.aggregations?.priceStats?.max, 9999.0);
        expect(
          response.aggregations?.offerType?.buckets.first.key,
          'BASE_GAME',
        );
        expect(response.meta?.ms, 18);
        expect(response.meta?.timedOut, isFalse);
      },
    );

    test(
      'getOfferPriceHistory formats since as strict UTC without microseconds and paginates',
      () async {
        final requestedQueries = <Map<String, String>>[];
        final client = MockClient((request) async {
          expect(request.url.path, '/v1/offers/offer1/price-history');
          requestedQueries.add(request.url.queryParameters);
          if (request.url.queryParameters['cursor'] == null) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    '_id': 'p1',
                    'region': 'EURO',
                    'offerId': 'offer1',
                    'price': {
                      'currencyCode': 'EUR',
                      'originalPrice': 5999,
                      'discountPrice': 2999,
                      'discount': 3000,
                    },
                    'updatedAt': '2026-01-15T12:00:00.000Z',
                  },
                ],
                'meta': {
                  'pagination': {
                    'limit': 1,
                    'hasMore': true,
                    'nextCursor': 'ph_cursor_2',
                    'total': 2,
                  },
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'data': [
                {
                  '_id': 'p2',
                  'region': 'EURO',
                  'offerId': 'offer1',
                  'price': {
                    'currencyCode': 'EUR',
                    'originalPrice': 5999,
                    'discountPrice': 5999,
                    'discount': 0,
                  },
                  'updatedAt': '2026-01-01T12:00:00.000Z',
                },
              ],
              'meta': {
                'pagination': {
                  'limit': 1,
                  'hasMore': false,
                  'nextCursor': null,
                  'total': 2,
                },
              },
            }),
            200,
          );
        });

        final apiService = ApiService(client: client);
        final sinceWithMicros = DateTime.utc(2025, 1, 31, 8, 5, 9, 123, 456);
        final all = await apiService.getAllOfferPriceHistory(
          'offer1',
          region: 'EURO',
          since: sinceWithMicros,
          limit: 1,
        );

        expect(all, hasLength(2));
        expect(all[0].id, 'p1');
        expect(all[1].id, 'p2');
        expect(requestedQueries[0]['since'], '2025-01-31T08:05:09Z');
        expect(requestedQueries[0]['region'], 'EURO');
        expect(requestedQueries[1]['cursor'], 'ph_cursor_2');
      },
    );

    test('getOfferPolls unwraps data.poll and handles null poll', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/v1/offers/with-poll/polls') {
          return http.Response(
            jsonEncode({
              'data': {
                'poll': {'_id': 'ns1', 'averageRating': 4.7},
              },
              'meta': {},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'data': {'poll': null},
            'meta': {},
          }),
          200,
        );
      });

      final apiService = ApiService(client: client);
      final poll = await apiService.getOfferPolls('with-poll');
      expect(poll?.id, 'ns1');
      expect(poll?.data?['averageRating'], 4.7);

      final empty = await apiService.getOfferPolls('no-poll');
      expect(empty, isNull);
    });

    test(
      'getBaseGameBySandbox returns null when meta.isItem or data.isItem is true',
      () async {
        final client = MockClient((request) async {
          if (request.url.path == '/v1/sandboxes/sb-item/base-game') {
            return http.Response(
              jsonEncode({
                'data': {'id': 'item1', 'title': 'Executable', 'isItem': true},
                'meta': {'isItem': true},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'data': sampleOfferJson(id: 'base1', title: 'Base Game'),
              'meta': {'isItem': false},
            }),
            200,
          );
        });

        final apiService = ApiService(client: client);
        final itemFallback = await apiService.getBaseGameBySandbox('sb-item');
        expect(itemFallback, isNull);

        final baseGame = await apiService.getBaseGameBySandbox('sb-offer');
        expect(baseGame?.id, 'base1');
        expect(baseGame?.title, 'Base Game');
      },
    );

    test('discovery endpoints match strict v1 query parameter rules', () async {
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/v1/offers/top-sellers':
            expect(request.url.queryParameters.containsKey('country'), isFalse);
            expect(request.url.queryParameters['limit'], '5');
            return http.Response(
              jsonEncode({
                'data': [sampleOfferJson(id: 'top1', position: 1)],
                'meta': {
                  'pagination': {'limit': 5, 'hasMore': false},
                },
              }),
              200,
            );
          case '/v1/offers/featured-discounts':
            expect(request.url.queryParameters['country'], 'US');
            expect(request.url.queryParameters.containsKey('limit'), isFalse);
            return http.Response(
              jsonEncode({
                'data': [
                  sampleOfferJson(id: 'f1'),
                  sampleOfferJson(id: 'f2'),
                  sampleOfferJson(id: 'f3'),
                ],
                'meta': {'count': 3},
              }),
              200,
            );
          case '/v1/offers/upcoming':
          case '/v1/offers/latest-released':
            expect(request.url.queryParameters['country'], 'US');
            expect(request.url.queryParameters['limit'], '8');
            return http.Response(
              jsonEncode({
                'data': [sampleOfferJson(id: 'u1')],
                'meta': {
                  'pagination': {'limit': 8, 'hasMore': false},
                },
              }),
              200,
            );
          case '/v1/changelist':
            expect(request.url.queryParameters['limit'], '10');
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    '_id': 'chg1',
                    'timestamp': '2026-12-01T12:00:00.000Z',
                    'metadata': {
                      'contextType': 'offer',
                      'contextId': 'offer1',
                      'context': {'title': 'Awesome Game'},
                      'changes': [
                        {
                          'changeType': 'update',
                          'field': 'title',
                          'oldValue': 'Old',
                          'newValue': 'New',
                        },
                      ],
                    },
                  },
                ],
                'meta': {
                  'pagination': {
                    'limit': 10,
                    'hasMore': true,
                    'nextCursor': 'chg_cur_2',
                    'total': 500,
                  },
                },
              }),
              200,
            );
          default:
            return http.Response('Not Found', 404);
        }
      });

      final apiService = ApiService(client: client);
      final top = await apiService.getTopSellers(limit: 5);
      expect(top.single.position, 1);

      final featured = await apiService.getFeaturedDiscounts(limit: 2);
      expect(featured, hasLength(2));

      final upcoming = await apiService.getUpcomingOffers(limit: 8);
      expect(upcoming.single.id, 'u1');

      final latest = await apiService.getLatestReleased(limit: 8);
      expect(latest.single.id, 'u1');

      final recent = await apiService.getRecentChangelog(limit: 10);
      expect(recent.elements.single.contextTitle, 'Awesome Game');
      expect(recent.nextCursor, 'chg_cur_2');
      expect(recent.hasMore, isTrue);
      expect(recent.total, 500);
    });

    test(
      'getOfferRegionalPrices and getOfferBundle parse v1 envelopes',
      () async {
        final client = MockClient((request) async {
          if (request.url.path == '/v1/offers/o1/regional-price') {
            return http.Response(
              jsonEncode({
                'data': {
                  'US': {
                    'currentPrice': {
                      'offerId': 'o1',
                      'region': 'US',
                      'currencyCode': 'USD',
                      'precision': 2,
                      'originalPrice': 5999,
                      'discountPrice': 2999,
                      'price': {
                        'currencyCode': 'USD',
                        'precision': 2,
                        'originalPrice': 5999,
                        'discountPrice': 2999,
                        'discount': 3000,
                      },
                    },
                    'maxPrice': 5999,
                    'minPrice': 1999,
                    'currentPriceUsd': 2999,
                    'currentOriginalPriceUsd': 5999,
                    'maxPriceUsd': 5999,
                    'minPriceUsd': 1999,
                  },
                  'TR': {
                    'currentPrice': {
                      'offerId': 'o1',
                      'region': 'TR',
                      'currencyCode': 'TRY',
                      'precision': 2,
                      'originalPrice': 50000,
                      'discountPrice': 25000,
                    },
                    'maxPrice': 50000,
                    'minPrice': 20000,
                    'currentPriceUsd': 1499,
                    'currentOriginalPriceUsd': 2999,
                    'maxPriceUsd': 2999,
                    'minPriceUsd': 1200,
                  },
                },
                'meta': {'grouped': true, 'regions': 2},
              }),
              200,
            );
          }
          if (request.url.path == '/v1/offers/b1/bundle') {
            return http.Response(
              jsonEncode({
                'data': {
                  'offers': [sampleOfferJson(id: 'sub1', title: 'Sub Game')],
                  'bundlePrice': {
                    'currencyCode': 'USD',
                    'originalPrice': 4000,
                    'discountPrice': 2500,
                  },
                  'totalPrice': {
                    'currencyCode': 'USD',
                    'originalPrice': 6000,
                    'discountPrice': 5000,
                  },
                },
                'meta': {'count': 1},
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final apiService = ApiService(client: client);
        final regional = await apiService.getOfferRegionalPrices('o1');
        expect(regional.length, 2);
        expect(regional.cheapest?.region, 'TR');
        expect(regional.forRegion('US')?.discountPercent, 50);

        final bundle = await apiService.getOfferBundle('b1');
        expect(bundle?.offers.single.title, 'Sub Game');
        expect(bundle?.bundlePrice?.discountPrice, 2500);
        expect(bundle?.totalPrice?.originalPrice, 6000);
      },
    );

    test(
      'parses RFC 9457 application/problem+json errors with Retry-After',
      () async {
        final client = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'type': 'https://api.egdata.app/problems/rate-limited',
              'title': 'Too Many Requests',
              'status': 429,
              'detail': 'Rate limit exceeded for search policy.',
              'code': 'RATE_LIMITED',
              'requestId': 'req_abc123',
            }),
            429,
            headers: {
              'content-type': 'application/problem+json',
              'x-request-id': 'req_abc123',
              'retry-after': '15',
            },
          );
        });

        final apiService = ApiService(client: client);
        await expectLater(
          apiService.getOffer('offer1'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 429)
                .having((e) => e.code, 'code', 'RATE_LIMITED')
                .having((e) => e.requestId, 'requestId', 'req_abc123')
                .having(
                  (e) => e.retryAfter,
                  'retryAfter',
                  const Duration(seconds: 15),
                )
                .having(
                  (e) => e.message,
                  'message',
                  'Rate limit exceeded for search policy.',
                ),
          ),
        );
      },
    );

    test(
      'retries once on 401 after clearing cached token and force-refreshing',
      () async {
        final now = DateTime.utc(2026, 12, 2, 10, 0, 0);
        var tokenExchangeCount = 0;
        var offerAttempts = 0;
        final seenAuthHeaders = <String?>[];

        final client = MockClient((request) async {
          if (request.url.path == '/v1/auth/mobile-token') {
            tokenExchangeCount++;
            return http.Response(
              jsonEncode({
                'data': {
                  'token': 'egm_token_$tokenExchangeCount',
                  'expiresAt': now
                      .add(const Duration(hours: 1))
                      .toIso8601String(),
                },
              }),
              200,
            );
          }

          if (request.url.path == '/v1/offers/offer1') {
            offerAttempts++;
            seenAuthHeaders.add(request.headers['Authorization']);
            if (offerAttempts == 1) {
              return http.Response(
                jsonEncode({
                  'status': 401,
                  'code': 'EXPIRED_MOBILE_TOKEN',
                  'detail': 'The mobile ephemeral token has expired.',
                }),
                401,
                headers: {'content-type': 'application/problem+json'},
              );
            }
            return http.Response(
              jsonEncode({'data': sampleOfferJson(), 'meta': {}}),
              200,
            );
          }

          return http.Response('Not Found', 404);
        });

        final authService = MobileAuthService(
          client: client,
          baseUrl: baseUrl,
          apiKey: '',
          now: () => now,
          appCheckTokenProvider: ({bool forceRefresh = false}) async =>
              'app-check-$forceRefresh',
        );
        final apiService = ApiService(
          client: client,
          authService: authService,
          baseUrl: baseUrl,
        );

        final offer = await apiService.getOffer('offer1');

        expect(offer.title, 'Awesome Game');
        expect(tokenExchangeCount, 2);
        expect(offerAttempts, 2);
        expect(seenAuthHeaders, ['Bearer egm_token_1', 'Bearer egm_token_2']);
      },
    );

    test(
      'bulkGetItemOffers unwraps v1 envelope and falls back on 404',
      () async {
        final requestedPaths = <String>[];
        final client = MockClient((request) async {
          requestedPaths.add(request.url.path);
          if (request.url.path == '/v1/items/bulk/offers') {
            return http.Response('Not Found', 404);
          }
          if (request.url.path == '/v1/items/item-base/offer') {
            return http.Response(
              jsonEncode({
                'data': sampleOfferJson(id: 'offer-base', title: 'Base Game'),
                'meta': {},
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final apiService = ApiService(client: client);
        final first = await apiService.bulkGetItemOffers(['item-base']);
        final second = await apiService.bulkGetItemOffers(['item-base']);

        expect(first['item-base']?.title, 'Base Game');
        expect(second['item-base']?.title, 'Base Game');
        expect(
          requestedPaths.where((p) => p == '/v1/items/bulk/offers').length,
          1,
        );
      },
    );

    test('handles SocketException (Network Error)', () async {
      final client = MockClient((request) async {
        throw const SocketException('No internet');
      });

      final apiService = ApiService(client: client);

      expect(
        () => apiService.getFreeGames(),
        throwsA(
          predicate(
            (e) => e is ApiException && e.message.contains('Network error'),
          ),
        ),
      );
    });
  });
}

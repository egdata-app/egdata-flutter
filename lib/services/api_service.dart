// Dart libraries
import 'dart:convert';
import 'dart:io';

// Package imports
import 'package:http/http.dart' as http;

// Local imports
import '../models/api/api.dart';
import 'mobile_auth_service.dart';

export '../models/api/api.dart';

/// Exception thrown when an egdata.app API request fails.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;
  final String? requestId;
  final Duration? retryAfter;

  ApiException(
    this.message, [
    this.statusCode,
    this.code,
    this.requestId,
    this.retryAfter,
  ]);

  ApiException.problem({
    required this.message,
    this.statusCode,
    this.code,
    this.requestId,
    this.retryAfter,
  });

  @override
  String toString() {
    final parts = <String>[
      if (statusCode != null) 'status: $statusCode',
      if (code != null && code!.isNotEmpty) 'code: $code',
      if (requestId != null && requestId!.isNotEmpty) 'requestId: $requestId',
    ];
    return 'ApiException: $message'
        '${parts.isNotEmpty ? ' (${parts.join(', ')})' : ''}';
  }
}

/// Centralized `/v1` API service for `api.egdata.app`.
class ApiService {
  static const String defaultBaseUrl = MobileAuthService.defaultBaseUrl;
  static const String userAgent = 'egdata.app/1.4.0 (mobile)';

  final http.Client _client;
  final bool _ownsClient;
  final MobileAuthService? _authService;
  final String baseUrl;
  bool _bulkItemOffersSupported = true;

  ApiService({
    http.Client? client,
    MobileAuthService? authService,
    String? baseUrl,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _authService =
           authService ??
           (client == null
               ? (baseUrl == null
                     ? MobileAuthService.instance
                     : MobileAuthService(baseUrl: baseUrl))
               : null),
       baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl);

  static String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Formats a [DateTime] as strict UTC ISO 8601 without fractional seconds
  /// (`yyyy-MM-ddTHH:mm:ssZ`), as required by `/v1` timestamp query parameters.
  static String formatUtcTimestamp(DateTime dateTime) {
    final utc = dateTime.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    final h = utc.hour.toString().padLeft(2, '0');
    final min = utc.minute.toString().padLeft(2, '0');
    final s = utc.second.toString().padLeft(2, '0');
    return '$y-$m-${d}T$h:$min:${s}Z';
  }

  Uri _buildUri(String endpoint, {Map<String, String>? queryParams}) {
    final uri = Uri.parse('$baseUrl$endpoint');
    if (queryParams == null || queryParams.isEmpty) {
      return uri;
    }
    final merged = <String, String>{...uri.queryParameters, ...queryParams};
    return uri.replace(queryParameters: merged);
  }

  Future<Map<String, String>> _buildHeaders({
    bool forceRefresh = false,
    Map<String, String>? extra,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': userAgent,
    };
    if (extra != null) {
      headers.addAll(extra);
    }
    if (_authService != null) {
      try {
        final authHeaders = await _authService.getAuthHeaders(
          forceRefresh: forceRefresh,
        );
        headers.addAll(authHeaders);
      } on MobileAuthException catch (e) {
        throw ApiException.problem(
          message: e.message,
          statusCode: e.statusCode ?? 401,
          code: e.code ?? 'MOBILE_AUTH_FAILED',
        );
      }
    }
    return headers;
  }

  Future<http.Response> _sendWithRetry(
    Future<http.Response> Function(Map<String, String> headers) send, {
    Map<String, String>? extraHeaders,
  }) async {
    var retried = false;
    while (true) {
      final headers = await _buildHeaders(
        forceRefresh: retried,
        extra: extraHeaders,
      );
      http.Response response;
      try {
        response = await send(headers);
      } on SocketException catch (e) {
        if (e.message.contains('cancelled') ||
            e.message.contains('Connection attempt cancelled')) {
          throw ApiException('Request cancelled', null);
        }
        throw ApiException('Network error: ${e.message}', null);
      } on http.ClientException catch (e) {
        if (e.message.contains('cancelled') ||
            e.message.contains('Connection attempt cancelled') ||
            e.message.contains('Connection closed')) {
          throw ApiException('Request cancelled', null);
        }
        throw ApiException('Client error: ${e.message}', null);
      }

      if (response.statusCode == 401 && _authService != null && !retried) {
        retried = true;
        await _authService.clearCachedToken();
        continue;
      }

      return response;
    }
  }

  ApiException _parseError(
    String method,
    String endpoint,
    http.Response response,
  ) {
    final headerRequestId = response.headers['x-request-id'];
    final retryAfter = _parseRetryAfter(response.headers['retry-after']);
    String message = '$method $endpoint failed';
    String? code;
    String? requestId = headerRequestId;
    int statusCode = response.statusCode;

    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final detail = decoded['detail'] as String?;
          final title = decoded['title'] as String?;
          final fallbackMsg = decoded['message'] as String?;
          if (detail != null && detail.isNotEmpty) {
            message = detail;
          } else if (title != null && title.isNotEmpty) {
            message = title;
          } else if (fallbackMsg != null && fallbackMsg.isNotEmpty) {
            message = fallbackMsg;
          }
          code = decoded['code'] as String?;
          final bodyRequestId = decoded['requestId'] as String?;
          if (bodyRequestId != null && bodyRequestId.isNotEmpty) {
            requestId = bodyRequestId;
          }
          final bodyStatus = decoded['status'];
          if (bodyStatus is int) {
            statusCode = bodyStatus;
          }
        }
      } catch (_) {
        // Non-JSON response body; retain default message.
      }
    }

    return ApiException.problem(
      message: message,
      statusCode: statusCode,
      code: code,
      requestId: requestId,
      retryAfter: retryAfter,
    );
  }

  static Duration? _parseRetryAfter(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    final seconds = int.tryParse(trimmed);
    if (seconds != null) {
      return Duration(seconds: seconds < 0 ? 0 : seconds);
    }
    try {
      final target = HttpDate.parse(trimmed).toUtc();
      final diff = target.difference(DateTime.now().toUtc());
      return diff.isNegative ? Duration.zero : diff;
    } catch (_) {
      return null;
    }
  }

  /// Sends a GET request and returns the `{ data, meta }` envelope.
  Future<Map<String, dynamic>> _getEnvelope(
    String endpoint, {
    Map<String, String>? queryParams,
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);
    final response = await _sendWithRetry(
      (headers) => _client.get(uri, headers: headers),
    );

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
        return decoded;
      }
      return {'data': decoded, 'meta': <String, dynamic>{}};
    }

    throw _parseError('GET', endpoint, response);
  }

  /// Sends a GET request and unwraps the `data` field of the v1 envelope.
  Future<dynamic> _getData(
    String endpoint, {
    Map<String, String>? queryParams,
  }) async {
    final envelope = await _getEnvelope(endpoint, queryParams: queryParams);
    return envelope['data'];
  }

  /// Sends a POST request and unwraps the `data` field of the v1 envelope.
  Future<dynamic> _postData(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? queryParams,
  }) async {
    final uri = _buildUri(endpoint, queryParams: queryParams);
    final encodedBody = jsonEncode(body);
    final response = await _sendWithRetry(
      (headers) => _client.post(uri, headers: headers, body: encodedBody),
      extraHeaders: const {'Content-Type': 'application/json'},
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
        return decoded['data'];
      }
      return decoded;
    }

    throw _parseError('POST', endpoint, response);
  }

  // ============================================
  // Free Games & Discovery Endpoints
  // ============================================

  /// Fetches all currently active and upcoming free games.
  Future<List<FreeGame>> getFreeGames({String? country}) async {
    final queryParams = <String, String>{
      if (country != null && country.isNotEmpty) 'country': country,
    };
    final data = await _getData('/free-games', queryParams: queryParams);
    if (data is! List<dynamic>) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(FreeGame.fromJson)
        .toList();
  }

  /// Fetches free games statistics.
  Future<FreeGamesStats> getFreeGamesStats({String country = 'US'}) async {
    final data =
        await _getData('/free-games/stats', queryParams: {'country': country})
            as Map<String, dynamic>;
    return FreeGamesStats.fromJson(data);
  }

  /// Fetches homepage statistics.
  Future<HomepageStats> getHomepageStats({String country = 'US'}) async {
    final data =
        await _getData('/stats/homepage', queryParams: {'country': country})
            as Map<String, dynamic>;
    return HomepageStats.fromJson(data);
  }

  /// Fetches genres with their top offers.
  Future<List<GenreWithOffers>> getGenres() async {
    final data = await _getData('/offers/genres');
    if (data is! List<dynamic>) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(GenreWithOffers.fromJson)
        .toList();
  }

  /// Fetches top-selling offers.
  ///
  /// Note: `/v1/offers/top-sellers` strictly accepts `locale`, `limit`, and
  /// `cursor` (not `country`). [country] is retained on the signature for
  /// caller consistency.
  Future<List<Offer>> getTopSellers({
    String country = 'US',
    int limit = 10,
    String? cursor,
  }) async {
    final queryParams = <String, String>{
      'limit': limit.toString(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final data = await _getData(
      '/offers/top-sellers',
      queryParams: queryParams,
    );
    if (data is! List<dynamic>) return [];
    return data.whereType<Map<String, dynamic>>().map(Offer.fromJson).toList();
  }

  /// Fetches featured discounted offers.
  ///
  /// Note: `/v1/offers/featured-discounts` strictly accepts `country` and
  /// `locale` (not `limit`), so [limit] is applied client-side.
  Future<List<Offer>> getFeaturedDiscounts({
    String country = 'US',
    int limit = 10,
  }) async {
    final data = await _getData(
      '/offers/featured-discounts',
      queryParams: {'country': country},
    );
    if (data is! List<dynamic>) return [];
    final offers = data
        .whereType<Map<String, dynamic>>()
        .map(Offer.fromJson)
        .toList();
    if (limit > 0 && offers.length > limit) {
      return offers.sublist(0, limit);
    }
    return offers;
  }

  /// Fetches upcoming offers ordered by release date ascending.
  Future<List<Offer>> getUpcomingOffers({
    String country = 'US',
    int limit = 10,
    String? cursor,
  }) async {
    final queryParams = <String, String>{
      'country': country,
      'limit': limit.toString(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final data = await _getData('/offers/upcoming', queryParams: queryParams);
    if (data is! List<dynamic>) return [];
    return data.whereType<Map<String, dynamic>>().map(Offer.fromJson).toList();
  }

  /// Fetches recently released offers ordered by release date descending.
  Future<List<Offer>> getLatestReleased({
    String country = 'US',
    int limit = 10,
    String? cursor,
  }) async {
    final queryParams = <String, String>{
      'country': country,
      'limit': limit.toString(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final data = await _getData(
      '/offers/latest-released',
      queryParams: queryParams,
    );
    if (data is! List<dynamic>) return [];
    return data.whereType<Map<String, dynamic>>().map(Offer.fromJson).toList();
  }

  /// Fetches recent global catalog changes for the activity pulse.
  Future<ChangelogResponse> getRecentChangelog({
    int limit = 10,
    String? cursor,
  }) async {
    final queryParams = <String, String>{
      'limit': limit.toString(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final envelope = await _getEnvelope(
      '/changelist',
      queryParams: queryParams,
    );
    return ChangelogResponse.fromJson(envelope);
  }

  // ============================================
  // Search Endpoint
  // ============================================

  /// Searches for offers using `GET /v1/search` with flat query parameters and
  /// cursor pagination.
  Future<SearchResponse> search(
    SearchRequest request, {
    String country = 'US',
    String? fields,
  }) async {
    final queryParams = request.toQueryParameters(
      country: country,
      fields: fields,
    );
    final envelope = await _getEnvelope('/search', queryParams: queryParams);
    return SearchResponse.fromV1Json(envelope);
  }

  // ============================================
  // Offer Detail Endpoints
  // ============================================

  /// Fetches offer details including optional localized pricing.
  Future<Offer> getOffer(String offerId, {String? country}) async {
    final queryParams = <String, String>{
      if (country != null && country.isNotEmpty) 'country': country,
    };
    final data =
        await _getData('/offers/$offerId', queryParams: queryParams)
            as Map<String, dynamic>;
    return Offer.fromJson(data);
  }

  /// Fetches price information for an offer in a specific country.
  Future<TotalPrice?> getOfferPrice(
    String offerId, {
    String country = 'US',
  }) async {
    try {
      final data = await _getData(
        '/offers/$offerId/price',
        queryParams: {'country': country},
      );
      if (data is! Map<String, dynamic>) return null;
      final nested = data['price'] ?? data['totalPrice'];
      if (nested is Map<String, dynamic>) {
        return TotalPrice.fromJson(nested);
      }
      if (data.containsKey('originalPrice') ||
          data.containsKey('discountPrice')) {
        return TotalPrice.fromJson(data);
      }
      return null;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches a single paginated page of price history for an offer.
  ///
  /// Supply either [region] (e.g. `"US"`, `"EURO"`) or [country] (e.g. `"US"`).
  /// When neither is provided, defaults to `country=US`.
  Future<PriceHistoryPage> getOfferPriceHistory(
    String offerId, {
    String? region,
    String? country,
    DateTime? since,
    int limit = 100,
    String? cursor,
  }) async {
    try {
      final queryParams = <String, String>{'limit': limit.toString()};
      if (region != null && region.isNotEmpty) {
        queryParams['region'] = region;
      } else if (country != null && country.isNotEmpty) {
        queryParams['country'] = country;
      } else {
        queryParams['country'] = 'US';
      }
      if (since != null) {
        queryParams['since'] = formatUtcTimestamp(since);
      }
      if (cursor != null && cursor.isNotEmpty) {
        queryParams['cursor'] = cursor;
      }

      final envelope = await _getEnvelope(
        '/offers/$offerId/price-history',
        queryParams: queryParams,
      );
      return PriceHistoryPage.fromV1Json(envelope);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return PriceHistoryPage(entries: const [], limit: limit);
      }
      rethrow;
    }
  }

  /// Automatically paginates `getOfferPriceHistory` up to [maxPages] pages
  /// (default 5) and returns all entries combined for charting.
  Future<List<PriceHistoryEntry>> getAllOfferPriceHistory(
    String offerId, {
    String? region,
    String? country,
    DateTime? since,
    int limit = 100,
    int maxPages = 5,
  }) async {
    final allEntries = <PriceHistoryEntry>[];
    String? cursor;

    for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
      final page = await getOfferPriceHistory(
        offerId,
        region: region,
        country: country,
        since: since,
        limit: limit,
        cursor: cursor,
      );
      allEntries.addAll(page.entries);
      if (!page.hasMore ||
          page.nextCursor == null ||
          page.nextCursor!.isEmpty) {
        break;
      }
      cursor = page.nextCursor;
    }

    return allEntries;
  }

  /// Fetches regional price comparisons across all eligible pricing regions.
  Future<RegionalPrices> getOfferRegionalPrices(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/regional-price');
      if (data is Map<String, dynamic>) {
        return RegionalPrices.fromJson(data);
      }
      return const RegionalPrices(byRegion: {});
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return const RegionalPrices(byRegion: {});
      }
      rethrow;
    }
  }

  /// Fetches cursor-paginated changelog/update history for an offer.
  Future<ChangelogResponse> getOfferChangelog(
    String offerId, {
    int limit = 10,
    String? cursor,
    String? query,
    String? type,
    String? field,
  }) async {
    final queryParams = <String, String>{'limit': limit.toString()};
    if (cursor != null && cursor.isNotEmpty) queryParams['cursor'] = cursor;
    if (query != null && query.isNotEmpty) queryParams['query'] = query;
    if (type != null && type.isNotEmpty) queryParams['type'] = type;
    if (field != null && field.isNotEmpty) queryParams['field'] = field;

    final envelope = await _getEnvelope(
      '/offers/$offerId/changelog',
      queryParams: queryParams,
    );
    return ChangelogResponse.fromJson(envelope);
  }

  /// Fetches features for an offer (single player, controller support, etc.).
  Future<OfferFeatures> getOfferFeatures(String offerId) async {
    final data =
        await _getData('/offers/$offerId/features') as Map<String, dynamic>;
    return OfferFeatures.fromJson(data);
  }

  /// Fetches achievements for an offer.
  Future<List<AchievementSet>> getOfferAchievements(String offerId) async {
    final data = await _getData('/offers/$offerId/achievements');
    if (data is! List<dynamic>) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(AchievementSet.fromJson)
        .toList();
  }

  /// Fetches HowLongToBeat data for an offer.
  Future<OfferHltb?> getOfferHltb(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/hltb');
      if (data is! Map<String, dynamic>) return null;
      return OfferHltb.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches media (images and videos) for an offer.
  Future<OfferMedia?> getOfferMedia(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/media');
      if (data is! Map<String, dynamic>) return null;
      return OfferMedia.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches related offers (DLCs, editions, etc.).
  Future<List<Offer>> getOfferRelated(String offerId, {String? country}) async {
    final queryParams = <String, String>{
      if (country != null && country.isNotEmpty) 'country': country,
    };
    final data = await _getData(
      '/offers/$offerId/related',
      queryParams: queryParams,
    );
    if (data is! List<dynamic>) return [];
    return data.whereType<Map<String, dynamic>>().map(Offer.fromJson).toList();
  }

  /// Fetches Epic player ratings for an offer.
  Future<OfferRatings?> getOfferRatings(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/ratings');
      if (data is! Map<String, dynamic>) return null;
      return OfferRatings.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches poll data for an offer, unwrapping `data.poll`.
  Future<OfferPolls?> getOfferPolls(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/polls');
      if (data is! Map<String, dynamic>) return null;
      if (data.containsKey('poll')) {
        final poll = data['poll'];
        if (poll is! Map<String, dynamic>) return null;
        return OfferPolls.fromJson(poll);
      }
      return OfferPolls.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches top rankings for an offer.
  Future<OfferTops?> getOfferTops(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/tops');
      if (data is! Map<String, dynamic>) return null;
      return OfferTops.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches age ratings for an offer.
  Future<AgeRatings?> getOfferAgeRatings(
    String offerId, {
    String? country,
    bool single = false,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (country != null && country.isNotEmpty) {
        queryParams['country'] = country;
      }
      if (single) queryParams['single'] = 'true';

      final data = await _getData(
        '/offers/$offerId/age-rating',
        queryParams: queryParams,
      );
      if (data is! Map<String, dynamic>) return null;
      return AgeRatings.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches giveaway history for an offer, sorted most recent first.
  Future<List<Giveaway>> getOfferGiveaways(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/giveaways');
      if (data is! List<dynamic>) return [];
      final giveaways = data
          .whereType<Map<String, dynamic>>()
          .map(Giveaway.fromJson)
          .toList();
      giveaways.sort((a, b) => b.startDate.compareTo(a.startDate));
      return giveaways;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return [];
      rethrow;
    }
  }

  /// Fetches asset information (download sizes, platforms) for an offer.
  Future<List<OfferAsset>> getOfferAssets(String offerId) async {
    try {
      final data = await _getData('/offers/$offerId/assets');
      if (data is! List<dynamic>) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(OfferAsset.fromJson)
          .toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404) return [];
      rethrow;
    }
  }

  /// Fetches contents and pricing of a bundle offer.
  Future<OfferBundle?> getOfferBundle(String offerId, {String? country}) async {
    try {
      final queryParams = <String, String>{
        if (country != null && country.isNotEmpty) 'country': country,
      };
      final data = await _getData(
        '/offers/$offerId/bundle',
        queryParams: queryParams,
      );
      if (data is! Map<String, dynamic>) return null;
      return OfferBundle.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches bundle offers that include [offerId].
  Future<List<Offer>> getOfferInBundle(
    String offerId, {
    String? country,
  }) async {
    try {
      final queryParams = <String, String>{
        if (country != null && country.isNotEmpty) 'country': country,
      };
      final data = await _getData(
        '/offers/$offerId/in-bundle',
        queryParams: queryParams,
      );
      if (data is! List<dynamic>) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(Offer.fromJson)
          .toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404) return [];
      rethrow;
    }
  }

  /// Fetches the base game offer for a sandbox/namespace.
  ///
  /// Returns `null` on 404 or when the API falls back to an executable item
  /// (`meta.isItem == true` or `data.isItem == true`).
  Future<Offer?> getBaseGameBySandbox(
    String namespace, {
    String? country,
  }) async {
    try {
      final queryParams = <String, String>{
        if (country != null && country.isNotEmpty) 'country': country,
      };
      final envelope = await _getEnvelope(
        '/sandboxes/$namespace/base-game',
        queryParams: queryParams,
      );
      final meta = envelope['meta'];
      if (meta is Map<String, dynamic> && meta['isItem'] == true) {
        return null;
      }
      final data = envelope['data'];
      if (data is! Map<String, dynamic>) return null;
      if (data['isItem'] == true) {
        return null;
      }
      return Offer.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  // ============================================
  // Catalog & Item Endpoints
  // ============================================

  /// Fetches an item's details.
  Future<Item> getItem(String catalogItemId) async {
    final data =
        await _getData('/items/$catalogItemId') as Map<String, dynamic>;
    return Item.fromJson(data);
  }

  /// Fetches the offer associated with an item.
  Future<Offer?> getItemOffer(String itemId) async {
    try {
      final data = await _getData('/items/$itemId/offer');
      if (data is! Map<String, dynamic>) return null;
      return Offer.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Resolves the store offer associated with each catalog item ID.
  Future<Map<String, Offer?>> bulkGetItemOffers(
    Iterable<String> catalogItemIds, {
    int concurrency = 8,
    void Function(String itemId, Object error)? onError,
  }) async {
    final ids = catalogItemIds
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return const {};

    final result = <String, Offer?>{};
    const batchSize = 100;
    for (var start = 0; start < ids.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, ids.length);
      final batch = ids.sublist(start, end);
      if (_bulkItemOffersSupported) {
        try {
          final data = await _postData('/items/bulk/offers', {'items': batch});
          if (data is Map<String, dynamic>) {
            for (final id in batch) {
              final raw = data[id];
              result[id] = raw is Map<String, dynamic>
                  ? Offer.fromJson(raw)
                  : null;
            }
            continue;
          }
        } on ApiException catch (e) {
          if (e.statusCode == 404) {
            _bulkItemOffersSupported = false;
          } else {
            for (final id in batch) {
              if (onError != null) onError(id, e);
            }
          }
        } catch (e) {
          for (final id in batch) {
            if (onError != null) onError(id, e);
          }
        }
      }

      result.addAll(
        await _bulkGetItemOffersLegacy(
          batch,
          concurrency: concurrency,
          onError: onError,
        ),
      );
    }

    return result;
  }

  Future<Map<String, Offer?>> _bulkGetItemOffersLegacy(
    List<String> ids, {
    required int concurrency,
    void Function(String itemId, Object error)? onError,
  }) async {
    final result = <String, Offer?>{};
    final iter = ids.iterator;
    final workerCount = concurrency.clamp(1, 16);

    Future<void> worker() async {
      while (true) {
        String? id;
        if (iter.moveNext()) id = iter.current;
        if (id == null) return;
        try {
          result[id] = await getItemOffer(id);
        } catch (e) {
          result[id] = null;
          if (onError != null) onError(id, e);
        }
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    return result;
  }

  /// Fetches list of available country codes.
  Future<List<String>> getCountries() async {
    final data = await _getData('/countries');
    if (data is! List<dynamic>) return [];
    return data.whereType<String>().toList();
  }

  /// Fetches region information for a country.
  Future<Region> getRegion(String countryCode) async {
    final data =
        await _getData('/region', queryParams: {'country': countryCode})
            as Map<String, dynamic>;
    final regionData = data['region'] as Map<String, dynamic>? ?? data;
    return Region.fromJson(regionData);
  }

  /// Fetches all available tags/labels for games.
  Future<List<Map<String, dynamic>>> getTags({String? group}) async {
    final queryParams = <String, String>{
      if (group != null && group.isNotEmpty) 'group': group,
    };
    final data = await _getData('/tags', queryParams: queryParams);
    if (data is! List<dynamic>) return [];
    return data.whereType<Map<String, dynamic>>().toList();
  }

  /// Disposes the HTTP client if owned by this service.
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

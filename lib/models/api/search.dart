import 'offer.dart';

/// Offer types supported by the search API
enum SearchOfferType {
  baseGame('BASE_GAME'),
  dlc('DLC'),
  addon('ADD_ON'),
  subscription('SUBSCRIPTION'),
  bundle('BUNDLE'),
  demo('DEMO'),
  edition('Edition'),
  season('SEASON'),
  pass('PASS'),
  inGameItem('INGAMEITEM'),
  inGameCurrency('INGAME_CURRENCY'),
  lootbox('LOOTBOX'),
  subscriptionBundle('SUBSCRIPTION_BUNDLE'),
  experience('EXPERIENCE'),
  digitalExtra('DIGITAL_EXTRA'),
  consumable('CONSUMABLE'),
  unknown('UNKNOWN');

  const SearchOfferType(this.value);
  final String value;

  /// Display name for UI
  String get displayName {
    switch (this) {
      case SearchOfferType.baseGame:
        return 'Base Game';
      case SearchOfferType.dlc:
        return 'DLC';
      case SearchOfferType.addon:
        return 'Add-On';
      case SearchOfferType.subscription:
        return 'Subscription';
      case SearchOfferType.bundle:
        return 'Bundle';
      case SearchOfferType.demo:
        return 'Demo';
      case SearchOfferType.edition:
        return 'Edition';
      case SearchOfferType.season:
        return 'Season';
      case SearchOfferType.pass:
        return 'Pass';
      case SearchOfferType.inGameItem:
        return 'In-Game Item';
      case SearchOfferType.inGameCurrency:
        return 'In-Game Currency';
      case SearchOfferType.lootbox:
        return 'Lootbox';
      case SearchOfferType.subscriptionBundle:
        return 'Subscription Bundle';
      case SearchOfferType.experience:
        return 'Experience';
      case SearchOfferType.digitalExtra:
        return 'Digital Extra';
      case SearchOfferType.consumable:
        return 'Consumable';
      case SearchOfferType.unknown:
        return 'Unknown';
    }
  }
}

/// Sort options for v1 `/search` results.
enum SearchSortBy {
  releaseDate('releaseDate'),
  lastModifiedDate('lastModifiedDate'),
  effectiveDate('effectiveDate'),
  creationDate('creationDate'),
  viewableDate('viewableDate'),
  pcReleaseDate('pcReleaseDate'),
  upcoming('upcoming'),
  price('price'),
  discount('discount'),
  discountPercent('discountPercent'),
  priceUpdatedAt('priceUpdatedAt'),
  giveawayDate('giveawayDate'),
  @Deprecated('Unsupported by /v1/search; omitted from query parameters')
  title('title');

  const SearchSortBy(this.value);
  final String value;

  /// Whether this sort value is accepted by `GET /v1/search`.
  bool get isSupportedInV1 => this != SearchSortBy.title;

  /// Display name for UI
  String get displayName {
    switch (this) {
      case SearchSortBy.releaseDate:
        return 'Release Date';
      case SearchSortBy.lastModifiedDate:
        return 'Last Modified';
      case SearchSortBy.effectiveDate:
        return 'Effective Date';
      case SearchSortBy.creationDate:
        return 'Creation Date';
      case SearchSortBy.viewableDate:
        return 'Viewable Date';
      case SearchSortBy.pcReleaseDate:
        return 'PC Release Date';
      case SearchSortBy.upcoming:
        return 'Upcoming';
      case SearchSortBy.price:
        return 'Price';
      case SearchSortBy.discount:
        return 'Discount';
      case SearchSortBy.discountPercent:
        return 'Discount %';
      case SearchSortBy.priceUpdatedAt:
        return 'Price Updated';
      case SearchSortBy.giveawayDate:
        return 'Giveaway Date';
      // ignore: deprecated_member_use_from_same_package
      case SearchSortBy.title:
        return 'Title';
    }
  }
}

/// Sort direction for search results
enum SearchSortDir {
  asc('asc'),
  desc('desc');

  const SearchSortDir(this.value);
  final String value;
}

/// Price range filter for search (minor currency units, e.g. cents)
class PriceRange {
  final int? min;
  final int? max;

  const PriceRange({this.min, this.max});

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (min != null) map['min'] = min;
    if (max != null) map['max'] = max;
    return map;
  }
}

/// Request parameters for `GET /v1/search`
class SearchRequest {
  final String? title;
  final SearchOfferType? offerType;
  final List<String>? tags;
  final List<String>? customAttributes;
  final List<String>? technologies;
  final String? seller;
  final SearchSortBy? sortBy;
  final SearchSortDir? sortDir;
  final int? limit;
  final String? cursor;
  final String? refundType;
  final bool? isCodeRedemptionOnly;
  final PriceRange? price;
  final bool? onSale;
  final List<String>? categories;
  final String? developerDisplayName;
  final String? publisherDisplayName;
  final bool? excludeBlockchain;
  final bool? pastGiveaways;
  final bool? isLowestPrice;
  final bool? isLowestPriceEver;
  final String? facets;
  final String? fields;
  final String? locale;

  const SearchRequest({
    this.title,
    this.offerType,
    this.tags,
    this.customAttributes,
    this.technologies,
    this.seller,
    this.sortBy,
    this.sortDir,
    this.limit,
    this.cursor,
    this.refundType,
    this.isCodeRedemptionOnly,
    this.price,
    this.onSale,
    this.categories,
    this.developerDisplayName,
    this.publisherDisplayName,
    this.excludeBlockchain,
    this.pastGiveaways,
    this.isLowestPrice,
    this.isLowestPriceEver,
    this.facets,
    this.fields,
    this.locale,
  });

  SearchRequest copyWith({
    String? title,
    SearchOfferType? offerType,
    List<String>? tags,
    List<String>? customAttributes,
    List<String>? technologies,
    String? seller,
    SearchSortBy? sortBy,
    SearchSortDir? sortDir,
    int? limit,
    String? cursor,
    String? refundType,
    bool? isCodeRedemptionOnly,
    PriceRange? price,
    bool? onSale,
    List<String>? categories,
    String? developerDisplayName,
    String? publisherDisplayName,
    bool? excludeBlockchain,
    bool? pastGiveaways,
    bool? isLowestPrice,
    bool? isLowestPriceEver,
    String? facets,
    String? fields,
    String? locale,
  }) {
    return SearchRequest(
      title: title ?? this.title,
      offerType: offerType ?? this.offerType,
      tags: tags ?? this.tags,
      customAttributes: customAttributes ?? this.customAttributes,
      technologies: technologies ?? this.technologies,
      seller: seller ?? this.seller,
      sortBy: sortBy ?? this.sortBy,
      sortDir: sortDir ?? this.sortDir,
      limit: limit ?? this.limit,
      cursor: cursor ?? this.cursor,
      refundType: refundType ?? this.refundType,
      isCodeRedemptionOnly: isCodeRedemptionOnly ?? this.isCodeRedemptionOnly,
      price: price ?? this.price,
      onSale: onSale ?? this.onSale,
      categories: categories ?? this.categories,
      developerDisplayName: developerDisplayName ?? this.developerDisplayName,
      publisherDisplayName: publisherDisplayName ?? this.publisherDisplayName,
      excludeBlockchain: excludeBlockchain ?? this.excludeBlockchain,
      pastGiveaways: pastGiveaways ?? this.pastGiveaways,
      isLowestPrice: isLowestPrice ?? this.isLowestPrice,
      isLowestPriceEver: isLowestPriceEver ?? this.isLowestPriceEver,
      facets: facets ?? this.facets,
      fields: fields ?? this.fields,
      locale: locale ?? this.locale,
    );
  }

  /// Serializes this request into flat query parameters accepted by `GET /v1/search`.
  Map<String, String> toQueryParameters({
    String? country,
    String? fields,
    String? facets,
    String? locale,
  }) {
    final params = <String, String>{};

    void addString(String key, String? value) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        params[key] = trimmed;
      }
    }

    void addCsv(String key, List<String>? values) {
      if (values == null || values.isEmpty) return;
      final cleaned = values
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (cleaned.isNotEmpty) {
        params[key] = cleaned.join(',');
      }
    }

    addString('title', title);
    if (offerType != null) params['offerType'] = offerType!.value;
    addCsv('tags', tags);
    addCsv('categories', categories);
    addCsv('customAttributes', customAttributes);
    addCsv('technologies', technologies);
    addString('seller', seller);
    addString('developerDisplayName', developerDisplayName);
    addString('publisherDisplayName', publisherDisplayName);
    addString('refundType', refundType);
    if (isCodeRedemptionOnly != null) {
      params['isCodeRedemptionOnly'] = isCodeRedemptionOnly.toString();
    }
    if (excludeBlockchain != null) {
      params['excludeBlockchain'] = excludeBlockchain.toString();
    }
    if (onSale != null) {
      params['onSale'] = onSale.toString();
    }
    if (pastGiveaways != null) {
      params['pastGiveaways'] = pastGiveaways.toString();
    }
    if (isLowestPrice != null) {
      params['isLowestPrice'] = isLowestPrice.toString();
    }
    if (isLowestPriceEver != null) {
      params['isLowestPriceEver'] = isLowestPriceEver.toString();
    }
    if (price?.min != null) {
      params['priceMin'] = price!.min.toString();
    }
    if (price?.max != null) {
      params['priceMax'] = price!.max.toString();
    }
    if (sortBy != null && sortBy!.isSupportedInV1) {
      params['sortBy'] = sortBy!.value;
    }
    if (sortDir != null) {
      params['sortDir'] = sortDir!.value;
    }
    if (limit != null) {
      params['limit'] = limit.toString();
    }
    addString('cursor', cursor);
    addString('country', country);
    addString('fields', fields ?? this.fields);
    addString('facets', facets ?? this.facets);
    addString('locale', locale ?? this.locale);

    return params;
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};

    if (title != null) map['title'] = title;
    if (offerType != null) map['offerType'] = offerType!.value;
    if (tags != null) map['tags'] = tags;
    if (customAttributes != null) map['customAttributes'] = customAttributes;
    if (technologies != null) map['technologies'] = technologies;
    if (seller != null) map['seller'] = seller;
    if (sortBy != null && sortBy!.isSupportedInV1) {
      map['sortBy'] = sortBy!.value;
    }
    if (sortDir != null) map['sortDir'] = sortDir!.value;
    if (limit != null) map['limit'] = limit;
    if (cursor != null) map['cursor'] = cursor;
    if (refundType != null) map['refundType'] = refundType;
    if (isCodeRedemptionOnly != null) {
      map['isCodeRedemptionOnly'] = isCodeRedemptionOnly;
    }
    if (price != null) map['price'] = price!.toJson();
    if (onSale != null) map['onSale'] = onSale;
    if (categories != null) map['categories'] = categories;
    if (developerDisplayName != null) {
      map['developerDisplayName'] = developerDisplayName;
    }
    if (publisherDisplayName != null) {
      map['publisherDisplayName'] = publisherDisplayName;
    }
    if (excludeBlockchain != null) map['excludeBlockchain'] = excludeBlockchain;
    if (pastGiveaways != null) map['pastGiveaways'] = pastGiveaways;
    if (isLowestPrice != null) map['isLowestPrice'] = isLowestPrice;
    if (isLowestPriceEver != null) map['isLowestPriceEver'] = isLowestPriceEver;
    if (facets != null) map['facets'] = facets;
    if (fields != null) map['fields'] = fields;
    if (locale != null) map['locale'] = locale;

    return map;
  }
}

/// Aggregation bucket item
class AggregationBucket {
  final String key;
  final int docCount;

  AggregationBucket({required this.key, required this.docCount});

  factory AggregationBucket.fromJson(Map<String, dynamic> json) {
    return AggregationBucket(
      key: (json['key'] as String?) ?? '',
      docCount: (json['doc_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Aggregation with buckets
class Aggregation {
  final List<AggregationBucket> buckets;

  Aggregation({required this.buckets});

  factory Aggregation.fromJson(Map<String, dynamic> json) {
    return Aggregation(
      buckets:
          (json['buckets'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(AggregationBucket.fromJson)
              .toList() ??
          [],
    );
  }
}

/// Price statistics from aggregations
class PriceStats {
  final double? min;
  final double? max;
  final double? avg;
  final double? sum;
  final int? count;

  PriceStats({this.min, this.max, this.avg, this.sum, this.count});

  factory PriceStats.fromJson(Map<String, dynamic> json) {
    return PriceStats(
      min: (json['min'] as num?)?.toDouble(),
      max: (json['max'] as num?)?.toDouble(),
      avg: (json['avg'] as num?)?.toDouble(),
      sum: (json['sum'] as num?)?.toDouble(),
      count: (json['count'] as num?)?.toInt(),
    );
  }
}

/// Search aggregations / facets
class SearchAggregations {
  final Aggregation? offerType;
  final Aggregation? tags;
  final Aggregation? technologies;
  final Aggregation? developer;
  final Aggregation? publisher;
  final Aggregation? seller;
  final PriceStats? priceStats;

  SearchAggregations({
    this.offerType,
    this.tags,
    this.technologies,
    this.developer,
    this.publisher,
    this.seller,
    this.priceStats,
  });

  factory SearchAggregations.fromJson(Map<String, dynamic> json) {
    final rawPriceStats = json['priceStats'] ?? json['price_stats'];
    return SearchAggregations(
      offerType: json['offerType'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['offerType'] as Map<String, dynamic>)
          : null,
      tags: json['tags'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['tags'] as Map<String, dynamic>)
          : null,
      technologies: json['technologies'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['technologies'] as Map<String, dynamic>)
          : null,
      developer: json['developer'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['developer'] as Map<String, dynamic>)
          : null,
      publisher: json['publisher'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['publisher'] as Map<String, dynamic>)
          : null,
      seller: json['seller'] is Map<String, dynamic>
          ? Aggregation.fromJson(json['seller'] as Map<String, dynamic>)
          : null,
      priceStats: rawPriceStats is Map<String, dynamic>
          ? PriceStats.fromJson(rawPriceStats)
          : null,
    );
  }
}

/// Search response metadata
class SearchMeta {
  final int ms;
  final bool timedOut;
  final bool cached;

  SearchMeta({required this.ms, required this.timedOut, this.cached = false});

  factory SearchMeta.fromJson(Map<String, dynamic> json) {
    return SearchMeta(
      ms:
          (json['tookMs'] as num?)?.toInt() ??
          (json['ms'] as num?)?.toInt() ??
          0,
      timedOut:
          (json['timedOut'] as bool?) ?? (json['timed_out'] as bool?) ?? false,
      cached: (json['cached'] as bool?) ?? false,
    );
  }
}

/// Response from `GET /v1/search`
class SearchResponse {
  final int total;
  final List<Offer> offers;
  final String? nextCursor;
  final bool hasMore;
  final int limit;
  final SearchAggregations? aggregations;
  final SearchMeta? meta;

  SearchResponse({
    required this.total,
    required this.offers,
    this.nextCursor,
    this.hasMore = false,
    required this.limit,
    this.aggregations,
    this.meta,
  });

  /// Parses the v1 `{ data: [...], meta: { pagination, facets, result } }` envelope.
  factory SearchResponse.fromV1Json(Map<String, dynamic> json) {
    final rawOffers = json['data'] as List<dynamic>? ?? const [];
    final offers = rawOffers
        .whereType<Map<String, dynamic>>()
        .map(Offer.fromJson)
        .toList();

    final metaMap = json['meta'] as Map<String, dynamic>? ?? const {};
    final pagination =
        metaMap['pagination'] as Map<String, dynamic>? ?? const {};
    final facetsMap = metaMap['facets'] as Map<String, dynamic>?;
    final resultMap = metaMap['result'] as Map<String, dynamic>?;

    final nextCursor = pagination['nextCursor'] as String?;
    final hasMore = (pagination['hasMore'] as bool?) ?? (nextCursor != null);

    return SearchResponse(
      total: (pagination['total'] as num?)?.toInt() ?? offers.length,
      offers: offers,
      nextCursor: nextCursor,
      hasMore: hasMore,
      limit: (pagination['limit'] as num?)?.toInt() ?? offers.length,
      aggregations: facetsMap != null && facetsMap.isNotEmpty
          ? SearchAggregations.fromJson(facetsMap)
          : null,
      meta: resultMap != null ? SearchMeta.fromJson(resultMap) : null,
    );
  }

  /// Parses either a v1 envelope or a legacy search response.
  factory SearchResponse.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('data')) {
      return SearchResponse.fromV1Json(json);
    }

    final rawOffers = json['offers'] as List<dynamic>? ?? const [];
    final offers = rawOffers
        .whereType<Map<String, dynamic>>()
        .map(Offer.fromJson)
        .toList();
    final nextCursor = json['nextCursor'] as String?;

    return SearchResponse(
      total: (json['total'] as num?)?.toInt() ?? offers.length,
      offers: offers,
      nextCursor: nextCursor,
      hasMore: (json['hasMore'] as bool?) ?? (nextCursor != null),
      limit: (json['limit'] as num?)?.toInt() ?? offers.length,
      aggregations: json['aggregations'] is Map<String, dynamic>
          ? SearchAggregations.fromJson(
              json['aggregations'] as Map<String, dynamic>,
            )
          : null,
      meta: json['meta'] is Map<String, dynamic>
          ? SearchMeta.fromJson(json['meta'] as Map<String, dynamic>)
          : null,
    );
  }
}

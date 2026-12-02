import 'dart:math' as math;

import 'price_history.dart';

/// Regional price summary for a single Epic Games Store pricing region
/// returned by `GET /v1/offers/{id}/regional-price`.
class RegionalPriceEntry {
  final String region;
  final PriceHistoryEntry? currentPrice;
  final String currencyCode;
  final int precision;
  final int discountPrice;
  final int originalPrice;
  final int discount;
  final int maxPrice;
  final int minPrice;
  final int? currentPriceUsd;
  final int? currentOriginalPriceUsd;
  final int? maxPriceUsd;
  final int? minPriceUsd;
  final DateTime? updatedAt;

  const RegionalPriceEntry({
    required this.region,
    this.currentPrice,
    required this.currencyCode,
    this.precision = 2,
    required this.discountPrice,
    required this.originalPrice,
    required this.discount,
    required this.maxPrice,
    required this.minPrice,
    this.currentPriceUsd,
    this.currentOriginalPriceUsd,
    this.maxPriceUsd,
    this.minPriceUsd,
    this.updatedAt,
  });

  factory RegionalPriceEntry.fromJson(
    Map<String, dynamic> json, {
    String? regionCode,
  }) {
    final rawCurrent = json['currentPrice'] as Map<String, dynamic>?;
    final currentEntry = rawCurrent != null
        ? PriceHistoryEntry.fromJson(rawCurrent)
        : null;
    final nestedPrice = rawCurrent?['price'] as Map<String, dynamic>?;

    final resolvedRegion =
        regionCode ??
        (rawCurrent?['region'] as String?) ??
        (json['region'] as String?) ??
        '';
    final currencyCode =
        (rawCurrent?['currencyCode'] as String?) ??
        (nestedPrice?['currencyCode'] as String?) ??
        (json['currencyCode'] as String?) ??
        'USD';
    final precision =
        (rawCurrent?['precision'] as num?)?.toInt() ??
        (nestedPrice?['precision'] as num?)?.toInt() ??
        (json['precision'] as num?)?.toInt() ??
        2;
    final discountPrice =
        (nestedPrice?['discountPrice'] as num?)?.toInt() ??
        (rawCurrent?['discountPrice'] as num?)?.toInt() ??
        (json['discountPrice'] as num?)?.toInt() ??
        0;
    final originalPrice =
        (nestedPrice?['originalPrice'] as num?)?.toInt() ??
        (rawCurrent?['originalPrice'] as num?)?.toInt() ??
        (json['originalPrice'] as num?)?.toInt() ??
        0;
    final discount =
        (nestedPrice?['discount'] as num?)?.toInt() ??
        (rawCurrent?['discount'] as num?)?.toInt() ??
        (originalPrice > discountPrice ? originalPrice - discountPrice : 0);

    final rawUpdatedAt = rawCurrent?['updatedAt'] as String?;

    return RegionalPriceEntry(
      region: resolvedRegion,
      currentPrice: currentEntry,
      currencyCode: currencyCode,
      precision: precision,
      discountPrice: discountPrice,
      originalPrice: originalPrice,
      discount: discount,
      maxPrice: (json['maxPrice'] as num?)?.toInt() ?? originalPrice,
      minPrice: (json['minPrice'] as num?)?.toInt() ?? discountPrice,
      currentPriceUsd: (json['currentPriceUsd'] as num?)?.toInt(),
      currentOriginalPriceUsd: (json['currentOriginalPriceUsd'] as num?)
          ?.toInt(),
      maxPriceUsd: (json['maxPriceUsd'] as num?)?.toInt(),
      minPriceUsd: (json['minPriceUsd'] as num?)?.toInt(),
      updatedAt: rawUpdatedAt != null ? DateTime.tryParse(rawUpdatedAt) : null,
    );
  }

  RegionalPriceEntry copyWith({
    String? region,
    PriceHistoryEntry? currentPrice,
    String? currencyCode,
    int? precision,
    int? discountPrice,
    int? originalPrice,
    int? discount,
    int? maxPrice,
    int? minPrice,
    int? currentPriceUsd,
    int? currentOriginalPriceUsd,
    int? maxPriceUsd,
    int? minPriceUsd,
    DateTime? updatedAt,
  }) {
    return RegionalPriceEntry(
      region: region ?? this.region,
      currentPrice: currentPrice ?? this.currentPrice,
      currencyCode: currencyCode ?? this.currencyCode,
      precision: precision ?? this.precision,
      discountPrice: discountPrice ?? this.discountPrice,
      originalPrice: originalPrice ?? this.originalPrice,
      discount: discount ?? this.discount,
      maxPrice: maxPrice ?? this.maxPrice,
      minPrice: minPrice ?? this.minPrice,
      currentPriceUsd: currentPriceUsd ?? this.currentPriceUsd,
      currentOriginalPriceUsd:
          currentOriginalPriceUsd ?? this.currentOriginalPriceUsd,
      maxPriceUsd: maxPriceUsd ?? this.maxPriceUsd,
      minPriceUsd: minPriceUsd ?? this.minPriceUsd,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  bool get isOnSale => originalPrice > 0 && discountPrice < originalPrice;

  int get discountPercent {
    if (originalPrice <= 0 || discountPrice >= originalPrice) return 0;
    return ((1 - (discountPrice / originalPrice)) * 100).round();
  }

  double get _divisor => math.pow(10, precision).toDouble();

  double get currentPriceMajor => discountPrice / _divisor;

  double get originalPriceMajor => originalPrice / _divisor;

  double get minPriceMajor => minPrice / _divisor;

  double get maxPriceMajor => maxPrice / _divisor;

  double? get currentPriceUsdDollars =>
      currentPriceUsd != null ? currentPriceUsd! / 100.0 : null;
}

/// Collection of regional prices keyed by region code from
/// `GET /v1/offers/{id}/regional-price`.
class RegionalPrices {
  final Map<String, RegionalPriceEntry> byRegion;

  const RegionalPrices({required this.byRegion});

  factory RegionalPrices.fromJson(Map<String, dynamic> json) {
    final map = <String, RegionalPriceEntry>{};
    json.forEach((key, value) {
      if (value is Map<String, dynamic>) {
        map[key] = RegionalPriceEntry.fromJson(value, regionCode: key);
      }
    });
    return RegionalPrices(byRegion: map);
  }

  bool get isEmpty => byRegion.isEmpty;

  bool get isNotEmpty => byRegion.isNotEmpty;

  int get length => byRegion.length;

  List<RegionalPriceEntry> get entries => byRegion.values.toList();

  RegionalPriceEntry? forRegion(String regionCode) =>
      byRegion[regionCode.toUpperCase()] ?? byRegion[regionCode];

  /// Returns entries sorted ascending by USD-equivalent price, with entries
  /// missing a USD conversion placed at the end.
  List<RegionalPriceEntry> get sortedByUsdPrice {
    final list = entries;
    list.sort((a, b) {
      final aUsd = a.currentPriceUsd;
      final bUsd = b.currentPriceUsd;
      if (aUsd == null && bUsd == null) return a.region.compareTo(b.region);
      if (aUsd == null) return 1;
      if (bUsd == null) return -1;
      final cmp = aUsd.compareTo(bUsd);
      return cmp != 0 ? cmp : a.region.compareTo(b.region);
    });
    return list;
  }

  RegionalPriceEntry? get cheapest {
    final sorted = sortedByUsdPrice
        .where((e) => e.currentPriceUsd != null)
        .toList();
    return sorted.isNotEmpty ? sorted.first : null;
  }

  RegionalPriceEntry? get mostExpensive {
    final sorted = sortedByUsdPrice
        .where((e) => e.currentPriceUsd != null)
        .toList();
    return sorted.isNotEmpty ? sorted.last : null;
  }
}

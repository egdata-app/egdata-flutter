import 'offer.dart';

/// Represents a free game offer from the egdata.app API
class FreeGame {
  final String id;
  final String namespace;
  final String title;
  final String description;
  final String offerType;
  final DateTime effectiveDate;
  final DateTime creationDate;
  final DateTime lastModifiedDate;
  final bool isCodeRedemptionOnly;
  final List<KeyImage> keyImages;
  final Seller seller;
  final String? productSlug;
  final String urlSlug;
  final String? url;
  final List<Tag> tags;
  final List<OfferItem> items;
  final List<String> categories;
  final String developerDisplayName;
  final String publisherDisplayName;
  final DateTime? releaseDate;
  final DateTime? pcReleaseDate;
  final DateTime viewableDate;
  final List<String>? countriesBlacklist;
  final String refundType;
  final Giveaway? giveaway;
  final FreeGamePrice? price;

  FreeGame({
    required this.id,
    required this.namespace,
    required this.title,
    required this.description,
    required this.offerType,
    required this.effectiveDate,
    required this.creationDate,
    required this.lastModifiedDate,
    required this.isCodeRedemptionOnly,
    required this.keyImages,
    required this.seller,
    this.productSlug,
    required this.urlSlug,
    this.url,
    required this.tags,
    required this.items,
    required this.categories,
    required this.developerDisplayName,
    required this.publisherDisplayName,
    this.releaseDate,
    this.pcReleaseDate,
    required this.viewableDate,
    this.countriesBlacklist,
    required this.refundType,
    this.giveaway,
    this.price,
  });

  factory FreeGame.fromJson(Map<String, dynamic> json) {
    final giveawayMap = json['giveaway'] as Map<String, dynamic>?;
    final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return FreeGame(
      id:
          (json['id'] as String?) ??
          (giveawayMap?['offerId'] as String?) ??
          (giveawayMap?['id'] as String?) ??
          '',
      namespace:
          (json['namespace'] as String?) ??
          (giveawayMap?['namespace'] as String?) ??
          '',
      title:
          (json['title'] as String?) ??
          (giveawayMap?['title'] as String?) ??
          '',
      description: (json['description'] as String?) ?? '',
      offerType: (json['offerType'] as String?) ?? 'UNKNOWN',
      effectiveDate: _parseDateOr(json['effectiveDate'], fallbackEpoch),
      creationDate: _parseDateOr(json['creationDate'], fallbackEpoch),
      lastModifiedDate: _parseDateOr(json['lastModifiedDate'], fallbackEpoch),
      isCodeRedemptionOnly: (json['isCodeRedemptionOnly'] as bool?) ?? false,
      keyImages:
          (json['keyImages'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(KeyImage.fromJson)
              .toList() ??
          [],
      seller: json['seller'] is Map<String, dynamic>
          ? Seller.fromJson(json['seller'] as Map<String, dynamic>)
          : Seller(id: '', name: ''),
      productSlug: json['productSlug'] as String?,
      urlSlug: (json['urlSlug'] as String?) ?? '',
      url: json['url'] as String?,
      tags:
          (json['tags'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(Tag.fromJson)
              .toList() ??
          [],
      items:
          (json['items'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(OfferItem.fromJson)
              .toList() ??
          [],
      categories:
          (json['categories'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          [],
      developerDisplayName: (json['developerDisplayName'] as String?) ?? '',
      publisherDisplayName: (json['publisherDisplayName'] as String?) ?? '',
      releaseDate: _tryParseDate(json['releaseDate']),
      pcReleaseDate: _tryParseDate(json['pcReleaseDate']),
      viewableDate: _parseDateOr(json['viewableDate'], fallbackEpoch),
      countriesBlacklist: (json['countriesBlacklist'] as List<dynamic>?)
          ?.whereType<String>()
          .toList(),
      refundType: (json['refundType'] as String?) ?? 'NON_REFUNDABLE',
      giveaway: giveawayMap != null ? Giveaway.fromJson(giveawayMap) : null,
      price: json['price'] is Map<String, dynamic>
          ? FreeGamePrice.fromJson(json['price'] as Map<String, dynamic>)
          : null,
    );
  }

  static DateTime? _tryParseDate(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static DateTime _parseDateOr(dynamic value, DateTime fallback) {
    return _tryParseDate(value) ?? fallback;
  }
}

class Giveaway {
  final String? id;
  final String? offerId;
  final String? namespace;
  final String? platform;
  final DateTime startDate;
  final DateTime endDate;
  final String? title;

  Giveaway({
    this.id,
    this.offerId,
    this.namespace,
    this.platform,
    required this.startDate,
    required this.endDate,
    this.title,
  });

  factory Giveaway.fromJson(Map<String, dynamic> json) {
    final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return Giveaway(
      id: (json['id'] as String?) ?? (json['_id'] as String?),
      offerId: json['offerId'] as String?,
      namespace: json['namespace'] as String?,
      platform: json['platform'] as String?,
      startDate: json['startDate'] is String
          ? (DateTime.tryParse(json['startDate'] as String) ?? fallbackEpoch)
          : fallbackEpoch,
      endDate: json['endDate'] is String
          ? (DateTime.tryParse(json['endDate'] as String) ?? fallbackEpoch)
          : fallbackEpoch,
      title: json['title'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'offerId': offerId,
      'namespace': namespace,
      'platform': platform,
      'startDate': startDate.toIso8601String(),
      'endDate': endDate.toIso8601String(),
      'title': title,
    };
  }

  /// Get formatted date range (e.g., "Dec 31, 2024 - Jan 1, 2025")
  String get dateRange {
    final start = _formatDate(startDate);
    final end = _formatDate(endDate);
    return '$start - $end';
  }

  /// Get compact date (just the start date)
  String get compactDate {
    return _formatDate(startDate);
  }

  /// Check if giveaway is currently active
  bool get isActive {
    final now = DateTime.now();
    return now.isAfter(startDate) && now.isBefore(endDate);
  }

  /// Check if giveaway is in the past
  bool get isPast {
    return DateTime.now().isAfter(endDate);
  }

  /// Check if giveaway is in the future
  bool get isFuture {
    return DateTime.now().isBefore(startDate);
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}

class FreeGamePrice {
  final String currencyCode;
  final int originalPrice;
  final int discountPrice;

  FreeGamePrice({
    required this.currencyCode,
    required this.originalPrice,
    required this.discountPrice,
  });

  factory FreeGamePrice.fromJson(Map<String, dynamic> json) {
    final inner =
        (json['totalPrice'] as Map<String, dynamic>?) ??
        (json['price'] as Map<String, dynamic>?) ??
        json;
    return FreeGamePrice(
      currencyCode:
          (inner['currencyCode'] as String?) ??
          (json['currencyCode'] as String?) ??
          'USD',
      originalPrice:
          (inner['originalPrice'] as num?)?.toInt() ??
          (json['originalPrice'] as num?)?.toInt() ??
          0,
      discountPrice:
          (inner['discountPrice'] as num?)?.toInt() ??
          (json['discountPrice'] as num?)?.toInt() ??
          0,
    );
  }
}

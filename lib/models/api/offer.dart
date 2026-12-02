/// Represents an offer from the egdata.app API
class Offer {
  final String id;
  final String namespace;
  final String title;
  final String description;
  final String? longDescription;
  final String offerType;
  final DateTime? effectiveDate;
  final DateTime? creationDate;
  final DateTime? lastModifiedDate;
  final bool isCodeRedemptionOnly;
  final bool prePurchase;
  final bool isItem;
  final int? position;
  final List<KeyImage> keyImages;
  final Seller? seller;
  final String? productSlug;
  final String? urlSlug;
  final String? url;
  final List<Tag> tags;
  final List<OfferItem> items;
  final Map<String, CustomAttribute> customAttributes;
  final List<String> categories;
  final String? developerDisplayName;
  final String? publisherDisplayName;
  final DateTime? releaseDate;
  final DateTime? pcReleaseDate;
  final DateTime? viewableDate;
  final List<String>? countriesBlacklist;
  final List<String>? countriesWhitelist;
  final String? refundType;
  final OfferPrice? price;

  Offer({
    required this.id,
    required this.namespace,
    required this.title,
    required this.description,
    this.longDescription,
    required this.offerType,
    this.effectiveDate,
    this.creationDate,
    this.lastModifiedDate,
    required this.isCodeRedemptionOnly,
    this.prePurchase = false,
    this.isItem = false,
    this.position,
    required this.keyImages,
    this.seller,
    this.productSlug,
    this.urlSlug,
    this.url,
    required this.tags,
    required this.items,
    required this.customAttributes,
    required this.categories,
    this.developerDisplayName,
    this.publisherDisplayName,
    this.releaseDate,
    this.pcReleaseDate,
    this.viewableDate,
    this.countriesBlacklist,
    this.countriesWhitelist,
    this.refundType,
    this.price,
  });

  factory Offer.fromJson(Map<String, dynamic> json) {
    return Offer(
      id: (json['id'] as String?) ?? '',
      namespace: (json['namespace'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      longDescription: json['longDescription'] as String?,
      offerType: (json['offerType'] as String?) ?? 'UNKNOWN',
      effectiveDate: _tryParseDate(json['effectiveDate']),
      creationDate: _tryParseDate(json['creationDate']),
      lastModifiedDate: _tryParseDate(json['lastModifiedDate']),
      isCodeRedemptionOnly: (json['isCodeRedemptionOnly'] as bool?) ?? false,
      prePurchase: (json['prePurchase'] as bool?) ?? false,
      isItem: (json['isItem'] as bool?) ?? false,
      position: (json['position'] as num?)?.toInt(),
      keyImages:
          (json['keyImages'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(KeyImage.fromJson)
              .toList() ??
          [],
      seller: json['seller'] is Map<String, dynamic>
          ? Seller.fromJson(json['seller'] as Map<String, dynamic>)
          : null,
      productSlug: json['productSlug'] as String?,
      urlSlug: json['urlSlug'] as String?,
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
      customAttributes: _parseCustomAttributes(json['customAttributes']),
      categories:
          (json['categories'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          [],
      developerDisplayName: json['developerDisplayName'] as String?,
      publisherDisplayName: json['publisherDisplayName'] as String?,
      releaseDate: _tryParseDate(json['releaseDate']),
      pcReleaseDate: _tryParseDate(json['pcReleaseDate']),
      viewableDate: _tryParseDate(json['viewableDate']),
      countriesBlacklist: (json['countriesBlacklist'] as List<dynamic>?)
          ?.whereType<String>()
          .toList(),
      countriesWhitelist: (json['countriesWhitelist'] as List<dynamic>?)
          ?.whereType<String>()
          .toList(),
      refundType: json['refundType'] as String?,
      price: json['price'] is Map<String, dynamic>
          ? OfferPrice.fromJson(json['price'] as Map<String, dynamic>)
          : null,
    );
  }

  static DateTime? _tryParseDate(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static Map<String, CustomAttribute> _parseCustomAttributes(dynamic attrs) {
    if (attrs == null) return {};

    if (attrs is Map<String, dynamic>) {
      final result = <String, CustomAttribute>{};
      attrs.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          result[key] = CustomAttribute.fromJson(value);
        } else if (value != null) {
          result[key] = CustomAttribute(
            type: value is bool ? 'BOOLEAN' : 'STRING',
            value: value.toString(),
          );
        }
      });
      return result;
    }

    if (attrs is List<dynamic>) {
      final result = <String, CustomAttribute>{};
      for (final entry in attrs) {
        if (entry is Map<String, dynamic>) {
          final key = entry['key'] as String?;
          if (key != null && key.isNotEmpty) {
            result[key] = CustomAttribute.fromJson(entry);
          }
        }
      }
      return result;
    }

    return {};
  }
}

class KeyImage {
  final String type;
  final String url;
  final String? md5;

  KeyImage({required this.type, required this.url, this.md5});

  factory KeyImage.fromJson(Map<String, dynamic> json) {
    return KeyImage(
      type: (json['type'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      md5: json['md5'] as String?,
    );
  }
}

class Seller {
  final String id;
  final String name;

  Seller({required this.id, required this.name});

  factory Seller.fromJson(Map<String, dynamic> json) {
    return Seller(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
    );
  }
}

class Tag {
  final String id;
  final String name;

  Tag({required this.id, required this.name});

  factory Tag.fromJson(Map<String, dynamic> json) {
    return Tag(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
    );
  }
}

class OfferItem {
  final String id;
  final String namespace;

  OfferItem({required this.id, required this.namespace});

  factory OfferItem.fromJson(Map<String, dynamic> json) {
    return OfferItem(
      id: (json['id'] as String?) ?? '',
      namespace: (json['namespace'] as String?) ?? '',
    );
  }
}

class CustomAttribute {
  final String type;
  final String value;

  CustomAttribute({required this.type, required this.value});

  factory CustomAttribute.fromJson(Map<String, dynamic> json) {
    return CustomAttribute(
      type: (json['type'] as String?) ?? '',
      value: json['value']?.toString() ?? '',
    );
  }
}

class OfferPrice {
  final TotalPrice? totalPrice;

  OfferPrice({this.totalPrice});

  factory OfferPrice.fromJson(Map<String, dynamic> json) {
    // v1 serialized prices provide both top-level minor units and nested `price`;
    // legacy payloads may use `totalPrice`.
    final nested = json['totalPrice'] ?? json['price'];
    if (nested is Map<String, dynamic>) {
      return OfferPrice(totalPrice: TotalPrice.fromJson(nested));
    }
    if (json.containsKey('originalPrice') ||
        json.containsKey('discountPrice')) {
      return OfferPrice(totalPrice: TotalPrice.fromJson(json));
    }
    return OfferPrice();
  }
}

class TotalPrice {
  final int originalPrice;
  final int discountPrice;
  final String currencyCode;
  final int precision;

  TotalPrice({
    required this.originalPrice,
    required this.discountPrice,
    required this.currencyCode,
    this.precision = 2,
  });

  factory TotalPrice.fromJson(Map<String, dynamic> json) {
    return TotalPrice(
      originalPrice: (json['originalPrice'] as num?)?.toInt() ?? 0,
      discountPrice: (json['discountPrice'] as num?)?.toInt() ?? 0,
      currencyCode: (json['currencyCode'] as String?) ?? 'USD',
      precision: (json['precision'] as num?)?.toInt() ?? 2,
    );
  }

  int? get discountPercent {
    if (originalPrice <= 0) return null;
    return ((1 - (discountPrice / originalPrice)) * 100).round();
  }

  bool get isOnSale => discountPrice < originalPrice;
}

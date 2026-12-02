import 'package:isar_community/isar.dart';

import '../../utils/currency_utils.dart';

part 'followed_game_entry.g.dart';

@Collection()
class FollowedGameEntry {
  Id id = Isar.autoIncrement;

  @Index(unique: true)
  late String offerId;

  late String title;
  String? namespace;
  String? thumbnailUrl;
  late DateTime followedAt;

  // Cached sale info from last sync
  double? currentPrice;
  double? originalPrice;
  int? discountPercent;
  String? priceCurrency;
  bool notifiedSale = false;

  // Last known changelog tracking
  DateTime? lastChangelogCheck;
  String? lastChangelogId;

  // Push notification topics for this offer
  // Empty list means no topics subscribed (won't receive any notifications)
  // Default: ['offers-<id>-all'] when following
  List<String> notificationTopics = [];

  FollowedGameEntry();

  bool get isOnSale => discountPercent != null && discountPercent! > 0;

  String get formattedDiscount => isOnSale ? '-$discountPercent%' : '';

  String get formattedCurrentPrice {
    if (currentPrice == null) return '';
    final currency = (priceCurrency != null && priceCurrency!.isNotEmpty)
        ? priceCurrency!
        : 'USD';
    return CurrencyUtils.formatPrice(currentPrice!.round(), currency);
  }

  String get formattedOriginalPrice {
    if (originalPrice == null) return '';
    final currency = (priceCurrency != null && priceCurrency!.isNotEmpty)
        ? priceCurrency!
        : 'USD';
    return CurrencyUtils.formatPrice(originalPrice!.round(), currency);
  }
}

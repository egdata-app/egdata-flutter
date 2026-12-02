import 'package:flutter/material.dart';

import 'offer_list_tile.dart';
import 'offer_poster_card.dart';

/// Backwards-compatible offer card widget aligned with the egdata.app design
/// system.
///
/// Renders [OfferPosterCard] when [posterMode] is `true`, or [OfferListTile]
/// for compact horizontal lists (default). Uses case-insensitive offer type
/// formatting so `'EDITION'` displays cleanly as `'Edition'`.
class GameCard extends StatelessWidget {
  final String offerId;
  final String title;
  final String? namespace;
  final String? thumbnailUrl;
  final int? originalPrice;
  final int? discountPrice;
  final String? offerType;
  final String? seller;
  final String currencyCode;
  final bool isFollowed;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onTap;
  final bool posterMode;

  const GameCard({
    super.key,
    required this.offerId,
    required this.title,
    this.namespace,
    this.thumbnailUrl,
    this.originalPrice,
    this.discountPrice,
    this.offerType,
    this.seller,
    this.currencyCode = 'USD',
    this.isFollowed = false,
    this.onToggleFollow,
    this.onTap,
    this.posterMode = false,
  });

  @override
  Widget build(BuildContext context) {
    if (posterMode) {
      return OfferPosterCard(
        offerId: offerId,
        title: title,
        thumbnailUrl: thumbnailUrl,
        offerType: offerType,
        seller: seller,
        originalPrice: originalPrice,
        discountPrice: discountPrice,
        currencyCode: currencyCode,
        isFollowed: isFollowed,
        onToggleFollow: onToggleFollow,
        onTap: onTap,
      );
    }

    return OfferListTile(
      offerId: offerId,
      title: title,
      thumbnailUrl: thumbnailUrl,
      offerType: offerType,
      seller: seller,
      originalPrice: originalPrice,
      discountPrice: discountPrice,
      currencyCode: currencyCode,
      isFollowed: isFollowed,
      onToggleFollow: onToggleFollow,
      onTap: onTap,
    );
  }
}

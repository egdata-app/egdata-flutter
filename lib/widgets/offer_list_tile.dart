import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/api/offer.dart';
import '../theme/app_theme.dart';
import 'price_badge.dart';
import 'progressive_image.dart';

/// Horizontal offer list item mirroring `../egdata`'s `OfferListItem`.
///
/// Displays a `16:9` thumbnail on the left, `Sora` title + offer type & seller
/// metadata in the center, and tabular price/discount + optional follow button
/// or trailing widget on the right.
class OfferListTile extends StatelessWidget {
  final String offerId;
  final String title;
  final String? thumbnailUrl;
  final String? offerType;
  final String? seller;
  final int? originalPrice;
  final int? discountPrice;
  final String currencyCode;
  final bool isFollowed;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? subtitleOverride;

  const OfferListTile({
    super.key,
    required this.offerId,
    required this.title,
    this.thumbnailUrl,
    this.offerType,
    this.seller,
    this.originalPrice,
    this.discountPrice,
    this.currencyCode = 'USD',
    this.isFollowed = false,
    this.onToggleFollow,
    this.onTap,
    this.trailing,
    this.subtitleOverride,
  });

  /// Convenience constructor from an [Offer] model.
  factory OfferListTile.fromOffer(
    Offer offer, {
    Key? key,
    bool isFollowed = false,
    VoidCallback? onToggleFollow,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    final totalPrice = offer.price?.totalPrice;
    return OfferListTile(
      key: key,
      offerId: offer.id,
      title: offer.title,
      thumbnailUrl: selectWideImage(offer.keyImages),
      offerType: offer.offerType,
      seller: offer.seller?.name,
      originalPrice: totalPrice?.originalPrice,
      discountPrice: totalPrice?.discountPrice,
      currencyCode: totalPrice?.currencyCode ?? 'USD',
      isFollowed: isFollowed,
      onToggleFollow: onToggleFollow,
      onTap: onTap,
      trailing: trailing,
    );
  }

  /// Selects the best 16:9 wide key image URL for a list item thumbnail.
  static String? selectWideImage(List<KeyImage> keyImages) {
    if (keyImages.isEmpty) return null;
    const preferredTypes = [
      'OfferImageWide',
      'DieselGameBoxWide',
      'DieselStoreFrontWide',
      'Featured',
      'Thumbnail',
      'OfferImageTall',
      'DieselGameBoxTall',
    ];
    for (final type in preferredTypes) {
      for (final img in keyImages) {
        if (img.type == type && img.url.isNotEmpty) return img.url;
      }
    }
    return keyImages.first.url.isNotEmpty ? keyImages.first.url : null;
  }

  Future<void> _openInBrowser() async {
    final url = Uri.parse('https://egdata.app/offers/$offerId');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedType = formatOfferType(offerType);
    final hasPrice = originalPrice != null || discountPrice != null;
    final metaParts = <String>[
      if (formattedType.isNotEmpty) formattedType,
      if (seller != null && seller!.isNotEmpty) seller!,
    ];
    final subtitleText = subtitleOverride ?? metaParts.join(' · ');

    return Semantics(
      button: true,
      label: title,
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap ?? _openInBrowser,
          splashColor: AppColors.primary.withValues(alpha: 0.12),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
              border: Border.all(color: AppColors.borderHairline, width: 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 16:9 Thumbnail
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                  child: SizedBox(
                    width: 112,
                    height: 63,
                    child: thumbnailUrl != null && thumbnailUrl!.isNotEmpty
                        ? ProgressiveImage(
                            imageUrl: thumbnailUrl!,
                            fit: BoxFit.cover,
                            placeholderWidth: 20,
                            finalWidth: 260,
                          )
                        : Container(
                            color: AppColors.muted,
                            child: const Center(
                              child: Icon(
                                Icons.videogame_asset_rounded,
                                color: AppColors.mutedForeground,
                                size: 24,
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),

                // Title, offer type + seller, and price
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display(
                          14,
                          weight: FontWeight.w600,
                          color: AppColors.foreground,
                          height: 1.25,
                        ),
                      ),
                      if (subtitleText.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body(
                            11.5,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ],
                      if (hasPrice) ...[
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: PriceDisplay(
                            currentPrice: discountPrice,
                            originalPrice: originalPrice,
                            currencyCode: currencyCode,
                            compact: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Optional follow/bookmark button or custom trailing widget
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ] else if (onToggleFollow != null) ...[
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: isFollowed ? 'Unfollow $title' : 'Follow $title',
                    child: Tooltip(
                      message: isFollowed ? 'Following' : 'Follow',
                      child: InkWell(
                        onTap: onToggleFollow,
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusSmall,
                        ),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isFollowed
                                ? AppColors.primary.withValues(alpha: 0.14)
                                : AppColors.muted.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSmall,
                            ),
                            border: Border.all(
                              color: isFollowed
                                  ? AppColors.primary.withValues(alpha: 0.45)
                                  : AppColors.borderHairline,
                            ),
                          ),
                          child: Icon(
                            isFollowed
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 18,
                            color: isFollowed
                                ? AppColors.primary
                                : AppColors.mutedForeground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/api/offer.dart';
import '../theme/app_theme.dart';
import 'price_badge.dart';
import 'progressive_image.dart';

/// 3:4 portrait offer poster card mirroring `../egdata`'s `OfferCard`.
///
/// Features full-bleed portrait artwork with a smooth dark bottom scrim,
/// top-left offer-type pill, optional top-right follow/bookmark button,
/// and a bottom overlay with `Sora` title, seller, and tabular price/discount.
class OfferPosterCard extends StatelessWidget {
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
  final double? width;

  const OfferPosterCard({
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
    this.width,
  });

  /// Convenience constructor from an [Offer] model.
  factory OfferPosterCard.fromOffer(
    Offer offer, {
    Key? key,
    bool isFollowed = false,
    VoidCallback? onToggleFollow,
    VoidCallback? onTap,
    double? width,
  }) {
    final totalPrice = offer.price?.totalPrice;
    return OfferPosterCard(
      key: key,
      offerId: offer.id,
      title: offer.title,
      thumbnailUrl: selectPortraitImage(offer.keyImages),
      offerType: offer.offerType,
      seller: offer.seller?.name,
      originalPrice: totalPrice?.originalPrice,
      discountPrice: totalPrice?.discountPrice,
      currencyCode: totalPrice?.currencyCode ?? 'USD',
      isFollowed: isFollowed,
      onToggleFollow: onToggleFollow,
      onTap: onTap,
      width: width,
    );
  }

  /// Selects the best portrait key image URL for a 3:4 poster card.
  static String? selectPortraitImage(List<KeyImage> keyImages) {
    if (keyImages.isEmpty) return null;
    const preferredTypes = [
      'OfferImageTall',
      'DieselGameBoxTall',
      'DieselStoreFrontTall',
      'Thumbnail',
      'OfferImageWide',
      'DieselGameBoxWide',
    ];
    for (final type in preferredTypes) {
      for (final img in keyImages) {
        if (img.type == type && img.url.isNotEmpty) return img.url;
      }
    }
    return keyImages.first.url.isNotEmpty ? keyImages.first.url : null;
  }

  bool get _isOnSale =>
      originalPrice != null &&
      discountPrice != null &&
      originalPrice! > 0 &&
      discountPrice! < originalPrice!;

  int get _discountPercent {
    if (!_isOnSale) return 0;
    return ((1 - (discountPrice! / originalPrice!)) * 100).round();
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

    Widget card = AspectRatio(
      aspectRatio: 3 / 4,
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap ?? _openInBrowser,
          splashColor: AppColors.primary.withValues(alpha: 0.14),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderHairline, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Portrait artwork
                  if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty)
                    ProgressiveImage(
                      imageUrl: thumbnailUrl!,
                      fit: BoxFit.cover,
                      placeholderWidth: 24,
                      finalWidth: 420,
                    )
                  else
                    _buildPlaceholder(),

                  // Bottom gradient scrim
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.42, 0.72, 1.0],
                        colors: [
                          Color(0x3313151B),
                          Colors.transparent,
                          Color(0xB813151B),
                          AppColors.background,
                        ],
                      ),
                    ),
                  ),

                  // Top-left offer type badge
                  if (formattedType.isNotEmpty)
                    Positioned(
                      top: 8,
                      left: 8,
                      right: onToggleFollow != null ? 46 : 8,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.background.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSm,
                            ),
                            border: Border.all(color: AppColors.borderHairline),
                          ),
                          child: Text(
                            formattedType,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(
                              10,
                              weight: FontWeight.w600,
                              color: AppColors.foreground.withValues(
                                alpha: 0.92,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Top-right visible Follow / Bookmark button
                  if (onToggleFollow != null)
                    Positioned(
                      top: 7,
                      right: 7,
                      child: Semantics(
                        button: true,
                        label: isFollowed ? 'Unfollow $title' : 'Follow $title',
                        child: Tooltip(
                          message: isFollowed ? 'Following' : 'Follow',
                          child: GestureDetector(
                            onTap: onToggleFollow,
                            behavior: HitTestBehavior.opaque,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: isFollowed
                                    ? AppColors.primary.withValues(alpha: 0.92)
                                    : AppColors.background.withValues(
                                        alpha: 0.76,
                                      ),
                                borderRadius: BorderRadius.circular(
                                  AppColors.radiusSmall,
                                ),
                                border: Border.all(
                                  color: isFollowed
                                      ? AppColors.primary
                                      : AppColors.borderHairline,
                                ),
                              ),
                              child: Icon(
                                isFollowed
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                size: 17,
                                color: isFollowed
                                    ? AppColors.primaryForeground
                                    : AppColors.foreground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Bottom overlay: title, seller, price + discount pill
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.display(
                            13.5,
                            weight: FontWeight.w600,
                            color: AppColors.foreground,
                            height: 1.22,
                          ),
                        ),
                        if (seller != null && seller!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            seller!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(
                              11,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        ],
                        if (hasPrice) ...[
                          const SizedBox(height: 7),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: PriceDisplay(
                                    currentPrice: discountPrice,
                                    originalPrice: originalPrice,
                                    currencyCode: currencyCode,
                                    compact: true,
                                    showDiscountPill: false,
                                  ),
                                ),
                              ),
                              if (_discountPercent > 0 &&
                                  discountPrice != 0) ...[
                                const SizedBox(width: 6),
                                DiscountPill(_discountPercent, compact: true),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (width != null) {
      card = SizedBox(width: width, child: card);
    }

    return Semantics(button: true, label: title, child: card);
  }

  Widget _buildPlaceholder() {
    return Container(
      color: AppColors.muted,
      child: const Center(
        child: Icon(
          Icons.videogame_asset_rounded,
          color: AppColors.mutedForeground,
          size: 36,
        ),
      ),
    );
  }
}

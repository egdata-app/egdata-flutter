import 'package:flutter/material.dart';

import '../models/api/offer.dart';
import '../theme/app_theme.dart';
import 'progressive_image.dart';

/// Banner displayed on DLC / add-on offer pages linking back to the base game.
class BaseGameBanner extends StatelessWidget {
  final Offer baseGame;
  final VoidCallback onTap;

  const BaseGameBanner({
    super.key,
    required this.baseGame,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final thumbnailUrl = _getThumbnailUrl();

    return Semantics(
      button: true,
      label: 'Check base game ${baseGame.title}',
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.primary.withValues(alpha: 0.14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                // Base game thumbnail
                Container(
                  width: 56,
                  height: 74,
                  decoration: BoxDecoration(
                    color: AppColors.muted,
                    borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                    border: Border.all(color: AppColors.borderHairline),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: thumbnailUrl != null
                        ? ProgressiveImage(
                            imageUrl: thumbnailUrl,
                            fit: BoxFit.cover,
                            placeholderWidth: 20,
                            finalWidth: 140,
                          )
                        : const Icon(
                            Icons.videogame_asset_rounded,
                            color: AppColors.mutedForeground,
                            size: 28,
                          ),
                  ),
                ),
                const SizedBox(width: 12),

                // Text content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.extension_rounded,
                            size: 13.5,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'BASE GAME REQUIRED',
                            style: AppTypography.body(
                              10.5,
                              weight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        baseGame.title,
                        style: AppTypography.display(
                          15,
                          weight: FontWeight.w700,
                          color: AppColors.foreground,
                          height: 1.2,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (baseGame.seller?.name != null &&
                          baseGame.seller!.name.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          baseGame.seller!.name,
                          style: AppTypography.body(
                            12,
                            color: AppColors.mutedForeground,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? _getThumbnailUrl() {
    if (baseGame.keyImages.isEmpty) return null;
    const preferredTypes = ['DieselGameBoxTall', 'OfferImageTall', 'Thumbnail'];
    for (final type in preferredTypes) {
      final img = baseGame.keyImages.where((i) => i.type == type).firstOrNull;
      if (img != null && img.url.isNotEmpty) return img.url;
    }
    return baseGame.keyImages.first.url;
  }
}

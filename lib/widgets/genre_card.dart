import 'package:flutter/material.dart';

import '../models/api/genre.dart';
import '../theme/app_theme.dart';
import 'progressive_image.dart';

/// A card widget that displays a genre with stacked game cover images.
class GenreCard extends StatelessWidget {
  final GenreWithOffers genreWithOffers;
  final VoidCallback? onTap;

  const GenreCard({super.key, required this.genreWithOffers, this.onTap});

  @override
  Widget build(BuildContext context) {
    final offers = genreWithOffers.offers;

    return Semantics(
      button: true,
      label: '${genreWithOffers.genre.name} genre',
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.primary.withValues(alpha: 0.14),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
              border: Border.all(color: AppColors.borderHairline, width: 1),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(child: _buildStackedImages(offers)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  child: Text(
                    genreWithOffers.genre.name,
                    style: AppTypography.display(
                      13.5,
                      weight: FontWeight.w600,
                      color: AppColors.foreground,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStackedImages(List<GenreOffer> offers) {
    if (offers.isEmpty) {
      return _buildPlaceholder();
    }

    final imagesToShow = offers.take(2).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final availableWidth = constraints.maxWidth;

        final frontHeight = availableHeight * 0.94;
        final frontWidth = frontHeight * 0.72;
        final backHeight = availableHeight * 0.84;
        final backWidth = backHeight * 0.72;

        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (imagesToShow.length > 1)
              Positioned(
                left: (availableWidth - frontWidth) / 2 - backWidth * 0.35,
                child: Transform.rotate(
                  angle: -0.16,
                  child: _buildImageCard(
                    imagesToShow[1],
                    width: backWidth,
                    height: backHeight,
                  ),
                ),
              ),
            Positioned(
              right: (availableWidth - frontWidth) / 2 - frontWidth * 0.24,
              child: Transform.rotate(
                angle: 0.11,
                child: _buildImageCard(
                  imagesToShow[0],
                  width: frontWidth,
                  height: frontHeight,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildImageCard(
    GenreOffer offer, {
    required double width,
    required double height,
  }) {
    final imageUrl = offer.image?.url;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderHairline, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 8,
            offset: const Offset(2, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: imageUrl != null && imageUrl.isNotEmpty
            ? ProgressiveImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                placeholderWidth: 12,
                finalWidth: 220,
              )
            : _buildPlaceholder(),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.muted,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
      ),
      child: const Center(
        child: Icon(
          Icons.videogame_asset_rounded,
          color: AppColors.mutedForeground,
          size: 30,
        ),
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/api/age_rating.dart';
import '../theme/app_theme.dart';
import '../utils/image_utils.dart';

/// Compact age rating badge that opens an `AppColors.popover` sheet with all
/// available regional rating boards.
class AgeRatingBadge extends StatelessWidget {
  final AgeRatings ageRatings;
  final String? userCountry;

  const AgeRatingBadge({super.key, required this.ageRatings, this.userCountry});

  AgeRating? get primaryRating {
    if (userCountry != null) {
      final countryRating = _getRatingForCountry(userCountry!);
      if (countryRating != null) return countryRating;
    }
    if (ageRatings.hasRatings) {
      return ageRatings.ratings.values.first;
    }
    return null;
  }

  AgeRating? _getRatingForCountry(String country) {
    switch (country.toUpperCase()) {
      case 'US':
      case 'CA':
      case 'MX':
        return ageRatings.getRating('ESRB');
      case 'DE':
        return ageRatings.getRating('USK');
      case 'JP':
        return ageRatings.getRating('CERO');
      case 'KR':
        return ageRatings.getRating('GRAC');
      case 'AU':
      case 'NZ':
        return ageRatings.getRating('ACB');
      case 'BR':
        return ageRatings.getRating('CLASSIND');
      default:
        return ageRatings.getRating('PEGI');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rating = primaryRating;
    if (rating == null) return const SizedBox.shrink();

    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusSmall),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showAllRatings(context),
        splashColor: AppColors.primary.withValues(alpha: 0.14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusSmall),
            border: Border.all(color: AppColors.borderHairline, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (rating.ratingImage != null)
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppColors.radiusXs),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppColors.radiusXs),
                    child: CachedNetworkImage(
                      imageUrl: ImageUtils.getOptimizedUrl(
                        rating.ratingImage!,
                        width: 64,
                        height: 64,
                        fit: 'contain',
                      ),
                      fit: BoxFit.contain,
                      placeholder: (context, url) => const SizedBox.shrink(),
                      errorWidget: (context, url, error) =>
                          const SizedBox.shrink(),
                    ),
                  ),
                )
              else
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.muted,
                    borderRadius: BorderRadius.circular(AppColors.radiusXs),
                  ),
                  child: Center(
                    child: Text(
                      rating.ageControl?.toString() ?? '?',
                      style: AppTypography.price(
                        13,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    rating.compactDisplay,
                    style: AppTypography.body(
                      12.5,
                      weight: FontWeight.w700,
                      color: AppColors.foreground,
                    ),
                  ),
                  if (rating.ageDisplay != null)
                    Text(
                      rating.ageDisplay!,
                      style: AppTypography.body(
                        11,
                        color: AppColors.mutedForeground,
                        tabularFigures: true,
                      ),
                    ),
                ],
              ),
              if (ageRatings.systems.length > 1) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: AppColors.mutedForeground,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showAllRatings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _AllRatingsBottomSheet(ageRatings: ageRatings),
    );
  }
}

class _AllRatingsBottomSheet extends StatelessWidget {
  final AgeRatings ageRatings;

  const _AllRatingsBottomSheet({required this.ageRatings});

  @override
  Widget build(BuildContext context) {
    final sortedSystems = ageRatings.systems.toList()
      ..sort((a, b) {
        const priority = [
          'ESRB',
          'PEGI',
          'USK',
          'CERO',
          'GRAC',
          'ACB',
          'CLASSIND',
        ];
        final aIndex = priority.indexOf(a);
        final bIndex = priority.indexOf(b);
        if (aIndex != -1 && bIndex != -1) return aIndex.compareTo(bIndex);
        if (aIndex != -1) return -1;
        if (bIndex != -1) return 1;
        return a.compareTo(b);
      });

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.72,
      ),
      decoration: BoxDecoration(
        color: AppColors.popover,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppColors.radiusLarge),
        ),
        border: Border(
          top: BorderSide(color: AppColors.borderHairline, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderLight,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Age Ratings',
                      style: AppTypography.display(
                        18,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    color: AppColors.mutedForeground,
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.borderHairline),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                itemCount: sortedSystems.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final rating = ageRatings.getRating(sortedSystems[index]);
                  if (rating == null) return const SizedBox.shrink();
                  return _buildRatingCard(rating);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRatingCard(AgeRating rating) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rating.rectangularRatingImage != null)
            Container(
              width: 56,
              height: 76,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                child: CachedNetworkImage(
                  imageUrl: ImageUtils.getOptimizedUrl(
                    rating.rectangularRatingImage!,
                    width: 120,
                    height: 160,
                    fit: 'contain',
                  ),
                  fit: BoxFit.contain,
                  placeholder: (context, url) =>
                      Container(color: AppColors.muted),
                  errorWidget: (context, url, error) => Container(
                    color: AppColors.muted,
                    child: const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              width: 56,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.muted,
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              ),
              child: Center(
                child: Text(
                  rating.ageControl?.toString() ?? '?',
                  style: AppTypography.display(
                    22,
                    weight: FontWeight.w700,
                    color: AppColors.foreground,
                  ).copyWith(fontFeatures: AppTypography.tabular),
                ),
              ),
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rating.systemDisplayName,
                  style: AppTypography.body(
                    11.5,
                    weight: FontWeight.w600,
                    color: AppColors.mutedForeground,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  rating.compactDisplay,
                  style: AppTypography.display(
                    15.5,
                    weight: FontWeight.w700,
                    color: AppColors.foreground,
                  ),
                ),
                if (rating.ageDisplay != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    rating.ageDisplay!,
                    style: AppTypography.body(
                      12.5,
                      color: AppColors.mutedForeground,
                      tabularFigures: true,
                    ),
                  ),
                ],
                if (rating.descriptor != null &&
                    rating.descriptor!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.muted.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(AppColors.radiusXs),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Text(
                      rating.descriptor!,
                      style: AppTypography.body(
                        11,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

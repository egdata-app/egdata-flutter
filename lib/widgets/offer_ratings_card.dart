import 'package:flutter/material.dart';

import '../models/api/offer_polls.dart';
import '../models/api/offer_ratings.dart';
import '../models/api/offer_tops.dart';
import '../theme/app_theme.dart';
import 'offer_polls_card.dart';

/// Displays OpenCritic ratings, Epic Store top rankings, and optional Epic
/// Player Poll tags inside a cohesive egdata.app card.
class OfferRatingsCard extends StatelessWidget {
  final OfferRatings? ratings;
  final OfferTops? tops;
  final OfferPolls? polls;

  const OfferRatingsCard({super.key, this.ratings, this.tops, this.polls});

  ParsedOfferPolls get _parsedPolls => ParsedOfferPolls.fromOfferPolls(polls);

  /// Check if there's any data to display.
  bool get hasData =>
      (ratings != null &&
          (ratings!.recommendPercentage != null ||
              ratings!.criticAverage != null)) ||
      (tops != null && tops!.hasRankings) ||
      _parsedPolls.hasData;

  @override
  Widget build(BuildContext context) {
    final parsedPolls = _parsedPolls;
    final hasRatings =
        ratings != null &&
        (ratings!.recommendPercentage != null ||
            ratings!.criticAverage != null);
    final hasTops = tops?.hasRankings == true;

    if (!hasRatings && !hasTops && !parsedPolls.hasData) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasRatings) ...[
            _buildCriticRating(),
            if (parsedPolls.hasData || hasTops) ...[
              const SizedBox(height: 16),
              Divider(height: 1, color: AppColors.borderSubtle),
              const SizedBox(height: 16),
            ],
          ],
          if (parsedPolls.hasData) ...[
            _buildPlayerPolls(parsedPolls),
            if (hasTops) ...[
              const SizedBox(height: 16),
              Divider(height: 1, color: AppColors.borderSubtle),
              const SizedBox(height: 16),
            ],
          ],
          if (hasTops)
            _buildTopRankings(
              showSectionLabel: hasRatings || parsedPolls.hasData,
            ),
        ],
      ),
    );
  }

  Widget _buildCriticRating() {
    final percentage = ratings!.recommendPercentage;
    final criticAverage = ratings!.criticAverage;
    final criticRating = ratings!.criticRating;
    final reviewCount = ratings!.reviews?.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (criticAverage != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$criticAverage',
                style: AppTypography.display(
                  42,
                  weight: FontWeight.w800,
                  color: AppColors.primary,
                  height: 1.0,
                ).copyWith(fontFeatures: AppTypography.tabular),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (criticRating != null && criticRating.isNotEmpty)
                      Text(
                        criticRating,
                        style: AppTypography.display(
                          15,
                          weight: FontWeight.w700,
                          color: AppColors.foreground,
                        ),
                      ),
                    Text(
                      'OpenCritic Score',
                      style: AppTypography.body(
                        11.5,
                        weight: FontWeight.w500,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (percentage != null) const SizedBox(height: 12),
        ],
        if (percentage != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$percentage%',
                style: AppTypography.price(
                  20,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Critics Recommend',
                style: AppTypography.body(
                  13,
                  weight: FontWeight.w500,
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
            child: LinearProgressIndicator(
              value: (percentage / 100).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.muted,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.primary,
              ),
            ),
          ),
          if (reviewCount > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Based on $reviewCount critic ${reviewCount == 1 ? 'review' : 'reviews'}',
              style: AppTypography.body(
                11.5,
                color: AppColors.mutedForeground,
                tabularFigures: true,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildPlayerPolls(ParsedOfferPolls parsed) {
    final topTags = parsed.tags.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Epic Player Rating',
              style: AppTypography.display(
                13.5,
                weight: FontWeight.w700,
                color: AppColors.foreground,
              ),
            ),
            const Spacer(),
            if (parsed.averageRating != null && parsed.averageRating! > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 16,
                    color: AppColors.amber,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    parsed.averageRating!.toStringAsFixed(1),
                    style: AppTypography.price(
                      15,
                      weight: FontWeight.w700,
                      color: AppColors.foreground,
                    ),
                  ),
                  Text(
                    ' / 5',
                    style: AppTypography.body(
                      11.5,
                      color: AppColors.mutedForeground,
                      tabularFigures: true,
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (topTags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: topTags.map((tag) => PollTagPill(tag: tag)).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildTopRankings({required bool showSectionLabel}) {
    final sortedRankings = tops!.sortedRankings;
    final displayRankings = sortedRankings.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSectionLabel) ...[
          Text(
            'Top Rankings',
            style: AppTypography.display(
              13.5,
              weight: FontWeight.w700,
              color: AppColors.foreground,
            ),
          ),
          const SizedBox(height: 10),
        ],
        ...displayRankings.map((entry) {
          final collectionName = tops!.getCollectionName(entry.key);
          final position = entry.value;
          final rankColor = _getRankColor(position);

          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: rankColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(AppColors.radiusSm),
                  ),
                  child: Icon(
                    Icons.emoji_events_rounded,
                    size: 15,
                    color: rankColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: AppTypography.body(
                        13,
                        color: AppColors.mutedForeground,
                        tabularFigures: true,
                      ),
                      children: [
                        TextSpan(
                          text: '#$position ',
                          style: AppTypography.price(
                            13.5,
                            weight: FontWeight.w700,
                            color: AppColors.foreground,
                          ),
                        ),
                        TextSpan(text: 'in $collectionName'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        if (sortedRankings.length > 3)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '+${sortedRankings.length - 3} more ranking${sortedRankings.length - 3 == 1 ? '' : 's'}',
              style: AppTypography.body(
                12,
                weight: FontWeight.w600,
                color: AppColors.primary,
                tabularFigures: true,
              ),
            ),
          ),
      ],
    );
  }

  Color _getRankColor(int position) {
    if (position == 1) return AppColors.gold;
    if (position <= 3) return AppColors.silver;
    if (position <= 10) return AppColors.bronze;
    return AppColors.primary;
  }
}

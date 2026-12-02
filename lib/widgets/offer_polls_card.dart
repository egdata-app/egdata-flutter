import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/api/offer_polls.dart';
import '../theme/app_theme.dart';

/// Parsed Epic Player Poll item extracted from [OfferPolls.data].
class ParsedPollTag {
  final String title;
  final String subtitle;
  final String? emojiOrUrl;
  final int total;

  const ParsedPollTag({
    required this.title,
    required this.subtitle,
    this.emojiOrUrl,
    required this.total,
  });

  bool get isImageUrl =>
      emojiOrUrl != null &&
      (emojiOrUrl!.startsWith('http://') || emojiOrUrl!.startsWith('https://'));
}

/// Parsed structure for [OfferPolls].
class ParsedOfferPolls {
  final double? averageRating;
  final List<ParsedPollTag> tags;

  const ParsedOfferPolls({this.averageRating, required this.tags});

  bool get hasData =>
      (averageRating != null && averageRating! > 0) || tags.isNotEmpty;

  factory ParsedOfferPolls.fromOfferPolls(OfferPolls? polls) {
    if (polls == null || polls.data == null) {
      return const ParsedOfferPolls(tags: []);
    }

    final raw = polls.data!;
    final Map<String, dynamic> root = raw['poll'] is Map<String, dynamic>
        ? raw['poll'] as Map<String, dynamic>
        : raw;

    final avgRating = (root['averageRating'] as num?)?.toDouble();
    final rawResults = root['pollResult'];
    final tags = <ParsedPollTag>[];

    if (rawResults is List) {
      for (final item in rawResults) {
        if (item is! Map<String, dynamic>) continue;
        final loc = item['localizations'];
        if (loc is! Map<String, dynamic>) continue;

        final resultTitle =
            (loc['resultTitle'] as String?)?.trim() ??
            (loc['text'] as String?)?.trim() ??
            '';
        if (resultTitle.isEmpty) continue;

        final resultText = (loc['resultText'] as String?)?.trim() ?? '';
        final resultEmoji =
            (loc['resultEmoji'] as String?)?.trim() ??
            (loc['emoji'] as String?)?.trim();
        final total = (item['total'] as num?)?.toInt() ?? 0;

        tags.add(
          ParsedPollTag(
            title: resultTitle,
            subtitle: resultText,
            emojiOrUrl: (resultEmoji != null && resultEmoji.isNotEmpty)
                ? resultEmoji
                : null,
            total: total,
          ),
        );
      }
      tags.sort((a, b) => b.total.compareTo(a.total));
    }

    return ParsedOfferPolls(averageRating: avgRating, tags: tags);
  }
}

/// Displays Epic Player Polls (player star average + emoji/tag pills) inside an
/// `AppColors.cardTranslucent` container.
class OfferPollsCard extends StatelessWidget {
  final OfferPolls? polls;
  final int maxTags;

  const OfferPollsCard({super.key, required this.polls, this.maxTags = 6});

  @override
  Widget build(BuildContext context) {
    final parsed = ParsedOfferPolls.fromOfferPolls(polls);
    if (!parsed.hasData) return const SizedBox.shrink();

    final displayTags = parsed.tags.take(maxTags).toList();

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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                ),
                child: const Icon(
                  Icons.poll_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Epic Player Polls',
                      style: AppTypography.display(
                        16,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ),
                    ),
                    Text(
                      'Community feedback from Epic Games players',
                      style: AppTypography.body(
                        11.5,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              if (parsed.averageRating != null && parsed.averageRating! > 0)
                _AverageRatingPill(rating: parsed.averageRating!),
            ],
          ),
          if (displayTags.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: displayTags
                  .map((tag) => PollTagPill(tag: tag))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _AverageRatingPill extends StatelessWidget {
  final double rating;

  const _AverageRatingPill({required this.rating});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 16, color: AppColors.amber),
          const SizedBox(width: 4),
          Text(
            rating.toStringAsFixed(1),
            style: AppTypography.price(
              14,
              weight: FontWeight.w700,
              color: AppColors.foreground,
            ),
          ),
          Text(
            ' / 5',
            style: AppTypography.body(
              11,
              color: AppColors.mutedForeground,
              tabularFigures: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable pill displaying a single Epic player poll result.
class PollTagPill extends StatelessWidget {
  final ParsedPollTag tag;

  const PollTagPill({super.key, required this.tag});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderHairline, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tag.emojiOrUrl != null) ...[
            if (tag.isImageUrl)
              CachedNetworkImage(
                imageUrl: tag.emojiOrUrl!,
                width: 24,
                height: 24,
                fit: BoxFit.contain,
                placeholder: (context, url) =>
                    const SizedBox(width: 24, height: 24),
                errorWidget: (context, url, error) => const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: AppColors.primaryLight,
                ),
              )
            else
              Text(tag.emojiOrUrl!, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tag.subtitle.isNotEmpty)
                  Text(
                    tag.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      10.5,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                Text(
                  tag.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(
                    12.5,
                    weight: FontWeight.w700,
                    color: AppColors.foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

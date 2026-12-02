import 'package:flutter/material.dart';

import '../models/api/free_game.dart';
import '../theme/app_theme.dart';

/// Banner indicating an offer is currently free or was previously given away.
class OfferGiveawayBanner extends StatelessWidget {
  final List<Giveaway> giveaways;

  const OfferGiveawayBanner({super.key, required this.giveaways});

  Giveaway? get mostRecent => giveaways.isNotEmpty ? giveaways.first : null;

  @override
  Widget build(BuildContext context) {
    final recent = mostRecent;
    if (recent == null) return const SizedBox.shrink();

    final isMultiple = giveaways.length > 1;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isMultiple ? () => _showAllGiveaways(context) : null,
        splashColor: AppColors.emerald.withValues(alpha: 0.16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.emerald.withValues(alpha: 0.16),
                AppColors.emerald.withValues(alpha: 0.06),
              ],
            ),
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(
              color: AppColors.emerald.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                ),
                child: const Icon(
                  Icons.card_giftcard_rounded,
                  color: AppColors.emeraldLight,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          recent.isActive ? 'FREE NOW' : 'PREVIOUSLY FREE',
                          style: AppTypography.body(
                            11,
                            weight: FontWeight.w800,
                            color: AppColors.emeraldLight,
                          ),
                        ),
                        if (recent.isActive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.emerald,
                              borderRadius: BorderRadius.circular(
                                AppColors.radiusPill,
                              ),
                            ),
                            child: Text(
                              'ACTIVE',
                              style: AppTypography.body(
                                9.5,
                                weight: FontWeight.w800,
                                color: AppColors.primaryForeground,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      recent.compactDate,
                      style: AppTypography.display(
                        15.5,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ).copyWith(fontFeatures: AppTypography.tabular),
                    ),
                    if (isMultiple) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text(
                            'Given away ${giveaways.length} times',
                            style: AppTypography.body(
                              12,
                              color: AppColors.mutedForeground,
                              tabularFigures: true,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: AppColors.emeraldLight,
                          ),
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
    );
  }

  void _showAllGiveaways(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _AllGiveawaysBottomSheet(giveaways: giveaways),
    );
  }
}

class _AllGiveawaysBottomSheet extends StatelessWidget {
  final List<Giveaway> giveaways;

  const _AllGiveawaysBottomSheet({required this.giveaways});

  @override
  Widget build(BuildContext context) {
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
                      color: AppColors.emerald.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.card_giftcard_rounded,
                      color: AppColors.emeraldLight,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Giveaway History',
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
                itemCount: giveaways.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _buildGiveawayCard(giveaways[index], index == 0),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGiveawayCard(Giveaway giveaway, bool isMostRecent) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(
          color: isMostRecent
              ? AppColors.emerald.withValues(alpha: 0.38)
              : AppColors.borderHairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (giveaway.isActive)
                _buildStatusBadge(
                  'Active Now',
                  AppColors.emerald,
                  AppColors.primaryForeground,
                )
              else if (giveaway.isPast)
                _buildStatusBadge(
                  'Ended',
                  AppColors.muted,
                  AppColors.mutedForeground,
                )
              else if (giveaway.isFuture)
                _buildStatusBadge(
                  'Upcoming',
                  AppColors.primary.withValues(alpha: 0.16),
                  AppColors.primaryLight,
                ),
              if (isMostRecent)
                _buildStatusBadge(
                  'Most Recent',
                  AppColors.emerald.withValues(alpha: 0.16),
                  AppColors.emeraldLight,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_rounded,
                size: 15,
                color: AppColors.mutedForeground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  giveaway.dateRange,
                  style: AppTypography.body(
                    13.5,
                    weight: FontWeight.w600,
                    color: AppColors.foreground,
                    tabularFigures: true,
                  ),
                ),
              ),
            ],
          ),
          if (giveaway.title != null && giveaway.title!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              giveaway.title!,
              style: AppTypography.body(12.5, color: AppColors.mutedForeground),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String label, Color background, Color textColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
      ),
      child: Text(
        label,
        style: AppTypography.body(
          10.5,
          weight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

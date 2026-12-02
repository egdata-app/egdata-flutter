import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../models/api/offer_details.dart';
import '../theme/app_theme.dart';
import '../utils/image_utils.dart';

enum AchievementSortBy { name, xp, tier }

enum AchievementFilter { all, visible, hidden }

enum AchievementTier { platinum, gold, silver, bronze }

extension AchievementTierExtension on AchievementTier {
  String get label {
    switch (this) {
      case AchievementTier.platinum:
        return 'Platinum';
      case AchievementTier.gold:
        return 'Gold';
      case AchievementTier.silver:
        return 'Silver';
      case AchievementTier.bronze:
        return 'Bronze';
    }
  }

  Color get color {
    switch (this) {
      case AchievementTier.platinum:
        return AppColors.platinum;
      case AchievementTier.gold:
        return AppColors.gold;
      case AchievementTier.silver:
        return AppColors.silver;
      case AchievementTier.bronze:
        return AppColors.bronze;
    }
  }

  List<Color> get gradientColors {
    switch (this) {
      case AchievementTier.platinum:
        return [
          AppColors.platinum.withValues(alpha: 0.30),
          AppColors.primary.withValues(alpha: 0.14),
        ];
      case AchievementTier.gold:
        return [
          AppColors.gold.withValues(alpha: 0.28),
          AppColors.amber.withValues(alpha: 0.12),
        ];
      case AchievementTier.silver:
        return [
          AppColors.silver.withValues(alpha: 0.25),
          AppColors.muted.withValues(alpha: 0.35),
        ];
      case AchievementTier.bronze:
        return [
          AppColors.bronze.withValues(alpha: 0.28),
          AppColors.bronze.withValues(alpha: 0.10),
        ];
    }
  }

  int get sortOrder {
    switch (this) {
      case AchievementTier.platinum:
        return 0;
      case AchievementTier.gold:
        return 1;
      case AchievementTier.silver:
        return 2;
      case AchievementTier.bronze:
        return 3;
    }
  }

  static AchievementTier fromXp(int xp) {
    if (xp >= 250) return AchievementTier.platinum;
    if (xp >= 100) return AchievementTier.gold;
    if (xp >= 50) return AchievementTier.silver;
    return AchievementTier.bronze;
  }
}

/// Achievements bottom sheet with real achievement artwork, rarity badge
/// gradients from [AppColors], search, filter, and sort controls.
class AchievementsBottomSheet extends HookWidget {
  final List<Achievement> achievements;

  const AchievementsBottomSheet({super.key, required this.achievements});

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final sortBy = useState(AchievementSortBy.tier);
    final filter = useState(AchievementFilter.all);
    final searchQuery = useState('');
    final searchController = useTextEditingController();

    final totalXp = useMemoized(
      () => achievements.fold<int>(0, (sum, a) => sum + a.xp),
      [achievements],
    );

    final filteredAchievements = useMemoized(() {
      var list = achievements.toList();

      if (filter.value == AchievementFilter.visible) {
        list = list.where((a) => !a.hidden).toList();
      } else if (filter.value == AchievementFilter.hidden) {
        list = list.where((a) => a.hidden).toList();
      }

      if (searchQuery.value.isNotEmpty) {
        final query = searchQuery.value.toLowerCase();
        list = list
            .where(
              (a) =>
                  a.unlockedDisplayName.toLowerCase().contains(query) ||
                  a.unlockedDescription.toLowerCase().contains(query) ||
                  a.flavorText.toLowerCase().contains(query),
            )
            .toList();
      }

      switch (sortBy.value) {
        case AchievementSortBy.name:
          list.sort(
            (a, b) => a.unlockedDisplayName.compareTo(b.unlockedDisplayName),
          );
        case AchievementSortBy.xp:
          list.sort((a, b) => b.xp.compareTo(a.xp));
        case AchievementSortBy.tier:
          list.sort((a, b) {
            final tierA = AchievementTierExtension.fromXp(a.xp);
            final tierB = AchievementTierExtension.fromXp(b.xp);
            final tierCompare = tierA.sortOrder.compareTo(tierB.sortOrder);
            if (tierCompare != 0) return tierCompare;
            return b.xp.compareTo(a.xp);
          });
      }

      return list;
    }, [achievements, sortBy.value, filter.value, searchQuery.value]);

    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      decoration: BoxDecoration(
        color: AppColors.popover,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppColors.radiusLarge),
        ),
        border: Border(
          top: BorderSide(color: AppColors.borderHairline, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Handle bar
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.borderLight,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: AchievementTier.gold.gradientColors,
                    ),
                    borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    color: AppColors.gold,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Achievements',
                        style: AppTypography.display(
                          18,
                          weight: FontWeight.w700,
                          color: AppColors.foreground,
                        ),
                      ),
                      Text(
                        '${achievements.length} total · $totalXp XP',
                        style: AppTypography.body(
                          12,
                          color: AppColors.mutedForeground,
                          tabularFigures: true,
                        ),
                      ),
                    ],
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

          // Search bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              controller: searchController,
              onChanged: (value) => searchQuery.value = value,
              decoration: InputDecoration(
                hintText: 'Search achievements...',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppColors.mutedForeground,
                  size: 20,
                ),
                suffixIcon: searchQuery.value.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.clear_rounded,
                          color: AppColors.mutedForeground,
                          size: 18,
                        ),
                        tooltip: 'Clear search',
                        onPressed: () {
                          searchController.clear();
                          searchQuery.value = '';
                        },
                      )
                    : null,
              ),
              style: AppTypography.body(14, color: AppColors.foreground),
            ),
          ),

          // Filter & sort dropdowns
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: _buildFilterDropdown(filter)),
                const SizedBox(width: 10),
                Expanded(child: _buildSortDropdown(sortBy)),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Results count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${filteredAchievements.length} achievement${filteredAchievements.length == 1 ? '' : 's'}',
                style: AppTypography.body(
                  12,
                  weight: FontWeight.w600,
                  color: AppColors.mutedForeground,
                  tabularFigures: true,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Achievements list
          Expanded(
            child: filteredAchievements.isEmpty
                ? _buildEmptyState()
                : ListView.separated(
                    padding: EdgeInsets.only(
                      left: 16,
                      right: 16,
                      bottom: bottomPadding + 16,
                    ),
                    itemCount: filteredAchievements.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) =>
                        _buildAchievementCard(filteredAchievements[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown(ValueNotifier<AchievementFilter> filter) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: DropdownButton<AchievementFilter>(
        value: filter.value,
        onChanged: (value) {
          if (value != null) filter.value = value;
        },
        isExpanded: true,
        underline: const SizedBox.shrink(),
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          color: AppColors.mutedForeground,
        ),
        dropdownColor: AppColors.popover,
        style: AppTypography.body(13, color: AppColors.foreground),
        items: const [
          DropdownMenuItem(
            value: AchievementFilter.all,
            child: Text('All Achievements'),
          ),
          DropdownMenuItem(
            value: AchievementFilter.visible,
            child: Text('Visible Only'),
          ),
          DropdownMenuItem(
            value: AchievementFilter.hidden,
            child: Text('Hidden Only'),
          ),
        ],
      ),
    );
  }

  Widget _buildSortDropdown(ValueNotifier<AchievementSortBy> sortBy) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: DropdownButton<AchievementSortBy>(
        value: sortBy.value,
        onChanged: (value) {
          if (value != null) sortBy.value = value;
        },
        isExpanded: true,
        underline: const SizedBox.shrink(),
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          color: AppColors.mutedForeground,
        ),
        dropdownColor: AppColors.popover,
        style: AppTypography.body(13, color: AppColors.foreground),
        items: const [
          DropdownMenuItem(
            value: AchievementSortBy.tier,
            child: Text('Sort by Tier'),
          ),
          DropdownMenuItem(
            value: AchievementSortBy.xp,
            child: Text('Sort by XP'),
          ),
          DropdownMenuItem(
            value: AchievementSortBy.name,
            child: Text('Sort by Name'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 52,
            color: AppColors.mutedForeground.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 12),
          Text(
            'No achievements found',
            style: AppTypography.display(
              15,
              weight: FontWeight.w600,
              color: AppColors.foreground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Try adjusting your search or filters',
            style: AppTypography.body(13, color: AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }

  Widget _buildAchievementCard(Achievement achievement) {
    final tier = AchievementTierExtension.fromXp(achievement.xp);
    final iconUrl = achievement.unlockedIconLink.isNotEmpty
        ? achievement.unlockedIconLink
        : achievement.lockedIconLink;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(
          color: achievement.hidden
              ? AppColors.borderHairline
              : tier.color.withValues(alpha: 0.32),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Actual achievement icon with rarity gradient frame & trophy fallback
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: tier.gradientColors,
              ),
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              border: Border.all(color: tier.color.withValues(alpha: 0.45)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: iconUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: ImageUtils.getThumbnailUrl(iconUrl, size: 128),
                      fit: BoxFit.cover,
                      placeholder: (context, url) => _buildTrophyFallback(tier),
                      errorWidget: (context, url, error) =>
                          _buildTrophyFallback(tier),
                    )
                  : _buildTrophyFallback(tier),
            ),
          ),
          const SizedBox(width: 12),

          // Achievement details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        achievement.unlockedDisplayName,
                        style: AppTypography.display(
                          14.5,
                          weight: FontWeight.w700,
                          color: AppColors.foreground,
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (achievement.hidden) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.muted,
                          borderRadius: BorderRadius.circular(
                            AppColors.radiusXs,
                          ),
                          border: Border.all(color: AppColors.borderHairline),
                        ),
                        child: Text(
                          'HIDDEN',
                          style: AppTypography.body(
                            9.5,
                            weight: FontWeight.w700,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (achievement.unlockedDescription.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    achievement.unlockedDescription,
                    style: AppTypography.body(
                      12.5,
                      color: AppColors.mutedForeground,
                      height: 1.4,
                    ),
                  ),
                ],
                if (achievement.flavorText.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    achievement.flavorText,
                    style: AppTypography.body(
                      11.5,
                      color: AppColors.textMuted,
                      height: 1.35,
                    ).copyWith(fontStyle: FontStyle.italic),
                  ),
                ],
                const SizedBox(height: 10),
                // Rarity gradient badge, XP, and unlock %
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: tier.gradientColors),
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusPill,
                        ),
                        border: Border.all(
                          color: tier.color.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        tier.label,
                        style: AppTypography.body(
                          10.5,
                          weight: FontWeight.w700,
                          color: tier.color,
                        ),
                      ),
                    ),
                    Text(
                      '${achievement.xp} XP',
                      style: AppTypography.body(
                        12,
                        weight: FontWeight.w600,
                        color: AppColors.foreground,
                        tabularFigures: true,
                      ),
                    ),
                    if (achievement.completedPercent > 0)
                      Text(
                        '${achievement.completedPercent.toStringAsFixed(1)}% unlocked',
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
          ),
        ],
      ),
    );
  }

  Widget _buildTrophyFallback(AchievementTier tier) {
    return Center(
      child: Icon(Icons.emoji_events_rounded, color: tier.color, size: 26),
    );
  }
}

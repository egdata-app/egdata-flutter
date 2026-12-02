import 'package:flutter/material.dart';

import '../database/database_service.dart';
import '../models/followed_game.dart';
import '../models/notification_topics.dart';
import '../services/analytics_service.dart';
import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/notification_topic_selector.dart';
import '../widgets/price_badge.dart';
import '../widgets/progressive_image.dart';
import 'mobile_offer_detail_page.dart';

enum _WatchlistFilter { all, onSale, free }

/// Dedicated watchlist / following screen for egdata.app.
class MobileFollowingPage extends StatefulWidget {
  final FollowService followService;
  final PushService? pushService;
  final SyncService syncService;
  final ApiService apiService;
  final VoidCallback? onBrowseCatalog;

  const MobileFollowingPage({
    super.key,
    required this.followService,
    this.pushService,
    required this.syncService,
    required this.apiService,
    this.onBrowseCatalog,
  });

  @override
  State<MobileFollowingPage> createState() => _MobileFollowingPageState();
}

class _MobileFollowingPageState extends State<MobileFollowingPage> {
  _WatchlistFilter _filter = _WatchlistFilter.all;
  bool _isRefreshing = false;
  String? _lastCountry;

  @override
  void initState() {
    super.initState();
    widget.followService.loadFollowedGames();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final country = AppSettingsScope.countryOf(context);
    if (_lastCountry != null && _lastCountry != country) {
      _refreshPrices(silent: true);
    }
    _lastCountry = country;
  }

  Future<void> _refreshPrices({bool silent = false}) async {
    if (_isRefreshing) return;
    final country = AppSettingsScope.countryOf(context);

    setState(() => _isRefreshing = true);
    try {
      await widget.syncService.syncFollowedGamePrices(country: country);
      await widget.followService.loadFollowedGames();
    } catch (e) {
      if (mounted && !silent) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to refresh prices: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  bool _isFreeEntry(FollowedGameEntry entry) {
    return entry.currentPrice != null && entry.currentPrice!.round() == 0;
  }

  void _openOfferDetail(BuildContext context, FollowedGameEntry entry) {
    final country = AppSettingsScope.countryOf(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileOfferDetailPage(
          offerId: entry.offerId,
          initialTitle: entry.title,
          initialImageUrl: entry.thumbnailUrl,
          country: country,
          followService: widget.followService,
          pushService: widget.pushService,
          apiService: widget.apiService,
        ),
      ),
    );
  }

  Future<void> _openTopicSelector(
    BuildContext context,
    FollowedGameEntry entry,
  ) async {
    final currentTopics = List<String>.from(entry.notificationTopics);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => NotificationTopicSelector(
        offerId: entry.offerId,
        currentTopics: currentTopics,
        onTopicsChanged: (newTopics) async {
          await widget.followService.updateGameTopics(entry.offerId, newTopics);
        },
      ),
    );
  }

  Future<void> _unfollowWithUndo(
    BuildContext context,
    FollowedGameEntry entry,
  ) async {
    final backup = FollowedGame(
      offerId: entry.offerId,
      title: entry.title,
      namespace: entry.namespace,
      thumbnailUrl: entry.thumbnailUrl,
      followedAt: entry.followedAt,
      notificationTopics: List<String>.from(entry.notificationTopics),
    );
    final previousTopics = List<String>.from(entry.notificationTopics);

    await widget.followService.unfollowGame(entry.offerId);
    AnalyticsService().logFollowGame(
      gameId: entry.offerId,
      gameName: entry.title,
      followed: false,
    );

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${entry.title} from watchlist'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Undo',
          textColor: AppColors.primary,
          onPressed: () {
            widget.followService.followGame(
              backup,
              notificationTopics: previousTopics,
            );
          },
        ),
      ),
    );
  }

  String _summarizeTopics(List<String> topics) {
    if (topics.isEmpty) return 'Alerts muted';
    final labels = <String>[];
    for (final raw in topics) {
      final parsed = OfferNotificationTopic.parseTopicString(raw);
      if (parsed == null) continue;
      final key = parsed['key'];
      if (key == '*') return 'All alerts';
      switch (key) {
        case 'price':
          labels.add('Price');
        case 'metadata':
          labels.add('Metadata');
        case 'builds':
          labels.add('Builds');
        default:
          if (key != null && key.isNotEmpty) labels.add(key);
      }
    }
    if (labels.isEmpty) return 'Custom alerts';
    return labels.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.followService,
      builder: (context, _) {
        final entries = List<FollowedGameEntry>.from(
          widget.followService.followedEntries,
        )..sort((a, b) => b.followedAt.compareTo(a.followedAt));

        final onSaleCount = entries.where((e) => e.isOnSale).length;
        final freeCount = entries.where(_isFreeEntry).length;

        final filtered = switch (_filter) {
          _WatchlistFilter.all => entries,
          _WatchlistFilter.onSale => entries.where((e) => e.isOnSale).toList(),
          _WatchlistFilter.free => entries.where(_isFreeEntry).toList(),
        };

        return RefreshIndicator(
          onRefresh: _refreshPrices,
          color: AppColors.primary,
          backgroundColor: AppColors.popover,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Following',
                                  style: AppTypography.display(
                                    22,
                                    weight: FontWeight.w700,
                                    color: AppColors.foreground,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.muted,
                                    borderRadius: BorderRadius.circular(
                                      AppColors.radiusPill,
                                    ),
                                    border: Border.all(
                                      color: AppColors.borderHairline,
                                    ),
                                  ),
                                  child: Text(
                                    '${entries.length}',
                                    style: AppTypography.body(
                                      12,
                                      weight: FontWeight.w700,
                                      color: AppColors.mutedForeground,
                                      tabularFigures: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Track price drops, discounts, and build alerts',
                              style: AppTypography.body(
                                12.5,
                                color: AppColors.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Refresh followed game prices',
                        child: Tooltip(
                          message: 'Refresh prices',
                          child: Material(
                            color: AppColors.cardTranslucent,
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSmall,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _isRefreshing ? null : _refreshPrices,
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    AppColors.radiusSmall,
                                  ),
                                  border: Border.all(
                                    color: AppColors.borderHairline,
                                  ),
                                ),
                                child: Center(
                                  child: _isRefreshing
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.primary,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.refresh_rounded,
                                          size: 19,
                                          color: AppColors.foreground,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Filter chips (only when user follows at least 1 game)
              if (entries.isNotEmpty)
                SliverToBoxAdapter(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Row(
                      children: [
                        _FilterChipPill(
                          label: 'All (${entries.length})',
                          selected: _filter == _WatchlistFilter.all,
                          onTap: () =>
                              setState(() => _filter = _WatchlistFilter.all),
                        ),
                        const SizedBox(width: 8),
                        _FilterChipPill(
                          label: 'On Sale ($onSaleCount)',
                          selected: _filter == _WatchlistFilter.onSale,
                          accentColor: AppColors.primary,
                          onTap: () =>
                              setState(() => _filter = _WatchlistFilter.onSale),
                        ),
                        const SizedBox(width: 8),
                        _FilterChipPill(
                          label: 'Free ($freeCount)',
                          selected: _filter == _WatchlistFilter.free,
                          accentColor: AppColors.emeraldLight,
                          onTap: () =>
                              setState(() => _filter = _WatchlistFilter.free),
                        ),
                      ],
                    ),
                  ),
                ),

              // Content
              if (entries.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 96),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.28,
                                ),
                              ),
                            ),
                            child: const Icon(
                              Icons.bookmark_outline_rounded,
                              size: 30,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Your watchlist is empty',
                            style: AppTypography.display(
                              18,
                              weight: FontWeight.w700,
                              color: AppColors.foreground,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Follow games across egdata.app to monitor discounts, historical lows, and build updates.',
                            textAlign: TextAlign.center,
                            style: AppTypography.body(
                              13.5,
                              color: AppColors.mutedForeground,
                              height: 1.45,
                            ),
                          ),
                          if (widget.onBrowseCatalog != null) ...[
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: widget.onBrowseCatalog,
                              icon: const Icon(Icons.explore_rounded, size: 18),
                              label: const Text('Browse Catalog'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 96),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _filter == _WatchlistFilter.onSale
                                ? Icons.local_offer_outlined
                                : Icons.card_giftcard_rounded,
                            size: 44,
                            color: AppColors.mutedForeground.withValues(
                              alpha: 0.45,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _filter == _WatchlistFilter.onSale
                                ? 'No followed games on sale'
                                : 'No free games in your watchlist',
                            style: AppTypography.display(
                              16,
                              weight: FontWeight.w600,
                              color: AppColors.foreground,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pull down to refresh prices or view all followed titles.',
                            textAlign: TextAlign.center,
                            style: AppTypography.body(
                              13,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: () =>
                                setState(() => _filter = _WatchlistFilter.all),
                            child: const Text('Show All'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final entry = filtered[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _FollowedGameCard(
                          entry: entry,
                          topicsSummary: _summarizeTopics(
                            entry.notificationTopics,
                          ),
                          hasActiveAlerts: entry.notificationTopics.isNotEmpty,
                          onTap: () => _openOfferDetail(context, entry),
                          onAlertsTap: () => _openTopicSelector(context, entry),
                          onUnfollowTap: () =>
                              _unfollowWithUndo(context, entry),
                        ),
                      );
                    }, childCount: filtered.length),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _FilterChipPill({
    required this.label,
    required this.selected,
    this.accentColor = AppColors.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? accentColor.withValues(alpha: 0.16)
          : AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusPill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.5)
                  : AppColors.borderHairline,
            ),
          ),
          child: Text(
            label,
            style: AppTypography.body(
              12.5,
              weight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? accentColor : AppColors.mutedForeground,
              tabularFigures: true,
            ),
          ),
        ),
      ),
    );
  }
}

class _FollowedGameCard extends StatelessWidget {
  final FollowedGameEntry entry;
  final String topicsSummary;
  final bool hasActiveAlerts;
  final VoidCallback onTap;
  final VoidCallback onAlertsTap;
  final VoidCallback onUnfollowTap;

  const _FollowedGameCard({
    required this.entry,
    required this.topicsSummary,
    required this.hasActiveAlerts,
    required this.onTap,
    required this.onAlertsTap,
    required this.onUnfollowTap,
  });

  @override
  Widget build(BuildContext context) {
    final isFree =
        entry.currentPrice != null && entry.currentPrice!.round() == 0;
    final hasPrice = entry.currentPrice != null;
    final discountPercent = entry.discountPercent ?? 0;

    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: AppColors.primary.withValues(alpha: 0.12),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(
              color: entry.isOnSale
                  ? AppColors.primary.withValues(alpha: 0.35)
                  : AppColors.borderHairline,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                child: SizedBox(
                  width: 96,
                  height: 60,
                  child:
                      entry.thumbnailUrl != null &&
                          entry.thumbnailUrl!.isNotEmpty
                      ? ProgressiveImage(
                          imageUrl: entry.thumbnailUrl!,
                          fit: BoxFit.cover,
                          placeholderWidth: 20,
                          finalWidth: 240,
                        )
                      : Container(
                          color: AppColors.muted,
                          child: const Center(
                            child: Icon(
                              Icons.videogame_asset_rounded,
                              size: 24,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),

              // Title, price, alerts summary
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.display(
                        14.5,
                        weight: FontWeight.w600,
                        color: AppColors.foreground,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 5),
                    if (hasPrice)
                      Row(
                        children: [
                          if (entry.isOnSale && !isFree) ...[
                            DiscountPill(discountPercent, compact: true),
                            const SizedBox(width: 6),
                          ],
                          if (entry.isOnSale &&
                              entry.formattedOriginalPrice.isNotEmpty) ...[
                            Text(
                              entry.formattedOriginalPrice,
                              style: AppTypography.price(
                                11.5,
                                weight: FontWeight.w500,
                                color: AppColors.mutedForeground,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (isFree)
                            const FreePill(compact: true)
                          else
                            Text(
                              entry.formattedCurrentPrice,
                              style: AppTypography.price(
                                13.5,
                                weight: FontWeight.w700,
                                color: AppColors.foreground,
                              ),
                            ),
                        ],
                      )
                    else
                      Text(
                        'Pull to sync price',
                        style: AppTypography.body(
                          11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          hasActiveAlerts
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          size: 12.5,
                          color: hasActiveAlerts
                              ? AppColors.primaryLight
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            topicsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(
                              11,
                              color: hasActiveAlerts
                                  ? AppColors.mutedForeground
                                  : AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),

              // Notification Bell + Unfollow actions
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniIconAction(
                    icon: hasActiveAlerts
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_none_rounded,
                    tooltip: 'Notification alerts',
                    active: hasActiveAlerts,
                    onTap: onAlertsTap,
                  ),
                  const SizedBox(height: 6),
                  _MiniIconAction(
                    icon: Icons.bookmark_remove_outlined,
                    tooltip: 'Unfollow',
                    destructive: true,
                    onTap: onUnfollowTap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniIconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final bool destructive;
  final VoidCallback onTap;

  const _MiniIconAction({
    required this.icon,
    required this.tooltip,
    this.active = false,
    this.destructive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = active
        ? AppColors.primary
        : destructive
        ? AppColors.mutedForeground
        : AppColors.mutedForeground;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppColors.radiusSmall),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: active
                  ? AppColors.primary.withValues(alpha: 0.14)
                  : AppColors.muted.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              border: Border.all(
                color: active
                    ? AppColors.primary.withValues(alpha: 0.4)
                    : AppColors.borderHairline,
              ),
            ),
            child: Icon(icon, size: 17, color: fg),
          ),
        ),
      ),
    );
  }
}

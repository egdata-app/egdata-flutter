import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../database/database_service.dart';
import '../models/followed_game.dart';
import '../models/settings.dart';
import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../services/sync_service.dart';
import '../services/widget_service.dart';
import '../theme/app_theme.dart';
import '../utils/platform_utils.dart';
import '../widgets/free_game_card.dart';
import '../widgets/offer_poster_card.dart';
import '../widgets/section_header.dart';
import '../widgets/skeleton_loading.dart';
import 'mobile_browse_page.dart';
import 'mobile_offer_detail_page.dart';

/// Epic Games Store freebies screen displaying giveaway stats, currently free
/// titles, upcoming giveaways, and past giveaway history.
class FreeGamesPage extends StatefulWidget {
  final DatabaseService db;
  final SyncService syncService;
  final FollowService followService;
  final PushService? pushService;
  final ApiService apiService;

  const FreeGamesPage({
    super.key,
    required this.db,
    required this.syncService,
    required this.followService,
    this.pushService,
    required this.apiService,
  });

  @override
  State<FreeGamesPage> createState() => _FreeGamesPageState();
}

class _FreeGamesPageState extends State<FreeGamesPage> {
  static final NumberFormat _intFormat = NumberFormat('#,##0');

  StreamSubscription<void>? _dbSubscription;

  List<FreeGameEntry> _localGames = const [];
  bool _loadingLocal = true;
  String? _localError;

  Map<String, FreeGame> _liveFreeGamesById = const {};

  FreeGamesStats? _stats;
  bool _loadingStats = true;
  String? _statsError;

  List<Offer> _pastGiveaways = const [];
  bool _loadingPast = true;
  String? _pastError;

  String? _loadedCountry;

  @override
  void initState() {
    super.initState();
    _loadLocalFreeGames();
    _dbSubscription = widget.db.isar.freeGameEntrys.watchLazy().listen((_) {
      _loadLocalFreeGames();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final country = AppSettingsScope.countryOf(context);
    if (_loadedCountry != country) {
      _loadedCountry = country;
      _loadStats(country);
      _loadLiveFreeGames(country);
      _loadPastGiveaways(country);
    }
  }

  @override
  void dispose() {
    _dbSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadLocalFreeGames() async {
    try {
      final games = await widget.db.getAllFreeGames();
      games.sort((a, b) {
        final aActive = a.isActive ? 0 : 1;
        final bActive = b.isActive ? 0 : 1;
        if (aActive != bActive) return aActive.compareTo(bActive);
        final aDate = a.startDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bDate = b.startDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate);
      });
      if (!mounted) return;
      setState(() {
        _localGames = games;
        _loadingLocal = false;
        _localError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLocal = false;
        _localError = e.toString();
      });
    }
  }

  Future<void> _loadLiveFreeGames(String country) async {
    try {
      final games = await widget.apiService.getFreeGames(country: country);
      if (!mounted || _loadedCountry != country) return;
      setState(() {
        _liveFreeGamesById = {for (final g in games) g.id: g};
      });
    } catch (e) {
      debugPrint('FreeGamesPage: failed to fetch live free game metadata: $e');
    }
  }

  Future<void> _loadStats(String country) async {
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    try {
      final stats = await widget.apiService.getFreeGamesStats(country: country);
      if (!mounted || _loadedCountry != country) return;
      setState(() {
        _stats = stats;
        _loadingStats = false;
      });
    } catch (e) {
      if (!mounted || _loadedCountry != country) return;
      setState(() {
        _loadingStats = false;
        _statsError = e.toString();
      });
    }
  }

  Future<void> _loadPastGiveaways(String country) async {
    setState(() {
      _loadingPast = true;
      _pastError = null;
    });
    try {
      final response = await widget.apiService.search(
        const SearchRequest(
          pastGiveaways: true,
          sortBy: SearchSortBy.giveawayDate,
          sortDir: SearchSortDir.desc,
          limit: 12,
        ),
        country: country,
        fields: 'card',
      );
      if (!mounted || _loadedCountry != country) return;
      setState(() {
        _pastGiveaways = response.offers;
        _loadingPast = false;
      });
    } catch (e) {
      if (!mounted || _loadedCountry != country) return;
      setState(() {
        _loadingPast = false;
        _pastError = e.toString();
      });
    }
  }

  Future<void> _handleRefresh() async {
    final settings =
        AppSettingsScope.maybeOf(context)?.settings ?? const AppSettings();
    final country = settings.country;

    final syncResult = await widget.syncService.performSync(
      settings,
      skipLocalNotifications: PlatformUtils.isMobile,
    );

    if (mounted && syncResult.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sync issue: ${syncResult.error}')),
      );
    }

    await Future.wait([
      _loadLocalFreeGames(),
      _loadLiveFreeGames(country),
      _loadStats(country),
      _loadPastGiveaways(country),
      WidgetService(
        apiService: widget.apiService,
      ).updateWidget(country: country),
    ]);
  }

  String _resolveClaimUrl(FreeGameEntry entry) {
    final live = _liveFreeGamesById[entry.offerId];
    final rawSlug = (live?.productSlug?.isNotEmpty == true)
        ? live!.productSlug!
        : (live?.urlSlug.isNotEmpty == true ? live!.urlSlug : null);

    if (rawSlug != null && rawSlug.isNotEmpty) {
      final cleaned = rawSlug
          .replaceFirst(RegExp(r'^/+'), '')
          .replaceFirst(RegExp(r'/home$'), '');
      if (cleaned.isNotEmpty) {
        return 'https://store.epicgames.com/p/$cleaned';
      }
    }
    return 'https://store.epicgames.com/browse?q=${Uri.encodeComponent(entry.title)}';
  }

  List<FreeGameEntry> _effectiveEntries() {
    if (_localGames.isNotEmpty) return _localGames;
    if (_liveFreeGamesById.isEmpty) return const [];
    return _liveFreeGamesById.values.map((game) {
      final image = OfferListTileImageHelper.selectWide(game.keyImages);
      return FreeGameEntry()
        ..offerId = game.id
        ..title = game.title
        ..namespace = game.namespace
        ..thumbnailUrl = image
        ..startDate = game.giveaway?.startDate
        ..endDate = game.giveaway?.endDate
        ..platforms = [game.giveaway?.title ?? 'epic']
        ..syncedAt = DateTime.now()
        ..notifiedNewGame = false;
    }).toList();
  }

  void _navigateToOffer(
    BuildContext context, {
    required String offerId,
    String? title,
    String? imageUrl,
  }) {
    final country = AppSettingsScope.countryOf(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileOfferDetailPage(
          offerId: offerId,
          initialTitle: title,
          initialImageUrl: imageUrl,
          country: country,
          followService: widget.followService,
          pushService: widget.pushService,
          apiService: widget.apiService,
        ),
      ),
    );
  }

  void _openAllPastGiveaways(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileBrowsePage(
          followService: widget.followService,
          pushService: widget.pushService,
          apiService: widget.apiService,
          initialFilter: const SearchRequest(
            pastGiveaways: true,
            sortBy: SearchSortBy.giveawayDate,
            sortDir: SearchSortDir.desc,
          ),
          showBackButton: true,
        ),
      ),
    );
  }

  Future<void> _toggleFollowOffer(Offer offer) async {
    if (widget.followService.isFollowing(offer.id)) {
      await widget.followService.unfollowGame(offer.id);
    } else {
      await widget.followService.followGame(
        FollowedGame(
          offerId: offer.id,
          title: offer.title,
          namespace: offer.namespace,
          thumbnailUrl: OfferPosterCard.selectPortraitImage(offer.keyImages),
          followedAt: DateTime.now(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final country = AppSettingsScope.countryOf(context);
    final entries = _effectiveEntries();
    final activeGames = entries.where((g) => g.isActive).toList();
    final upcomingGames = entries.where((g) => g.isUpcoming).toList();

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.popover,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Giveaways Stats Band
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: _buildStatsBand(country),
            ),
          ),

          // Free Now Section
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
              child: SectionHeader(
                title: 'Free Now',
                subtitle: 'Claim on the Epic Games Store to keep forever',
                badgeLabel: activeGames.isNotEmpty
                    ? '${activeGames.length}'
                    : null,
              ),
            ),
          ),

          if (_loadingLocal && entries.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(child: _buildGiveawaySkeleton()),
            )
          else if (_localError != null && entries.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: _InlineRetryCard(
                  message: 'Could not load current giveaways.',
                  onRetry: _handleRefresh,
                ),
              ),
            )
          else if (activeGames.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.cardTranslucent,
                    borderRadius: BorderRadius.circular(AppColors.radiusMedium),
                    border: Border.all(color: AppColors.borderHairline),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.card_giftcard_rounded,
                        color: AppColors.mutedForeground,
                        size: 24,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No active freebies right now. Pull down to sync the latest giveaways.',
                          style: AppTypography.body(
                            13,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final game = activeGames[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FreeGameCard(
                      game: game,
                      followService: widget.followService,
                      pushService: widget.pushService,
                      isActive: true,
                      claimUrl: _resolveClaimUrl(game),
                      onTap: () => _navigateToOffer(
                        context,
                        offerId: game.offerId,
                        title: game.title,
                        imageUrl: game.thumbnailUrl,
                      ),
                    ),
                  );
                }, childCount: activeGames.length),
              ),
            ),

          // Coming Soon Section
          if (upcomingGames.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: SectionHeader(
                  title: 'Coming Soon',
                  subtitle: 'Next weekly Epic Games Store giveaways',
                  badgeLabel: '${upcomingGames.length}',
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final game = upcomingGames[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FreeGameCard(
                      game: game,
                      followService: widget.followService,
                      pushService: widget.pushService,
                      isActive: false,
                      onTap: () => _navigateToOffer(
                        context,
                        offerId: game.offerId,
                        title: game.title,
                        imageUrl: game.thumbnailUrl,
                      ),
                    ),
                  );
                }, childCount: upcomingGames.length),
              ),
            ),
          ],

          // Past Giveaways Preview Carousel
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: SectionHeader(
                title: 'Past Giveaways',
                subtitle: 'Previously free on the Epic Games Store',
                actionLabel: 'See all',
                onAction: () => _openAllPastGiveaways(context),
              ),
            ),
          ),
          SliverToBoxAdapter(child: _buildPastGiveawaysSection(country)),

          // Single clean bottom inset for EgdataBottomNav
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    );
  }

  Widget _buildStatsBand(String country) {
    if (_loadingStats && _stats == null) {
      return Shimmer(
        child: Container(
          height: 140,
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
        ),
      );
    }

    if (_statsError != null && _stats == null) {
      return _InlineRetryCard(
        message: 'Could not load giveaway statistics.',
        onRetry: () => _loadStats(country),
      );
    }

    final stats = _stats;
    if (stats == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.28)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.emerald.withValues(alpha: 0.10),
            AppColors.cardTranslucent,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TOTAL GIVEAWAY VALUE',
                      style: AppTypography.body(
                        10.5,
                        weight: FontWeight.w700,
                        color: AppColors.emeraldLight.withValues(alpha: 0.9),
                      ).copyWith(letterSpacing: 0.9),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stats.totalValue.formattedOriginalPrice,
                      style: AppTypography.display(
                        28,
                        weight: FontWeight.w800,
                        color: AppColors.emeraldLight,
                      ).copyWith(fontFeatures: AppTypography.tabular),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppColors.radiusMedium),
                  border: Border.all(
                    color: AppColors.emerald.withValues(alpha: 0.3),
                  ),
                ),
                child: const Icon(
                  Icons.card_giftcard_rounded,
                  color: AppColors.emeraldLight,
                  size: 24,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: AppColors.borderSubtle),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatsMetricCell(
                  label: 'Total Giveaways',
                  value: _intFormat.format(stats.totalGiveaways),
                ),
              ),
              Container(width: 1, height: 28, color: AppColors.borderSubtle),
              Expanded(
                child: _StatsMetricCell(
                  label: 'Unique Games',
                  value: _intFormat.format(stats.totalOffers),
                ),
              ),
              Container(width: 1, height: 28, color: AppColors.borderSubtle),
              Expanded(
                child: _StatsMetricCell(
                  label: 'Sellers',
                  value: _intFormat.format(stats.sellers),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGiveawaySkeleton() {
    return Shimmer(
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardTranslucent,
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          border: Border.all(color: AppColors.borderHairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AspectRatio(
              aspectRatio: 16 / 9,
              child: SkeletonBox(borderRadius: BorderRadius.zero),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: 200,
                    height: 18,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 8),
                  SkeletonBox(
                    width: 120,
                    height: 12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 12),
                  SkeletonBox(
                    width: double.infinity,
                    height: 40,
                    borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPastGiveawaysSection(String country) {
    if (_loadingPast && _pastGiveaways.isEmpty) {
      return SizedBox(
        height: 214,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, _) => const SkeletonPosterCard(width: 152),
        ),
      );
    }

    if (_pastError != null && _pastGiveaways.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _InlineRetryCard(
          message: 'Could not load past giveaways.',
          onRetry: () => _loadPastGiveaways(country),
        ),
      );
    }

    if (_pastGiveaways.isEmpty) {
      return const SizedBox.shrink();
    }

    return ListenableBuilder(
      listenable: widget.followService,
      builder: (context, _) {
        return SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _pastGiveaways.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final offer = _pastGiveaways[index];
              final isFollowed = widget.followService.isFollowing(offer.id);
              return OfferPosterCard.fromOffer(
                offer,
                width: 152,
                isFollowed: isFollowed,
                onToggleFollow: () => _toggleFollowOffer(offer),
                onTap: () => _navigateToOffer(
                  context,
                  offerId: offer.id,
                  title: offer.title,
                  imageUrl: OfferPosterCard.selectPortraitImage(
                    offer.keyImages,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _StatsMetricCell extends StatelessWidget {
  final String label;
  final String value;

  const _StatsMetricCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.display(
            17,
            weight: FontWeight.w700,
            color: AppColors.foreground,
          ).copyWith(fontFeatures: AppTypography.tabular),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.body(11, color: AppColors.mutedForeground),
        ),
      ],
    );
  }
}

class _InlineRetryCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _InlineRetryCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 18,
            color: AppColors.mutedForeground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.body(13, color: AppColors.mutedForeground),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class OfferListTileImageHelper {
  static String? selectWide(List<KeyImage> keyImages) {
    if (keyImages.isEmpty) return null;
    const preferred = [
      'OfferImageWide',
      'DieselStoreFrontWide',
      'DieselGameBoxWide',
      'DieselGameBoxTall',
      'Thumbnail',
    ];
    for (final type in preferred) {
      for (final img in keyImages) {
        if (img.type == type && img.url.isNotEmpty) return img.url;
      }
    }
    return keyImages.first.url.isNotEmpty ? keyImages.first.url : null;
  }
}

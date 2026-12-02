import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluquery/fluquery.dart';
import 'package:intl/intl.dart';

import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../widgets/free_games_notification_prompt_dialog.dart';
import '../widgets/genre_card.dart';
import '../widgets/offer_list_tile.dart';
import '../widgets/offer_poster_card.dart';
import '../widgets/price_badge.dart';
import '../widgets/progressive_image.dart';
import '../widgets/section_header.dart';
import '../widgets/skeleton_loading.dart';
import '../widgets/wear_install_prompt.dart';
import 'all_genres_page.dart';
import 'mobile_browse_page.dart';
import 'mobile_offer_detail_page.dart';

/// Home discovery dashboard for egdata.app mobile, modeled after the web
/// homepage with independent per-section loading states and skeletons.
class MobileDashboardPage extends HookWidget {
  final FollowService followService;
  final PushService? pushService;
  final ApiService apiService;
  final VoidCallback? onOpenBrowse;
  final void Function({String? query, SearchRequest? initialFilter})?
  onOpenBrowseWithFilter;
  final VoidCallback? onOpenFreebies;
  final VoidCallback? onOpenFollowing;

  const MobileDashboardPage({
    super.key,
    required this.followService,
    this.pushService,
    required this.apiService,
    this.onOpenBrowse,
    this.onOpenBrowseWithFilter,
    this.onOpenFreebies,
    this.onOpenFollowing,
  });

  static final NumberFormat _intFormat = NumberFormat('#,##0');

  void _openOfferDetail(
    BuildContext context, {
    required String offerId,
    required String country,
    String? title,
    String? imageUrl,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileOfferDetailPage(
          offerId: offerId,
          initialTitle: title,
          initialImageUrl: imageUrl,
          country: country,
          followService: followService,
          pushService: pushService,
          apiService: apiService,
        ),
      ),
    );
  }

  void _triggerBrowse(BuildContext context, {SearchRequest? filter}) {
    if (filter != null && onOpenBrowseWithFilter != null) {
      onOpenBrowseWithFilter!(initialFilter: filter);
      return;
    }
    if (filter == null && onOpenBrowse != null) {
      onOpenBrowse!();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileBrowsePage(
          followService: followService,
          pushService: pushService,
          apiService: apiService,
          initialFilter: filter,
          showBackButton: true,
        ),
      ),
    );
  }

  void _openGenre(BuildContext context, GenreInfo genre) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileBrowsePage(
          followService: followService,
          pushService: pushService,
          apiService: apiService,
          initialGenreId: genre.id,
          initialGenreName: genre.name,
          showBackButton: true,
        ),
      ),
    );
  }

  void _openAllGenres(BuildContext context, List<GenreWithOffers> genres) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AllGenresPage(
          genres: genres,
          followService: followService,
          pushService: pushService,
          apiService: apiService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsController = AppSettingsScope.of(context);
    final settings = settingsController.settings;
    final country = settings.country;
    final queryClient = useQueryClient();

    // Independent per-section queries (never block the whole screen)
    final homepageStatsQuery = useQuery<HomepageStats, Object>(
      queryKey: ['homepage-stats', country],
      queryFn: (_) => apiService.getHomepageStats(country: country),
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    final freeGamesQuery = useQuery<List<FreeGame>, Object>(
      queryKey: ['dashboard-free-games', country],
      queryFn: (_) async {
        final games = await apiService.getFreeGames(country: country);
        final now = DateTime.now();
        return games.where((g) {
          final giveaway = g.giveaway;
          if (giveaway == null) return false;
          return now.isAfter(giveaway.startDate) &&
              now.isBefore(giveaway.endDate);
        }).toList();
      },
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    final featuredDiscountsQuery = useQuery<List<Offer>, Object>(
      queryKey: ['dashboard-featured-discounts', country],
      queryFn: (_) =>
          apiService.getFeaturedDiscounts(country: country, limit: 10),
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    final topSellersQuery = useQuery<List<Offer>, Object>(
      queryKey: ['dashboard-top-sellers', country],
      queryFn: (_) => apiService.getTopSellers(country: country, limit: 6),
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    final upcomingQuery = useQuery<List<Offer>, Object>(
      queryKey: ['dashboard-upcoming', country],
      queryFn: (_) => apiService.getUpcomingOffers(country: country, limit: 6),
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    final genresQuery = useQuery<List<GenreWithOffers>, Object>(
      queryKey: ['dashboard-genres'],
      queryFn: (_) => apiService.getGenres(),
      staleTime: StaleTime(const Duration(minutes: 10)),
    );

    // First-launch Free Games notification prompt (staggered safely after Wear prompt)
    final promptedRef = useRef(false);
    useEffect(
      () {
        if (promptedRef.value ||
            settings.hasSeenFreeGamesNotificationPrompt ||
            settings.pushNotificationsEnabled ||
            pushService == null ||
            !pushService!.isAvailable) {
          return null;
        }

        var cancelled = false;
        Future<void>.delayed(const Duration(milliseconds: 1800), () async {
          if (cancelled || promptedRef.value || !context.mounted) return;
          // Avoid colliding with another modal route (e.g. WearInstallPrompt sheet)
          if (ModalRoute.of(context)?.isCurrent != true) return;
          promptedRef.value = true;

          final shouldEnable = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) =>
                const FreeGamesNotificationPromptDialog(),
          );

          if (shouldEnable == true && pushService != null) {
            final result = await pushService!.subscribe(
              topics: [PushTopics.freeGames],
            );
            await settingsController.update(
              (s) => s.copyWith(
                hasSeenFreeGamesNotificationPrompt: true,
                pushNotificationsEnabled: result.success
                    ? true
                    : s.pushNotificationsEnabled,
                notifyFreeGames: result.success ? true : s.notifyFreeGames,
              ),
            );
          } else {
            await settingsController.update(
              (s) => s.copyWith(hasSeenFreeGamesNotificationPrompt: true),
            );
          }
        });

        return () {
          cancelled = true;
        };
      },
      [
        settings.hasSeenFreeGamesNotificationPrompt,
        settings.pushNotificationsEnabled,
      ],
    );

    Future<void> handleRefresh() async {
      queryClient.invalidateQueries(queryKey: ['homepage-stats', country]);
      queryClient.invalidateQueries(
        queryKey: ['dashboard-free-games', country],
      );
      queryClient.invalidateQueries(
        queryKey: ['dashboard-featured-discounts', country],
      );
      queryClient.invalidateQueries(
        queryKey: ['dashboard-top-sellers', country],
      );
      queryClient.invalidateQueries(queryKey: ['dashboard-upcoming', country]);
      queryClient.invalidateQueries(queryKey: ['dashboard-genres']);

      await Future.wait([
        homepageStatsQuery.refetch(),
        freeGamesQuery.refetch(),
        featuredDiscountsQuery.refetch(),
        topSellersQuery.refetch(),
        upcomingQuery.refetch(),
        genresQuery.refetch(),
      ]);
    }

    return RefreshIndicator(
      onRefresh: handleRefresh,
      color: AppColors.primary,
      backgroundColor: AppColors.popover,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 14, bottom: 96),
        children: [
          // Invisible Wear OS prompt trigger (zero dead spacing!)
          if (Platform.isAndroid) const WearInstallPrompt(),

          // Search bar trigger
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SearchTriggerBar(onTap: () => _triggerBrowse(context)),
          ),

          // Quick-filter chips
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _QuickFilterChip(
                  icon: Icons.new_releases_outlined,
                  label: 'Just Released',
                  onTap: () => _triggerBrowse(
                    context,
                    filter: const SearchRequest(
                      sortBy: SearchSortBy.releaseDate,
                      sortDir: SearchSortDir.desc,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  icon: Icons.local_offer_outlined,
                  label: 'Price Drops',
                  onTap: () => _triggerBrowse(
                    context,
                    filter: const SearchRequest(
                      onSale: true,
                      sortBy: SearchSortBy.discountPercent,
                      sortDir: SearchSortDir.desc,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  icon: Icons.emoji_events_outlined,
                  label: 'Has Achievements',
                  onTap: () => _triggerBrowse(
                    context,
                    filter: const SearchRequest(tags: ['19847']),
                  ),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  icon: Icons.event_outlined,
                  label: 'Upcoming',
                  onTap: () => _triggerBrowse(
                    context,
                    filter: const SearchRequest(
                      sortBy: SearchSortBy.upcoming,
                      sortDir: SearchSortDir.asc,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  icon: Icons.trending_up_rounded,
                  label: 'Top Sellers',
                  onTap: () => _triggerBrowse(
                    context,
                    filter: const SearchRequest(
                      offerType: SearchOfferType.baseGame,
                      sortBy: SearchSortBy.lastModifiedDate,
                      sortDir: SearchSortDir.desc,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Stats Telemetry Strip
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildStatsStrip(homepageStatsQuery),
          ),

          // Followed games on sale banner (if any)
          ListenableBuilder(
            listenable: followService,
            builder: (context, _) {
              final onSaleFollowed = followService.followedEntries
                  .where((e) => e.isOnSale)
                  .length;
              if (onSaleFollowed == 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: _WatchlistSaleAlertBanner(
                  count: onSaleFollowed,
                  onTap: onOpenFollowing,
                ),
              );
            },
          ),

          // Free Games Now
          const SizedBox(height: 22),
          SectionHeader(
            title: 'Free Games Now',
            subtitle: 'Claim before the weekly rotation ends',
            actionLabel: 'See all',
            onAction: onOpenFreebies,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 12),
          _buildFreeGamesSection(context, freeGamesQuery, country),

          // Featured Discounts
          const SizedBox(height: 24),
          SectionHeader(
            title: 'Featured Discounts',
            subtitle: 'Highlighted deals across the store',
            actionLabel: 'See all',
            onAction: () => _triggerBrowse(
              context,
              filter: const SearchRequest(
                onSale: true,
                sortBy: SearchSortBy.discountPercent,
                sortDir: SearchSortDir.desc,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 12),
          _buildFeaturedDiscountsSection(
            context,
            featuredDiscountsQuery,
            country,
          ),

          // Top Sellers
          const SizedBox(height: 24),
          SectionHeader(
            title: 'Top Sellers',
            subtitle: 'Most popular titles on Epic Games Store',
            actionLabel: 'Browse',
            onAction: () => _triggerBrowse(context),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildTopSellersSection(context, topSellersQuery, country),
          ),

          // Upcoming Releases
          const SizedBox(height: 24),
          SectionHeader(
            title: 'Upcoming Releases',
            subtitle: 'Releasing soon on the storefront',
            actionLabel: 'See all',
            onAction: () => _triggerBrowse(
              context,
              filter: const SearchRequest(
                sortBy: SearchSortBy.upcoming,
                sortDir: SearchSortDir.asc,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildUpcomingSection(context, upcomingQuery, country),
          ),

          // Browse by Genre
          const SizedBox(height: 24),
          SectionHeader(
            title: 'Browse by Genre',
            actionLabel: 'See all',
            onAction: genresQuery.data != null && genresQuery.data!.isNotEmpty
                ? () => _openAllGenres(context, genresQuery.data!)
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          const SizedBox(height: 12),
          _buildGenresSection(context, genresQuery),
        ],
      ),
    );
  }

  Widget _buildStatsStrip(UseQueryResult<HomepageStats, Object> query) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return Shimmer(
        child: Container(
          height: 112,
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
        ),
      );
    }

    if (query.isError && query.data == null) {
      return _SectionRetryBanner(
        message: 'Could not load catalog telemetry.',
        onRetry: query.refetch,
      );
    }

    final stats = query.data;
    if (stats == null) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _TelemetryCell(
                  label: 'Offers tracked',
                  value: _intFormat.format(stats.offers),
                ),
              ),
              Container(width: 1, height: 54, color: AppColors.borderSubtle),
              Expanded(
                child: _TelemetryCell(
                  label: 'Price drops (72h)',
                  value: _intFormat.format(stats.trackedPriceChanges),
                  valueColor: AppColors.primaryLight,
                ),
              ),
            ],
          ),
          Divider(height: 1, color: AppColors.borderSubtle),
          Row(
            children: [
              Expanded(
                child: _TelemetryCell(
                  label: 'Active discounts',
                  value: _intFormat.format(stats.activeDiscounts),
                ),
              ),
              Container(width: 1, height: 54, color: AppColors.borderSubtle),
              Expanded(
                child: _TelemetryCell(
                  label: 'Giveaways',
                  value: _intFormat.format(stats.giveaways),
                  valueColor: AppColors.emeraldLight,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFreeGamesSection(
    BuildContext context,
    UseQueryResult<List<FreeGame>, Object> query,
    String country,
  ) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return SizedBox(
        height: 214,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 3,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, _) => const SkeletonPosterCard(width: 152),
        ),
      );
    }

    if (query.isError && query.data == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _SectionRetryBanner(
          message: 'Could not load current free games.',
          onRetry: query.refetch,
        ),
      );
    }

    final games = query.data ?? const <FreeGame>[];
    if (games.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Text(
            'No active free games right now. Check the Freebies tab for upcoming giveaways.',
            style: AppTypography.body(13, color: AppColors.mutedForeground),
          ),
        ),
      );
    }

    return SizedBox(
      height: 224,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: games.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final game = games[index];
          final imageUrl = OfferPosterCard.selectPortraitImage(game.keyImages);
          return _DashboardFreebieCard(
            game: game,
            imageUrl: imageUrl,
            onTap: () => _openOfferDetail(
              context,
              offerId: game.id,
              country: country,
              title: game.title,
              imageUrl: imageUrl,
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeaturedDiscountsSection(
    BuildContext context,
    UseQueryResult<List<Offer>, Object> query,
    String country,
  ) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return SizedBox(
        height: 204,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 3,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, _) => Shimmer(
            child: SkeletonBox(
              width: 248,
              height: 204,
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            ),
          ),
        ),
      );
    }

    if (query.isError && query.data == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _SectionRetryBanner(
          message: 'Could not load featured discounts.',
          onRetry: query.refetch,
        ),
      );
    }

    final offers = query.data ?? const <Offer>[];
    if (offers.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 210,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: offers.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final offer = offers[index];
          final imageUrl = OfferListTile.selectWideImage(offer.keyImages);
          return _FeaturedDiscountCard(
            offer: offer,
            imageUrl: imageUrl,
            onTap: () => _openOfferDetail(
              context,
              offerId: offer.id,
              country: country,
              title: offer.title,
              imageUrl: OfferPosterCard.selectPortraitImage(offer.keyImages),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopSellersSection(
    BuildContext context,
    UseQueryResult<List<Offer>, Object> query,
    String country,
  ) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return _RankedListSkeleton(count: 6);
    }

    if (query.isError && query.data == null) {
      return _SectionRetryBanner(
        message: 'Could not load top sellers.',
        onRetry: query.refetch,
      );
    }

    final offers = query.data ?? const <Offer>[];
    if (offers.isEmpty) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < offers.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.borderSubtle),
            _TopSellerRow(
              rank: i + 1,
              offer: offers[i],
              onTap: () => _openOfferDetail(
                context,
                offerId: offers[i].id,
                country: country,
                title: offers[i].title,
                imageUrl: OfferPosterCard.selectPortraitImage(
                  offers[i].keyImages,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUpcomingSection(
    BuildContext context,
    UseQueryResult<List<Offer>, Object> query,
    String country,
  ) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return _RankedListSkeleton(count: 5);
    }

    if (query.isError && query.data == null) {
      return _SectionRetryBanner(
        message: 'Could not load upcoming releases.',
        onRetry: query.refetch,
      );
    }

    final offers = query.data ?? const <Offer>[];
    if (offers.isEmpty) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < offers.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.borderSubtle),
            _UpcomingOfferRow(
              offer: offers[i],
              onTap: () => _openOfferDetail(
                context,
                offerId: offers[i].id,
                country: country,
                title: offers[i].title,
                imageUrl: OfferPosterCard.selectPortraitImage(
                  offers[i].keyImages,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGenresSection(
    BuildContext context,
    UseQueryResult<List<GenreWithOffers>, Object> query,
  ) {
    if ((query.isPending || query.isLoading) && query.data == null) {
      return SizedBox(
        height: 156,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, _) => Shimmer(
            child: SkeletonBox(
              width: 148,
              height: 156,
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            ),
          ),
        ),
      );
    }

    if (query.isError && query.data == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _SectionRetryBanner(
          message: 'Could not load genres.',
          onRetry: query.refetch,
        ),
      );
    }

    final genres = (query.data ?? const <GenreWithOffers>[]).take(8).toList();
    if (genres.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 156,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: genres.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final genre = genres[index];
          return SizedBox(
            width: 148,
            child: GenreCard(
              genreWithOffers: genre,
              onTap: () => _openGenre(context, genre.genre),
            ),
          );
        },
      ),
    );
  }
}

class _SearchTriggerBar extends StatelessWidget {
  final VoidCallback onTap;

  const _SearchTriggerBar({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Search games, DLCs, bundles',
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.primary.withValues(alpha: 0.14),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppColors.radiusPill),
              border: Border.all(color: AppColors.borderHairline, width: 1),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Search games, DLCs, bundles...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      14,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ),
                const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: AppColors.mutedForeground,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickFilterChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickFilterChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusPill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: AppColors.primary.withValues(alpha: 0.14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14.5, color: AppColors.primaryLight),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTypography.body(
                  12.5,
                  weight: FontWeight.w600,
                  color: AppColors.foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _TelemetryCell({
    required this.label,
    required this.value,
    this.valueColor = AppColors.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: AppTypography.display(
              19,
              weight: FontWeight.w700,
              color: valueColor,
            ).copyWith(fontFeatures: AppTypography.tabular),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body(11.5, color: AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }
}

class _WatchlistSaleAlertBanner extends StatelessWidget {
  final int count;
  final VoidCallback? onTap;

  const _WatchlistSaleAlertBanner({required this.count, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.local_offer_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$count followed ${count == 1 ? 'game is' : 'games are'} on sale right now',
                  style: AppTypography.body(
                    13,
                    weight: FontWeight.w600,
                    color: AppColors.foreground,
                    tabularFigures: true,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardFreebieCard extends StatelessWidget {
  final FreeGame game;
  final String? imageUrl;
  final VoidCallback onTap;

  const _DashboardFreebieCard({
    required this.game,
    required this.imageUrl,
    required this.onTap,
  });

  String _formatCountdown(DateTime? endDate) {
    if (endDate == null) return 'Free now';
    final diff = endDate.difference(DateTime.now());
    if (diff.isNegative) return 'Ending soon';
    if (diff.inDays > 0) return '${diff.inDays}d ${diff.inHours % 24}h left';
    if (diff.inHours > 0) {
      return '${diff.inHours}h ${diff.inMinutes % 60}m left';
    }
    return '${diff.inMinutes}m left';
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 158,
      child: Material(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.emerald.withValues(alpha: 0.14),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.emerald.withValues(alpha: 0.35),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null && imageUrl!.isNotEmpty)
                    ProgressiveImage(
                      imageUrl: imageUrl!,
                      fit: BoxFit.cover,
                      placeholderWidth: 20,
                      finalWidth: 380,
                    )
                  else
                    Container(
                      color: AppColors.muted,
                      child: const Center(
                        child: Icon(
                          Icons.card_giftcard_rounded,
                          size: 32,
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.42, 0.72, 1.0],
                        colors: [
                          Color(0x3313151B),
                          Colors.transparent,
                          Color(0xC013151B),
                          AppColors.background,
                        ],
                      ),
                    ),
                  ),
                  const Positioned(
                    top: 8,
                    left: 8,
                    child: FreePill(label: 'FREE', compact: true),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          game.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.display(
                            13.5,
                            weight: FontWeight.w600,
                            color: AppColors.foreground,
                            height: 1.22,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            const Icon(
                              Icons.timer_outlined,
                              size: 12,
                              color: AppColors.emeraldLight,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _formatCountdown(game.giveaway?.endDate),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.body(
                                  11,
                                  weight: FontWeight.w600,
                                  color: AppColors.emeraldLight,
                                  tabularFigures: true,
                                ),
                              ),
                            ),
                          ],
                        ),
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
  }
}

class _FeaturedDiscountCard extends StatelessWidget {
  final Offer offer;
  final String? imageUrl;
  final VoidCallback onTap;

  const _FeaturedDiscountCard({
    required this.offer,
    required this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final totalPrice = offer.price?.totalPrice;
    final discountPercent = totalPrice?.discountPercent ?? 0;

    return SizedBox(
      width: 248,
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
              border: Border.all(color: AppColors.borderHairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 16:9 Artwork with bottom-right DiscountPill
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (imageUrl != null && imageUrl!.isNotEmpty)
                        ProgressiveImage(
                          imageUrl: imageUrl!,
                          fit: BoxFit.cover,
                          placeholderWidth: 20,
                          finalWidth: 500,
                        )
                      else
                        Container(
                          color: AppColors.muted,
                          child: const Center(
                            child: Icon(
                              Icons.videogame_asset_rounded,
                              color: AppColors.mutedForeground,
                              size: 28,
                            ),
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.55, 1.0],
                            colors: [Colors.transparent, Color(0xCC13151B)],
                          ),
                        ),
                      ),
                      if (discountPercent > 0)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: DiscountPill(discountPercent, compact: true),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        offer.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display(
                          13.5,
                          weight: FontWeight.w600,
                          color: AppColors.foreground,
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (totalPrice != null)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: PriceDisplay(
                            currentPrice: totalPrice.discountPrice,
                            originalPrice: totalPrice.originalPrice,
                            currencyCode: totalPrice.currencyCode,
                            compact: true,
                            showDiscountPill: false,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopSellerRow extends StatelessWidget {
  final int rank;
  final Offer offer;
  final VoidCallback onTap;

  const _TopSellerRow({
    required this.rank,
    required this.offer,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final posterUrl = OfferPosterCard.selectPortraitImage(offer.keyImages);
    final totalPrice = offer.price?.totalPrice;

    return InkWell(
      onTap: onTap,
      splashColor: AppColors.primary.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '#$rank',
                style: AppTypography.display(
                  14,
                  weight: FontWeight.w700,
                  color: rank == 1
                      ? AppColors.primary
                      : AppColors.mutedForeground,
                ).copyWith(fontFeatures: AppTypography.tabular),
              ),
            ),
            const SizedBox(width: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                width: 36,
                height: 48,
                child: posterUrl != null && posterUrl.isNotEmpty
                    ? ProgressiveImage(
                        imageUrl: posterUrl,
                        fit: BoxFit.cover,
                        placeholderWidth: 16,
                        finalWidth: 120,
                      )
                    : Container(
                        color: AppColors.muted,
                        child: const Icon(
                          Icons.videogame_asset_rounded,
                          size: 16,
                          color: AppColors.mutedForeground,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    offer.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.display(
                      13.5,
                      weight: FontWeight.w600,
                      color: AppColors.foreground,
                    ),
                  ),
                  if (offer.seller != null &&
                      offer.seller!.name.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      offer.seller!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        11.5,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (totalPrice != null) ...[
              const SizedBox(width: 10),
              PriceDisplay(
                currentPrice: totalPrice.discountPrice,
                originalPrice: totalPrice.originalPrice,
                currencyCode: totalPrice.currencyCode,
                compact: true,
                showDiscountPill: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpcomingOfferRow extends StatelessWidget {
  final Offer offer;
  final VoidCallback onTap;

  const _UpcomingOfferRow({required this.offer, required this.onTap});

  String _formatReleaseDate(DateTime? date) {
    if (date == null) return 'TBA';
    // Treat far-future placeholder years (e.g. 2099) as TBA
    if (date.year >= 2090) return 'TBA';
    return DateFormat('MMM d, y').format(date.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final posterUrl = OfferPosterCard.selectPortraitImage(offer.keyImages);
    final releaseDate = offer.releaseDate ?? offer.pcReleaseDate;

    return InkWell(
      onTap: onTap,
      splashColor: AppColors.primary.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                width: 36,
                height: 48,
                child: posterUrl != null && posterUrl.isNotEmpty
                    ? ProgressiveImage(
                        imageUrl: posterUrl,
                        fit: BoxFit.cover,
                        placeholderWidth: 16,
                        finalWidth: 120,
                      )
                    : Container(
                        color: AppColors.muted,
                        child: const Icon(
                          Icons.videogame_asset_rounded,
                          size: 16,
                          color: AppColors.mutedForeground,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    offer.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.display(
                      13.5,
                      weight: FontWeight.w600,
                      color: AppColors.foreground,
                    ),
                  ),
                  if (offer.seller != null &&
                      offer.seller!.name.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      offer.seller!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        11.5,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.muted,
                borderRadius: BorderRadius.circular(AppColors.radiusSm),
                border: Border.all(color: AppColors.borderHairline),
              ),
              child: Text(
                _formatReleaseDate(releaseDate),
                style: AppTypography.body(
                  11,
                  weight: FontWeight.w600,
                  color: AppColors.mutedForeground,
                  tabularFigures: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankedListSkeleton extends StatelessWidget {
  final int count;

  const _RankedListSkeleton({required this.count});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardTranslucent,
          borderRadius: BorderRadius.circular(AppColors.radiusMedium),
          border: Border.all(color: AppColors.borderHairline),
        ),
        child: Column(
          children: List.generate(
            count,
            (index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  SkeletonBox(
                    width: 36,
                    height: 48,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(
                          width: 160,
                          height: 14,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        const SizedBox(height: 6),
                        SkeletonBox(
                          width: 90,
                          height: 11,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ],
                    ),
                  ),
                  SkeletonBox(
                    width: 54,
                    height: 16,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionRetryBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _SectionRetryBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 17,
            color: AppColors.mutedForeground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.body(12.5, color: AppColors.mutedForeground),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

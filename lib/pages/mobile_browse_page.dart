import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluquery/fluquery.dart';
import 'package:intl/intl.dart';

import '../hooks/use_handled_infinite_query.dart';
import '../models/followed_game.dart';
import '../services/analytics_service.dart';
import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/browse_prefetch_cache.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../utils/currency_utils.dart';
import '../widgets/offer_list_tile.dart';
import '../widgets/offer_poster_card.dart';
import '../widgets/skeleton_loading.dart';
import 'mobile_offer_detail_page.dart';

const List<SearchSortBy> _supportedV1Sorts = [
  SearchSortBy.lastModifiedDate,
  SearchSortBy.releaseDate,
  SearchSortBy.discountPercent,
  SearchSortBy.price,
  SearchSortBy.priceUpdatedAt,
  SearchSortBy.upcoming,
  SearchSortBy.creationDate,
  SearchSortBy.giveawayDate,
];

const List<SearchOfferType> _browseOfferTypes = [
  SearchOfferType.baseGame,
  SearchOfferType.dlc,
  SearchOfferType.addon,
  SearchOfferType.bundle,
  SearchOfferType.edition,
  SearchOfferType.demo,
  SearchOfferType.season,
  SearchOfferType.pass,
  SearchOfferType.subscription,
  SearchOfferType.digitalExtra,
];

const Map<String, String> _knownTagLabels = {'19847': 'Has Achievements'};

const Map<String, String> _countryToCurrency = {
  'US': 'USD',
  'GB': 'GBP',
  'CA': 'CAD',
  'AU': 'AUD',
  'NZ': 'NZD',
  'JP': 'JPY',
  'KR': 'KRW',
  'CN': 'CNY',
  'HK': 'HKD',
  'TW': 'TWD',
  'SG': 'SGD',
  'IN': 'INR',
  'ID': 'IDR',
  'MY': 'MYR',
  'PH': 'PHP',
  'TH': 'THB',
  'VN': 'VND',
  'BR': 'BRL',
  'MX': 'MXN',
  'AR': 'ARS',
  'CL': 'CLP',
  'CO': 'COP',
  'TR': 'TRY',
  'UA': 'UAH',
  'PL': 'PLN',
  'CZ': 'CZK',
  'HU': 'HUF',
  'RO': 'RON',
  'SE': 'SEK',
  'NO': 'NOK',
  'DK': 'DKK',
  'CH': 'CHF',
  'ZA': 'ZAR',
  'SA': 'SAR',
  'AE': 'AED',
  'IL': 'ILS',
  'AT': 'EUR',
  'BE': 'EUR',
  'CY': 'EUR',
  'DE': 'EUR',
  'EE': 'EUR',
  'ES': 'EUR',
  'FI': 'EUR',
  'FR': 'EUR',
  'GR': 'EUR',
  'HR': 'EUR',
  'IE': 'EUR',
  'IT': 'EUR',
  'LT': 'EUR',
  'LU': 'EUR',
  'LV': 'EUR',
  'MT': 'EUR',
  'NL': 'EUR',
  'PT': 'EUR',
  'SI': 'EUR',
  'SK': 'EUR',
};

const Set<String> _zeroDecimalCurrencies = {'JPY', 'KRW'};

String _currencyCodeForCountry(String countryCode) {
  return _countryToCurrency[countryCode.toUpperCase()] ?? 'USD';
}

String _currencySymbolForCode(String currencyCode) {
  try {
    return NumberFormat.simpleCurrency(
      name: currencyCode.toUpperCase(),
    ).currencySymbol;
  } catch (_) {
    return currencyCode.toUpperCase();
  }
}

/// Catalog search & filter page powered by `GET /v1/search` with cursor
/// pagination, grid/list layout toggle, and removable filter pills.
class MobileBrowsePage extends HookWidget {
  final FollowService followService;
  final PushService? pushService;
  final ApiService apiService;
  final String? initialGenreId;
  final String? initialGenreName;
  final SearchRequest? initialFilter;
  final bool showBackButton;

  const MobileBrowsePage({
    super.key,
    required this.followService,
    this.pushService,
    required this.apiService,
    this.initialGenreId,
    this.initialGenreName,
    this.initialFilter,
    this.showBackButton = false,
  });

  static SearchSortBy _resolveInitialSort(SearchRequest? filter) {
    final candidate = filter?.sortBy;
    if (candidate != null &&
        candidate.isSupportedInV1 &&
        _supportedV1Sorts.contains(candidate)) {
      return candidate;
    }
    return SearchSortBy.lastModifiedDate;
  }

  static String? _resolveInitialTagId(String? genreId, SearchRequest? filter) {
    if (genreId != null && genreId.isNotEmpty) return genreId;
    if (filter?.tags != null && filter!.tags!.isNotEmpty) {
      return filter.tags!.first;
    }
    return null;
  }

  static String? _resolveInitialTagName(
    String? genreId,
    String? genreName,
    SearchRequest? filter,
  ) {
    if (genreName != null && genreName.isNotEmpty) return genreName;
    final tagId = _resolveInitialTagId(genreId, filter);
    if (tagId != null) {
      return _knownTagLabels[tagId] ?? 'Tag $tagId';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final country = AppSettingsScope.countryOf(context);
    final currencyCode = useState(_currencyCodeForCountry(country));

    // Fetch exact currency code from `/region` whenever country changes
    useEffect(() {
      var cancelled = false;
      currencyCode.value = _currencyCodeForCountry(country);
      apiService
          .getRegion(country)
          .then((region) {
            if (!cancelled && region.currencyCode.isNotEmpty) {
              currencyCode.value = region.currencyCode.toUpperCase();
            }
          })
          .catchError((_) {});
      return () {
        cancelled = true;
      };
    }, [country, apiService]);

    final searchController = useTextEditingController(
      text: initialFilter?.title ?? '',
    );
    final searchFocus = useFocusNode();
    final scrollController = useScrollController();

    // Filter state
    final offerType = useState<SearchOfferType?>(initialFilter?.offerType);
    final sortBy = useState<SearchSortBy>(_resolveInitialSort(initialFilter));
    final sortDir = useState<SearchSortDir>(
      initialFilter?.sortDir ?? SearchSortDir.desc,
    );
    final onSale = useState<bool>(initialFilter?.onSale == true);
    final priceRange = useState<PriceRange?>(initialFilter?.price);
    final excludeBlockchain = useState<bool>(
      initialFilter?.excludeBlockchain == true,
    );
    final pastGiveaways = useState<bool>(initialFilter?.pastGiveaways == true);
    final isLowestPriceEver = useState<bool>(
      initialFilter?.isLowestPriceEver == true,
    );
    final selectedGenreId = useState<String?>(
      _resolveInitialTagId(initialGenreId, initialFilter),
    );
    final selectedGenreName = useState<String?>(
      _resolveInitialTagName(initialGenreId, initialGenreName, initialFilter),
    );

    // View mode: true = 2-column poster grid, false = compact list
    final isGridView = useState<bool>(true);

    // Sync state if parent updates initialFilter / initialGenreId while tab stays alive
    final didInitRef = useRef(false);
    useEffect(() {
      if (!didInitRef.value) {
        didInitRef.value = true;
        return null;
      }
      if (initialFilter != null || initialGenreId != null) {
        searchController.text = initialFilter?.title ?? '';
        offerType.value = initialFilter?.offerType;
        sortBy.value = _resolveInitialSort(initialFilter);
        sortDir.value = initialFilter?.sortDir ?? SearchSortDir.desc;
        onSale.value = initialFilter?.onSale == true;
        priceRange.value = initialFilter?.price;
        excludeBlockchain.value = initialFilter?.excludeBlockchain == true;
        pastGiveaways.value = initialFilter?.pastGiveaways == true;
        isLowestPriceEver.value = initialFilter?.isLowestPriceEver == true;
        selectedGenreId.value = _resolveInitialTagId(
          initialGenreId,
          initialFilter,
        );
        selectedGenreName.value = _resolveInitialTagName(
          initialGenreId,
          initialGenreName,
          initialFilter,
        );
      }
      return null;
    }, [initialFilter, initialGenreId, initialGenreName]);

    // Debounced search query
    final searchText = useState<String>(searchController.text);
    final debouncedSearch = useDebounced(
      searchText.value,
      const Duration(milliseconds: 350),
    );

    useEffect(() {
      void listener() {
        searchText.value = searchController.text;
      }

      searchController.addListener(listener);
      return () => searchController.removeListener(listener);
    }, [searchController]);

    final normalizedSearch = (debouncedSearch?.trim().isEmpty ?? true)
        ? null
        : debouncedSearch!.trim();

    // Log search analytics
    useEffect(() {
      if (normalizedSearch != null) {
        AnalyticsService().logSearch(
          searchTerm: normalizedSearch,
          category: offerType.value?.value,
        );
      }
      return null;
    }, [normalizedSearch, offerType.value]);

    final queryKey = useMemoized(
      () => [
        'browse-v1',
        country,
        normalizedSearch,
        offerType.value?.value,
        sortBy.value.value,
        sortDir.value.value,
        onSale.value,
        priceRange.value?.min,
        priceRange.value?.max,
        excludeBlockchain.value,
        pastGiveaways.value,
        isLowestPriceEver.value,
        selectedGenreId.value,
      ],
      [
        country,
        normalizedSearch,
        offerType.value,
        sortBy.value,
        sortDir.value,
        onSale.value,
        priceRange.value?.min,
        priceRange.value?.max,
        excludeBlockchain.value,
        pastGiveaways.value,
        isLowestPriceEver.value,
        selectedGenreId.value,
      ],
    );

    final searchQuery =
        useHandledInfiniteQuery<SearchResponse, Object, String?>(
          queryKey: queryKey,
          initialPageParam: null,
          queryFn: (ctx) async {
            final cursor = ctx.pageParam as String?;

            final isDefaultFirstPage =
                cursor == null &&
                normalizedSearch == null &&
                offerType.value == null &&
                sortBy.value == SearchSortBy.lastModifiedDate &&
                sortDir.value == SearchSortDir.desc &&
                !onSale.value &&
                priceRange.value == null &&
                !excludeBlockchain.value &&
                !pastGiveaways.value &&
                !isLowestPriceEver.value &&
                selectedGenreId.value == null;

            if (isDefaultFirstPage) {
              final prefetched = BrowsePrefetchCache.instance.consumeData(
                country: country,
              );
              if (prefetched != null) {
                return prefetched;
              }
            }

            final baseRequest = SearchRequest(
              title: normalizedSearch,
              offerType: offerType.value,
              sortBy: sortBy.value,
              sortDir: sortDir.value,
              onSale: onSale.value ? true : null,
              price: priceRange.value,
              excludeBlockchain: excludeBlockchain.value ? true : null,
              pastGiveaways: pastGiveaways.value ? true : null,
              isLowestPriceEver: isLowestPriceEver.value ? true : null,
              tags: selectedGenreId.value != null
                  ? [selectedGenreId.value!]
                  : null,
              limit: 20,
            );

            final request = cursor != null && cursor.isNotEmpty
                ? baseRequest.copyWith(cursor: cursor)
                : baseRequest;

            try {
              return await apiService.search(
                request,
                country: country,
                fields: 'card',
              );
            } on ApiException catch (e) {
              if (e.message.contains('Request cancelled')) {
                return SearchResponse(offers: const [], total: 0, limit: 20);
              }
              rethrow;
            }
          },
          getNextPageParam: (lastPage, allPages, lastPageParam, allPageParams) {
            if (lastPage.hasMore &&
                lastPage.nextCursor != null &&
                lastPage.nextCursor!.isNotEmpty) {
              return lastPage.nextCursor;
            }
            return null;
          },
          staleTime: StaleTime(const Duration(minutes: 5)),
        );

    // Infinite scroll trigger
    useEffect(() {
      void onScroll() {
        if (!scrollController.hasClients) return;
        if (scrollController.position.pixels >=
                scrollController.position.maxScrollExtent - 320 &&
            searchQuery.hasNextPage &&
            !searchQuery.isFetchingNextPage) {
          searchQuery.fetchNextPage();
        }
      }

      scrollController.addListener(onScroll);
      return () => scrollController.removeListener(onScroll);
    }, [scrollController, searchQuery]);

    // Deduplicated flat list of offers across cursor pages
    final allOffers = useMemoized(() {
      final seen = <String>{};
      final result = <Offer>[];
      for (final page in searchQuery.pages) {
        for (final offer in page.offers) {
          if (seen.add(offer.id)) {
            result.add(offer);
          }
        }
      }
      return result;
    }, [searchQuery.pages]);

    final totalResults = searchQuery.pages.isNotEmpty
        ? searchQuery.pages.first.total
        : 0;

    int activeFilterCount() {
      var count = 0;
      if (offerType.value != null) count++;
      if (onSale.value) count++;
      if (priceRange.value != null) count++;
      if (pastGiveaways.value) count++;
      if (isLowestPriceEver.value) count++;
      if (excludeBlockchain.value) count++;
      if (selectedGenreId.value != null) count++;
      return count;
    }

    void resetAllFilters() {
      searchController.clear();
      searchFocus.unfocus();
      offerType.value = null;
      sortBy.value = SearchSortBy.lastModifiedDate;
      sortDir.value = SearchSortDir.desc;
      onSale.value = false;
      priceRange.value = null;
      excludeBlockchain.value = false;
      pastGiveaways.value = false;
      isLowestPriceEver.value = false;
      selectedGenreId.value = null;
      selectedGenreName.value = null;
    }

    void openSortSheet() {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => _SortBottomSheet(
          currentSortBy: sortBy.value,
          currentSortDir: sortDir.value,
          onSelected: (nextSort, nextDir) {
            sortBy.value = nextSort;
            sortDir.value = nextDir;
          },
        ),
      );
    }

    void openFiltersSheet() {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetContext) => _FiltersBottomSheet(
          currencyCode: currencyCode.value,
          offerType: offerType.value,
          onSale: onSale.value,
          isLowestPriceEver: isLowestPriceEver.value,
          pastGiveaways: pastGiveaways.value,
          excludeBlockchain: excludeBlockchain.value,
          priceRange: priceRange.value,
          onApply:
              ({
                required SearchOfferType? offerTypeValue,
                required bool onSaleValue,
                required bool lowestPriceEverValue,
                required bool pastGiveawaysValue,
                required bool excludeBlockchainValue,
                required PriceRange? priceRangeValue,
              }) {
                offerType.value = offerTypeValue;
                onSale.value = onSaleValue;
                isLowestPriceEver.value = lowestPriceEverValue;
                pastGiveaways.value = pastGiveawaysValue;
                excludeBlockchain.value = excludeBlockchainValue;
                priceRange.value = priceRangeValue;
              },
        ),
      );
    }

    Future<void> toggleFollow(Offer offer) async {
      final isFollowed = followService.isFollowing(offer.id);
      if (isFollowed) {
        await followService.unfollowGame(offer.id);
        AnalyticsService().logFollowGame(
          gameId: offer.id,
          gameName: offer.title,
          followed: false,
        );
      } else {
        await followService.followGame(
          FollowedGame(
            offerId: offer.id,
            title: offer.title,
            namespace: offer.namespace,
            thumbnailUrl: OfferPosterCard.selectPortraitImage(offer.keyImages),
            followedAt: DateTime.now(),
          ),
        );
        AnalyticsService().logFollowGame(
          gameId: offer.id,
          gameName: offer.title,
          followed: true,
        );
      }
    }

    void openOfferDetail(Offer offer) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MobileOfferDetailPage(
            offerId: offer.id,
            initialTitle: offer.title,
            initialImageUrl: OfferPosterCard.selectPortraitImage(
              offer.keyImages,
            ),
            country: country,
            followService: followService,
            pushService: pushService,
            apiService: apiService,
          ),
        ),
      );
    }

    final filterCount = activeFilterCount();
    final hasAnyActivePills = filterCount > 0;
    final bottomInset = showBackButton ? 28.0 : 96.0;

    final bodyContent = Column(
      children: [
        // Search bar + toolbar
        Padding(
          padding: EdgeInsets.fromLTRB(16, showBackButton ? 10 : 14, 16, 10),
          child: Column(
            children: [
              TextField(
                controller: searchController,
                focusNode: searchFocus,
                textInputAction: TextInputAction.search,
                style: AppTypography.body(14.5, color: AppColors.foreground),
                decoration: InputDecoration(
                  hintText: 'Search games, DLCs, bundles...',
                  prefixIcon:
                      (searchQuery.isPending || searchQuery.isLoading) &&
                          allOffers.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(13),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      : const Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: AppColors.mutedForeground,
                        ),
                  suffixIcon: searchText.value.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.mutedForeground,
                          ),
                          onPressed: () {
                            searchController.clear();
                            searchFocus.unfocus();
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),

              // Sort + Filters + Grid/List toggle
              Row(
                children: [
                  Expanded(
                    child: _ToolbarButton(
                      icon: sortDir.value == SearchSortDir.asc
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded,
                      label: sortBy.value.displayName,
                      onTap: openSortSheet,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ToolbarButton(
                    icon: Icons.tune_rounded,
                    label: 'Filters',
                    highlighted: filterCount > 0,
                    badgeCount: filterCount,
                    onTap: openFiltersSheet,
                  ),
                  const SizedBox(width: 8),
                  _ViewModeToggle(
                    isGrid: isGridView.value,
                    onChanged: (grid) => isGridView.value = grid,
                  ),
                ],
              ),
            ],
          ),
        ),

        // Active filter pills
        if (hasAnyActivePills)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                if (selectedGenreId.value != null)
                  _QuickPill(
                    label: selectedGenreName.value ?? 'Genre',
                    icon: Icons.category_rounded,
                    onRemove: () {
                      selectedGenreId.value = null;
                      selectedGenreName.value = null;
                    },
                  ),
                if (onSale.value)
                  _QuickPill(
                    label: 'On Sale',
                    icon: Icons.local_offer_rounded,
                    onRemove: () => onSale.value = false,
                  ),
                if (isLowestPriceEver.value)
                  _QuickPill(
                    label: 'Historical Low',
                    icon: Icons.trending_down_rounded,
                    onRemove: () => isLowestPriceEver.value = false,
                  ),
                if (pastGiveaways.value)
                  _QuickPill(
                    label: 'Past Giveaways',
                    icon: Icons.card_giftcard_rounded,
                    onRemove: () => pastGiveaways.value = false,
                  ),
                if (offerType.value != null)
                  _QuickPill(
                    label: offerType.value!.displayName,
                    icon: Icons.layers_outlined,
                    onRemove: () => offerType.value = null,
                  ),
                if (priceRange.value != null)
                  _QuickPill(
                    label: _formatPriceRangePill(
                      priceRange.value!,
                      currencyCode.value,
                    ),
                    icon: Icons.payments_outlined,
                    onRemove: () => priceRange.value = null,
                  ),
                if (excludeBlockchain.value)
                  _QuickPill(
                    label: 'No Blockchain',
                    icon: Icons.block_rounded,
                    onRemove: () => excludeBlockchain.value = false,
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: TextButton(
                    onPressed: resetAllFilters,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Clear all',
                      style: AppTypography.body(
                        12,
                        weight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Results count strip
        if (totalResults > 0 || searchQuery.isFetching && allOffers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(
              children: [
                Text(
                  totalResults >= 10000
                      ? '10,000+ results'
                      : '${NumberFormat('#,##0').format(totalResults)} results',
                  style: AppTypography.body(
                    12,
                    weight: FontWeight.w500,
                    color: AppColors.mutedForeground,
                    tabularFigures: true,
                  ),
                ),
                const Spacer(),
                if (searchQuery.isFetching && allOffers.isNotEmpty)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: AppColors.primary,
                    ),
                  ),
              ],
            ),
          ),

        // Main results viewport
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => searchQuery.refetch(),
            color: AppColors.primary,
            backgroundColor: AppColors.popover,
            child: _buildResultsViewport(
              context: context,
              query: searchQuery,
              offers: allOffers,
              isGrid: isGridView.value,
              scrollController: scrollController,
              bottomInset: bottomInset,
              hasFilters: hasAnyActivePills || normalizedSearch != null,
              onResetFilters: resetAllFilters,
              onToggleFollow: toggleFollow,
              onOpenOffer: openOfferDetail,
            ),
          ),
        ),
      ],
    );

    if (showBackButton) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(selectedGenreName.value ?? 'Browse'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: EgdataAmbientCanvas(
          child: SafeArea(top: false, child: bodyContent),
        ),
      );
    }

    return bodyContent;
  }

  String _formatPriceRangePill(PriceRange range, String currencyCode) {
    final minStr = range.min != null
        ? CurrencyUtils.formatPrice(range.min!, currencyCode)
        : null;
    final maxStr = range.max != null
        ? CurrencyUtils.formatPrice(range.max!, currencyCode)
        : null;
    if (minStr != null && maxStr != null) return '$minStr – $maxStr';
    if (minStr != null) return 'From $minStr';
    if (maxStr != null) return 'Up to $maxStr';
    return 'Price';
  }

  Widget _buildResultsViewport({
    required BuildContext context,
    required UseInfiniteQueryResult<SearchResponse, Object, String?> query,
    required List<Offer> offers,
    required bool isGrid,
    required ScrollController scrollController,
    required double bottomInset,
    required bool hasFilters,
    required VoidCallback onResetFilters,
    required Future<void> Function(Offer offer) onToggleFollow,
    required void Function(Offer offer) onOpenOffer,
  }) {
    // Initial loading skeleton
    if ((query.isPending || query.isLoading) && offers.isEmpty) {
      if (isGrid) {
        return GridView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 6, 16, bottomInset),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 0.68,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: 6,
          itemBuilder: (_, _) => const SkeletonPosterCard(),
        );
      }
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 6, 16, bottomInset),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const SkeletonListTile(),
      );
    }

    // Error state with retry
    if (query.isError && offers.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, 60, 24, bottomInset),
        children: [
          Column(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 48,
                color: AppColors.destructive,
              ),
              const SizedBox(height: 14),
              Text(
                'Unable to load catalog',
                style: AppTypography.display(
                  17,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                query.error.toString(),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body(13, color: AppColors.mutedForeground),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => query.refetch(),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ],
      );
    }

    // Empty state with reset
    if (offers.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, 60, 24, bottomInset),
        children: [
          Column(
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 52,
                color: AppColors.mutedForeground.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 14),
              Text(
                'No offers found',
                style: AppTypography.display(
                  17,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Try adjusting your search query or clearing active filters.',
                textAlign: TextAlign.center,
                style: AppTypography.body(13, color: AppColors.mutedForeground),
              ),
              if (hasFilters) ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: onResetFilters,
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Reset Filters'),
                ),
              ],
            ],
          ),
        ],
      );
    }

    return ListenableBuilder(
      listenable: followService,
      builder: (context, _) {
        if (isGrid) {
          return CustomScrollView(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (query.isError)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: _InlineSearchErrorBanner(
                      onRetry: () => query.fetchNextPage(),
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  6,
                  16,
                  query.isFetchingNextPage ? 16 : bottomInset,
                ),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final offer = offers[index];
                    final isFollowed = followService.isFollowing(offer.id);
                    return OfferPosterCard.fromOffer(
                      offer,
                      isFollowed: isFollowed,
                      onToggleFollow: () => onToggleFollow(offer),
                      onTap: () => onOpenOffer(offer),
                    );
                  }, childCount: offers.length),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.68,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                ),
              ),
              if (query.isFetchingNextPage)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(0, 8, 0, bottomInset),
                    child: const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        return ListView.builder(
          controller: scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 6, 16, bottomInset),
          itemCount: offers.length + (query.isFetchingNextPage ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= offers.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              );
            }
            final offer = offers[index];
            final isFollowed = followService.isFollowing(offer.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OfferListTile.fromOffer(
                offer,
                isFollowed: isFollowed,
                onToggleFollow: () => onToggleFollow(offer),
                onTap: () => onOpenOffer(offer),
              ),
            );
          },
        );
      },
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final int badgeCount;
  final VoidCallback onTap;

  const _ToolbarButton({
    required this.icon,
    required this.label,
    this.highlighted = false,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlighted
          ? AppColors.primary.withValues(alpha: 0.14)
          : AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusSmall),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusSmall),
            border: Border.all(
              color: highlighted
                  ? AppColors.primary.withValues(alpha: 0.48)
                  : AppColors.borderHairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: highlighted
                    ? AppColors.primary
                    : AppColors.mutedForeground,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(
                    12.5,
                    weight: FontWeight.w600,
                    color: highlighted
                        ? AppColors.primaryLight
                        : AppColors.foreground,
                  ),
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: AppTypography.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: AppColors.primaryForeground,
                      tabularFigures: true,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewModeToggle extends StatelessWidget {
  final bool isGrid;
  final ValueChanged<bool> onChanged;

  const _ViewModeToggle({required this.isGrid, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewIconCell(
            icon: Icons.grid_view_rounded,
            selected: isGrid,
            tooltip: 'Grid view',
            onTap: () => onChanged(true),
          ),
          _ViewIconCell(
            icon: Icons.view_agenda_outlined,
            selected: !isGrid,
            tooltip: 'List view',
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _ViewIconCell extends StatelessWidget {
  final IconData icon;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  const _ViewIconCell({
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.radiusSm),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppColors.radiusSm),
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected ? AppColors.primary : AppColors.mutedForeground,
          ),
        ),
      ),
    );
  }
}

class _QuickPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onRemove;

  const _QuickPill({
    required this.label,
    required this.icon,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Container(
        padding: const EdgeInsets.only(left: 10, right: 6),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppColors.radiusPill),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: AppColors.primaryLight),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTypography.body(
                12,
                weight: FontWeight.w600,
                color: AppColors.primaryLight,
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onRemove,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: AppColors.primaryLight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineSearchErrorBanner extends StatelessWidget {
  final VoidCallback onRetry;

  const _InlineSearchErrorBanner({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.destructive.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(
          color: AppColors.destructive.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: AppColors.destructive,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Failed to load more results.',
              style: AppTypography.body(12.5, color: AppColors.foreground),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _SortBottomSheet extends StatefulWidget {
  final SearchSortBy currentSortBy;
  final SearchSortDir currentSortDir;
  final void Function(SearchSortBy sortBy, SearchSortDir sortDir) onSelected;

  const _SortBottomSheet({
    required this.currentSortBy,
    required this.currentSortDir,
    required this.onSelected,
  });

  @override
  State<_SortBottomSheet> createState() => _SortBottomSheetState();
}

class _SortBottomSheetState extends State<_SortBottomSheet> {
  late SearchSortBy _sortBy;
  late SearchSortDir _sortDir;

  @override
  void initState() {
    super.initState();
    _sortBy = widget.currentSortBy;
    _sortDir = widget.currentSortDir;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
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
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Text(
                    'Sort Results',
                    style: AppTypography.display(
                      17,
                      weight: FontWeight.w700,
                      color: AppColors.foreground,
                    ),
                  ),
                  const Spacer(),
                  SegmentedButton<SearchSortDir>(
                    segments: const [
                      ButtonSegment(
                        value: SearchSortDir.desc,
                        label: Text('Desc'),
                        icon: Icon(Icons.arrow_downward_rounded, size: 15),
                      ),
                      ButtonSegment(
                        value: SearchSortDir.asc,
                        label: Text('Asc'),
                        icon: Icon(Icons.arrow_upward_rounded, size: 15),
                      ),
                    ],
                    selected: {_sortDir},
                    onSelectionChanged: (selection) {
                      final next = selection.first;
                      setState(() => _sortDir = next);
                      widget.onSelected(_sortBy, next);
                    },
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStatePropertyAll(
                        AppTypography.body(12, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.borderHairline),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                children: _supportedV1Sorts.map((option) {
                  final selected = option == _sortBy;
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    tileColor: selected
                        ? AppColors.primary.withValues(alpha: 0.12)
                        : Colors.transparent,
                    title: Text(
                      option.displayName,
                      style: AppTypography.body(
                        14,
                        weight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? AppColors.primaryLight
                            : AppColors.foreground,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: AppColors.primary,
                          )
                        : null,
                    onTap: () {
                      final defaultDir = option == SearchSortBy.upcoming
                          ? SearchSortDir.asc
                          : _sortDir;
                      widget.onSelected(option, defaultDir);
                      Navigator.pop(context);
                    },
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FiltersBottomSheet extends StatefulWidget {
  final String currencyCode;
  final SearchOfferType? offerType;
  final bool onSale;
  final bool isLowestPriceEver;
  final bool pastGiveaways;
  final bool excludeBlockchain;
  final PriceRange? priceRange;
  final void Function({
    required SearchOfferType? offerTypeValue,
    required bool onSaleValue,
    required bool lowestPriceEverValue,
    required bool pastGiveawaysValue,
    required bool excludeBlockchainValue,
    required PriceRange? priceRangeValue,
  })
  onApply;

  const _FiltersBottomSheet({
    required this.currencyCode,
    required this.offerType,
    required this.onSale,
    required this.isLowestPriceEver,
    required this.pastGiveaways,
    required this.excludeBlockchain,
    required this.priceRange,
    required this.onApply,
  });

  @override
  State<_FiltersBottomSheet> createState() => _FiltersBottomSheetState();
}

class _FiltersBottomSheetState extends State<_FiltersBottomSheet> {
  late SearchOfferType? _offerType;
  late bool _onSale;
  late bool _isLowestPriceEver;
  late bool _pastGiveaways;
  late bool _excludeBlockchain;
  late TextEditingController _minPriceController;
  late TextEditingController _maxPriceController;

  bool get _isZeroDecimal =>
      _zeroDecimalCurrencies.contains(widget.currencyCode.toUpperCase());

  @override
  void initState() {
    super.initState();
    _offerType = widget.offerType;
    _onSale = widget.onSale;
    _isLowestPriceEver = widget.isLowestPriceEver;
    _pastGiveaways = widget.pastGiveaways;
    _excludeBlockchain = widget.excludeBlockchain;

    _minPriceController = TextEditingController(
      text: _formatMinorToInput(widget.priceRange?.min),
    );
    _maxPriceController = TextEditingController(
      text: _formatMinorToInput(widget.priceRange?.max),
    );
  }

  String _formatMinorToInput(int? minorUnits) {
    if (minorUnits == null) return '';
    if (_isZeroDecimal) return minorUnits.toString();
    final value = minorUnits / 100.0;
    return value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(2);
  }

  int? _parseInputToMinor(String text) {
    final cleaned = text.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed < 0) return null;
    return _isZeroDecimal ? parsed.round() : (parsed * 100).round();
  }

  @override
  void dispose() {
    _minPriceController.dispose();
    _maxPriceController.dispose();
    super.dispose();
  }

  void _resetSheet() {
    setState(() {
      _offerType = null;
      _onSale = false;
      _isLowestPriceEver = false;
      _pastGiveaways = false;
      _excludeBlockchain = false;
      _minPriceController.clear();
      _maxPriceController.clear();
    });
  }

  void _apply() {
    final minMinor = _parseInputToMinor(_minPriceController.text);
    final maxMinor = _parseInputToMinor(_maxPriceController.text);
    final range = (minMinor != null || maxMinor != null)
        ? PriceRange(min: minMinor, max: maxMinor)
        : null;

    widget.onApply(
      offerTypeValue: _offerType,
      onSaleValue: _onSale,
      lowestPriceEverValue: _isLowestPriceEver,
      pastGiveawaysValue: _pastGiveaways,
      excludeBlockchainValue: _excludeBlockchain,
      priceRangeValue: range,
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final currencySymbol = _currencySymbolForCode(widget.currencyCode);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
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
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
                child: Row(
                  children: [
                    Text(
                      'Filters',
                      style: AppTypography.display(
                        18,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _resetSheet,
                      child: Text(
                        'Reset',
                        style: AppTypography.body(
                          13,
                          weight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                      color: AppColors.mutedForeground,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: AppColors.borderHairline),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Quick switches
                      Text(
                        'DEALS & STATUS',
                        style: AppTypography.body(
                          11,
                          weight: FontWeight.w700,
                          color: AppColors.mutedForeground,
                        ).copyWith(letterSpacing: 0.9),
                      ),
                      const SizedBox(height: 10),
                      _FilterToggleRow(
                        icon: Icons.local_offer_rounded,
                        title: 'On Sale',
                        subtitle: 'Currently discounted offers only',
                        value: _onSale,
                        onChanged: (v) => setState(() => _onSale = v),
                      ),
                      const SizedBox(height: 8),
                      _FilterToggleRow(
                        icon: Icons.trending_down_rounded,
                        title: 'Historical Low',
                        subtitle: 'At their lowest recorded price ever',
                        value: _isLowestPriceEver,
                        onChanged: (v) =>
                            setState(() => _isLowestPriceEver = v),
                      ),
                      const SizedBox(height: 8),
                      _FilterToggleRow(
                        icon: Icons.card_giftcard_rounded,
                        title: 'Past Giveaways',
                        subtitle: 'Previously given away for free on Epic',
                        value: _pastGiveaways,
                        onChanged: (v) => setState(() => _pastGiveaways = v),
                      ),
                      const SizedBox(height: 8),
                      _FilterToggleRow(
                        icon: Icons.block_rounded,
                        title: 'Exclude Blockchain',
                        subtitle: 'Hide Web3 and NFT titles',
                        value: _excludeBlockchain,
                        onChanged: (v) =>
                            setState(() => _excludeBlockchain = v),
                      ),

                      const SizedBox(height: 20),

                      // Price range with localized currency symbol
                      Text(
                        'PRICE RANGE (${widget.currencyCode.toUpperCase()})',
                        style: AppTypography.body(
                          11,
                          weight: FontWeight.w700,
                          color: AppColors.mutedForeground,
                        ).copyWith(letterSpacing: 0.9),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _minPriceController,
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: !_isZeroDecimal,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  _isZeroDecimal
                                      ? RegExp(r'[0-9]')
                                      : RegExp(r'[0-9.,]'),
                                ),
                              ],
                              style: AppTypography.body(
                                14,
                                color: AppColors.foreground,
                                tabularFigures: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Min',
                                prefixText: '$currencySymbol ',
                                prefixStyle: AppTypography.body(
                                  14,
                                  weight: FontWeight.w600,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              '–',
                              style: TextStyle(
                                color: AppColors.mutedForeground,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _maxPriceController,
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: !_isZeroDecimal,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  _isZeroDecimal
                                      ? RegExp(r'[0-9]')
                                      : RegExp(r'[0-9.,]'),
                                ),
                              ],
                              style: AppTypography.body(
                                14,
                                color: AppColors.foreground,
                                tabularFigures: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Max',
                                prefixText: '$currencySymbol ',
                                prefixStyle: AppTypography.body(
                                  14,
                                  weight: FontWeight.w600,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Offer type chips
                      Text(
                        'OFFER TYPE',
                        style: AppTypography.body(
                          11,
                          weight: FontWeight.w700,
                          color: AppColors.mutedForeground,
                        ).copyWith(letterSpacing: 0.9),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _browseOfferTypes.map((type) {
                          final selected = _offerType == type;
                          return ChoiceChip(
                            label: Text(type.displayName),
                            selected: selected,
                            showCheckmark: false,
                            selectedColor: AppColors.primary.withValues(
                              alpha: 0.18,
                            ),
                            labelStyle: AppTypography.body(
                              12.5,
                              weight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected
                                  ? AppColors.primaryLight
                                  : AppColors.foreground,
                            ),
                            side: BorderSide(
                              color: selected
                                  ? AppColors.primary.withValues(alpha: 0.5)
                                  : AppColors.borderHairline,
                            ),
                            onSelected: (_) {
                              setState(() {
                                _offerType = selected ? null : type;
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: AppColors.borderHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _apply,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 46),
                    ),
                    child: const Text('Apply Filters'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _FilterToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: value
            ? AppColors.primary.withValues(alpha: 0.10)
            : AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(
          color: value
              ? AppColors.primary.withValues(alpha: 0.4)
              : AppColors.borderHairline,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: value ? AppColors.primary : AppColors.mutedForeground,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.body(
                    13.5,
                    weight: FontWeight.w600,
                    color: AppColors.foreground,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTypography.body(
                    11.5,
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.primaryForeground,
            activeTrackColor: AppColors.primary,
            inactiveThumbColor: AppColors.mutedForeground,
            inactiveTrackColor: AppColors.muted,
          ),
        ],
      ),
    );
  }
}

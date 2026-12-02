// Dart libraries
import 'dart:async';

// Package imports
import 'package:flutter/material.dart';
import 'package:fluquery/fluquery.dart';

// Local imports
import 'database/database_service.dart';
import 'main.dart';
import 'models/app_page.dart';
import 'models/notification_topics.dart';
import 'pages/free_games_page.dart';
import 'pages/mobile_browse_page.dart';
import 'pages/mobile_dashboard_page.dart';
import 'pages/mobile_following_page.dart';
import 'pages/mobile_offer_detail_page.dart';
import 'pages/settings_page.dart';
import 'services/analytics_service.dart';
import 'services/api_service.dart';
import 'services/app_settings_scope.dart';
import 'services/browse_prefetch_cache.dart';
import 'services/follow_service.dart';
import 'services/notification_service.dart';
import 'services/push_service.dart';
import 'services/sync_service.dart';
import 'services/widget_service.dart';
import 'shell_controller.dart';
import 'theme/app_theme.dart';
import 'utils/platform_utils.dart';
import 'widgets/egdata_bottom_nav.dart';
import 'widgets/egdata_top_bar.dart';

/// Root mobile shell for egdata.app.
///
/// Hosts the persistent [EgdataTopBar], 4-tab [IndexedStack], and bottom
/// [EgdataBottomNav] inside a single [Scaffold], so pushed detail/settings
/// routes and modal sheets cleanly overlay navigation chrome.
class AppShell extends StatefulWidget {
  final DatabaseService dbService;
  final NotificationService notificationService;
  final AppSettingsController settingsController;
  final ShellController shellController;
  final QueryClient? queryClient;
  final ApiService? apiService;

  const AppShell({
    super.key,
    required this.dbService,
    required this.notificationService,
    required this.settingsController,
    required this.shellController,
    this.queryClient,
    this.apiService,
  });

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  static const List<AppPage> _tabPages = [
    AppPage.dashboard,
    AppPage.browse,
    AppPage.freeGames,
    AppPage.following,
  ];

  late final ApiService _apiService = widget.apiService ?? ApiService();
  late final bool _ownsApiService = widget.apiService == null;
  late final PushService _pushService;
  late final FollowService _followService;
  late final SyncService _syncService;

  int _tabIndex = 0;
  String _lastCountry = 'US';
  bool _isStartupSyncing = false;

  AppPage get _currentPage => _tabPages[_tabIndex];

  @override
  void initState() {
    super.initState();
    _pushService = PushService(
      db: widget.dbService,
      notification: widget.notificationService,
    );
    _followService = FollowService(
      db: widget.dbService,
      pushService: _pushService,
    );
    _syncService = SyncService(
      db: widget.dbService,
      notification: widget.notificationService,
      api: _apiService,
    );

    _lastCountry = widget.settingsController.country;
    widget.settingsController.addListener(_onSettingsChanged);

    widget.shellController.updateFromShell(
      currentPage: _currentPage,
      currentVersion: appVersion,
      onPageSelectedFromOverlay: _handleShellPageSelected,
    );

    unawaited(_initMobileServices());
  }

  @override
  void dispose() {
    widget.settingsController.removeListener(_onSettingsChanged);
    _pushService.onNotificationOpened = null;
    widget.notificationService.onNotificationTap = null;
    _followService.dispose();
    _pushService.dispose();
    if (_ownsApiService) {
      _apiService.dispose();
    }
    super.dispose();
  }

  Future<void> _initMobileServices() async {
    try {
      await widget.dbService.migrateFromSharedPreferences();
    } catch (e) {
      debugPrint('AppShell: SharedPreferences migration failed: $e');
    }

    // Wire live notification tap handlers before init so no events are missed.
    _pushService.onNotificationOpened = _handlePushNotificationData;
    widget.notificationService.onNotificationTap =
        _handleLocalNotificationPayload;

    try {
      await _pushService.init();
    } catch (e) {
      debugPrint('AppShell: PushService init failed: $e');
    }

    try {
      await _followService.loadFollowedGames();
    } catch (e) {
      debugPrint('AppShell: Failed to load followed games: $e');
    }

    // Migrate legacy followed games to default per-offer push topic if needed.
    if (PlatformUtils.isMobile) {
      try {
        final pushState = await _pushService.getSubscriptionState();
        if (pushState.isSubscribed) {
          await _migrateFollowedGamesTopics();
        }
      } catch (e) {
        debugPrint('AppShell: Topic migration skipped: $e');
      }
    }

    // Check cold-start notification launches.
    unawaited(_checkInitialNotificationLaunch());

    // Non-blocking startup sync, browse prefetch, and home widget update.
    final country = widget.settingsController.country;
    unawaited(_performStartupSync());
    unawaited(_prefetchBrowseData(country));
    unawaited(_updateHomeWidget(country));
  }

  Future<void> _migrateFollowedGamesTopics() async {
    final followedGames = await widget.dbService.getAllFollowedGames();
    final topicsToSubscribe = <String>[];

    for (final entry in followedGames) {
      if (entry.notificationTopics.isEmpty) {
        final allTopic = OfferNotificationTopic.all.getTopicForOffer(
          entry.offerId,
        );
        entry.notificationTopics = [allTopic];
        await widget.dbService.saveFollowedGame(entry);
        topicsToSubscribe.add(allTopic);
      }
    }

    if (topicsToSubscribe.isNotEmpty) {
      await _pushService.subscribeToTopics(topics: topicsToSubscribe);
    }
  }

  Future<void> _checkInitialNotificationLaunch() async {
    try {
      final initialPushData = await _pushService.getInitialNotificationData();
      if (initialPushData != null && initialPushData.isNotEmpty) {
        _handlePushNotificationData(initialPushData);
        return;
      }

      final initialLocalPayload = await widget.notificationService
          .getInitialNotificationPayload();
      if (initialLocalPayload != null &&
          initialLocalPayload.trim().isNotEmpty) {
        _handleLocalNotificationPayload(initialLocalPayload);
      }
    } catch (e) {
      debugPrint('AppShell: Failed to process initial notification launch: $e');
    }
  }

  void _handlePushNotificationData(Map<String, dynamic> data) {
    final offerId = (data['offerId'] ?? data['offer_id']) as String?;
    final type = (data['type'] ?? data['action']) as String?;

    if (offerId != null && offerId.trim().isNotEmpty) {
      openOffer(offerId.trim());
      return;
    }

    switch (type?.trim().toLowerCase()) {
      case 'free_games':
      case 'free-games':
      case 'freebies':
        selectTab(AppPage.freeGames, popToRoot: true);
      case 'sales':
      case 'following':
        selectTab(AppPage.following, popToRoot: true);
      case 'releases':
      case 'browse':
        selectTab(AppPage.browse, popToRoot: true);
      case 'home':
      case 'dashboard':
        selectTab(AppPage.dashboard, popToRoot: true);
      default:
        break;
    }
  }

  void _handleLocalNotificationPayload(String? payload) {
    if (payload == null) return;
    final trimmed = payload.trim();
    if (trimmed.isEmpty) return;

    const offerPrefixes = ['free_game:', 'sale:', 'offer:'];
    for (final prefix in offerPrefixes) {
      if (trimmed.startsWith(prefix)) {
        final id = trimmed.substring(prefix.length).trim();
        if (id.isNotEmpty) {
          openOffer(id);
        }
        return;
      }
    }

    switch (trimmed.toLowerCase()) {
      case 'free_games':
      case 'free-games':
      case 'freebies':
        selectTab(AppPage.freeGames, popToRoot: true);
      case 'sales':
      case 'following':
        selectTab(AppPage.following, popToRoot: true);
      case 'releases':
      case 'browse':
        selectTab(AppPage.browse, popToRoot: true);
      case 'home':
      case 'dashboard':
        selectTab(AppPage.dashboard, popToRoot: true);
      default:
        openOffer(trimmed);
    }
  }

  void _onSettingsChanged() {
    final nextCountry = widget.settingsController.country;
    if (nextCountry == _lastCountry) return;
    _lastCountry = nextCountry;

    BrowsePrefetchCache.instance.clear();
    unawaited(widget.queryClient?.invalidateQueries());
    unawaited(_prefetchBrowseData(nextCountry));
    unawaited(_updateHomeWidget(nextCountry));
    unawaited(
      _syncService
          .syncFollowedGamePrices(country: nextCountry, notify: false)
          .catchError((Object e) {
            debugPrint('AppShell: Price sync after country change failed: $e');
            return <FollowedGameEntry>[];
          }),
    );
    unawaited(AnalyticsService().setUserCountry(nextCountry));
  }

  Future<void> _performStartupSync() async {
    if (_isStartupSyncing) return;
    _isStartupSyncing = true;
    try {
      final existingFreeGames = await widget.dbService.getAllFreeGames();
      final isFirstSync = existingFreeGames.isEmpty;
      await _syncService.performSync(
        widget.settingsController.settings,
        isFirstSync: isFirstSync,
        skipLocalNotifications: true,
      );
    } catch (e) {
      debugPrint('AppShell: Startup sync failed: $e');
    } finally {
      _isStartupSyncing = false;
    }
  }

  Future<void> _prefetchBrowseData(String country) async {
    try {
      const request = SearchRequest(
        sortBy: SearchSortBy.lastModifiedDate,
        sortDir: SearchSortDir.desc,
        limit: 20,
      );
      final response = await _apiService.search(request, country: country);
      BrowsePrefetchCache.instance.setData(
        country: country,
        response: response,
      );
    } catch (e) {
      debugPrint('AppShell: Browse prefetch failed: $e');
    }
  }

  Future<void> _updateHomeWidget(String country) async {
    if (!PlatformUtils.isMobile) return;
    try {
      await WidgetService(
        apiService: _apiService,
      ).updateWidget(country: country);
    } catch (e) {
      debugPrint('AppShell: Home widget update failed: $e');
    }
  }

  void _handleShellPageSelected(AppPage page) {
    selectTab(page);
  }

  /// Switches the active bottom-navigation tab (or opens [SettingsPage]).
  void selectTab(AppPage page, {bool popToRoot = false}) {
    if (!mounted) return;
    if (popToRoot) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    if (page == AppPage.settings) {
      openSettings();
      return;
    }

    final targetIndex = _tabPages.indexOf(page);
    if (targetIndex == -1) return;

    if (_tabIndex != targetIndex) {
      setState(() => _tabIndex = targetIndex);
    }
    widget.shellController.updateFromShell(currentPage: page);
  }

  /// Pushes [MobileOfferDetailPage] for [offerId] using the shared services.
  void openOffer(
    String offerId, {
    String? initialTitle,
    String? initialImageUrl,
  }) {
    final trimmed = offerId.trim();
    if (!mounted || trimmed.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MobileOfferDetailPage(
          offerId: trimmed,
          initialTitle: initialTitle,
          initialImageUrl: initialImageUrl,
          followService: _followService,
          pushService: _pushService,
          apiService: _apiService,
        ),
      ),
    );
  }

  /// Opens [SettingsPage] pushed over the root mobile shell.
  void openSettings() {
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SettingsPage(
          pushService: _pushService,
          apiService: _apiService,
          appVersion: appVersion,
        ),
      ),
    );
  }

  void _openBrowseWithFilter({String? query, SearchRequest? initialFilter}) {
    final trimmedQuery = query?.trim();
    final hasQuery = trimmedQuery != null && trimmedQuery.isNotEmpty;

    if (!hasQuery && initialFilter == null) {
      selectTab(AppPage.browse);
      return;
    }

    final effectiveFilter = (initialFilter ?? const SearchRequest()).copyWith(
      title: hasQuery ? trimmedQuery : initialFilter?.title,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MobileBrowsePage(
          followService: _followService,
          pushService: _pushService,
          apiService: _apiService,
          initialFilter: effectiveFilter,
          showBackButton: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeCountry = AppSettingsScope.countryOf(context);

    return Scaffold(
      extendBody: true,
      backgroundColor: AppColors.background,
      appBar: EgdataTopBar(
        countryCode: activeCountry,
        onLogoTap: () => selectTab(AppPage.dashboard),
        onCountryTap: () => showCountryPickerSheet(context),
        onSettingsTap: openSettings,
      ),
      body: EgdataAmbientCanvas(
        child: IndexedStack(
          index: _tabIndex,
          children: [
            MobileDashboardPage(
              followService: _followService,
              pushService: _pushService,
              apiService: _apiService,
              onOpenBrowse: () => selectTab(AppPage.browse),
              onOpenBrowseWithFilter: _openBrowseWithFilter,
              onOpenFreebies: () => selectTab(AppPage.freeGames),
              onOpenFollowing: () => selectTab(AppPage.following),
            ),
            MobileBrowsePage(
              followService: _followService,
              pushService: _pushService,
              apiService: _apiService,
            ),
            FreeGamesPage(
              db: widget.dbService,
              syncService: _syncService,
              followService: _followService,
              pushService: _pushService,
              apiService: _apiService,
            ),
            MobileFollowingPage(
              followService: _followService,
              pushService: _pushService,
              syncService: _syncService,
              apiService: _apiService,
              onBrowseCatalog: () => selectTab(AppPage.browse),
            ),
          ],
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _followService,
        builder: (context, _) {
          final onSaleCount = _followService.followedEntries
              .where((entry) => entry.isOnSale)
              .length;
          return EgdataBottomNav(
            currentPage: _currentPage,
            onPageSelected: selectTab,
            followingBadgeCount: onSaleCount > 0 ? onSaleCount : null,
          );
        },
      ),
    );
  }
}

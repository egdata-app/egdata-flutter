// Dart libraries
import 'dart:async';

// Package imports
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

// Local imports
import '../models/followed_game.dart';
import '../models/notification_topics.dart';
import '../services/analytics_service.dart';
import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../utils/country_utils.dart';
import '../utils/currency_utils.dart';
import '../utils/image_utils.dart';
import '../utils/platform_utils.dart';
import '../widgets/achievements_bottom_sheet.dart';
import '../widgets/age_rating_badge.dart';
import '../widgets/base_game_banner.dart';
import '../widgets/follow_button.dart';
import '../widgets/mobile_offer_detail_header.dart';
import '../widgets/notification_topic_selector.dart';
import '../widgets/offer_assets_card.dart';
import '../widgets/offer_changelog_card.dart';
import '../widgets/offer_giveaway_banner.dart';
import '../widgets/offer_polls_card.dart';
import '../widgets/offer_poster_card.dart';
import '../widgets/offer_ratings_card.dart';
import '../widgets/price_badge.dart';
import '../widgets/price_history_widget.dart';
import '../widgets/progressive_image.dart';
import '../widgets/screenshot_carousel.dart';
import '../widgets/skeleton_loading.dart';

enum _OfferDetailTab {
  overview('Overview', Icons.dashboard_outlined),
  price('Price', Icons.show_chart_rounded),
  achievements('Achievements', Icons.emoji_events_outlined),
  details('Details', Icons.info_outline_rounded),
  related('Related', Icons.hub_outlined),
  changelog('Changelog', Icons.history_rounded),
  media('Media', Icons.photo_library_outlined);

  final String label;
  final IconData icon;

  const _OfferDetailTab(this.label, this.icon);
}

class MobileOfferDetailPage extends StatefulWidget {
  final String offerId;
  final String? initialTitle;
  final String? initialImageUrl;
  final String? country;
  final FollowService followService;
  final PushService? pushService;
  final ApiService? apiService;

  const MobileOfferDetailPage({
    super.key,
    required this.offerId,
    this.initialTitle,
    this.initialImageUrl,
    this.country,
    required this.followService,
    this.pushService,
    this.apiService,
  });

  @override
  State<MobileOfferDetailPage> createState() => _MobileOfferDetailPageState();
}

class _MobileOfferDetailPageState extends State<MobileOfferDetailPage> {
  late final ApiService _apiService = widget.apiService ?? ApiService();
  late final bool _ownsApiService = widget.apiService == null;

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);

  bool _initialized = false;
  String _country = 'US';
  _OfferDetailTab _activeTab = _OfferDetailTab.overview;

  // Core offer state
  Offer? _offer;
  TotalPrice? _offerPrice;
  bool _isLoadingOffer = true;
  bool _isLoadingPrice = true;
  String? _error;

  // Contextual banners above tabs
  Offer? _baseGame;
  List<Giveaway> _giveaways = const [];
  List<Offer> _inBundleOffers = const [];

  // Overview tab state (independent progressive loading)
  bool _isLoadingOverview = true;
  OfferRatings? _ratings;
  OfferPolls? _polls;
  OfferTops? _tops;
  AgeRatings? _ageRatings;
  OfferHltb? _hltb;
  OfferFeatures? _features;
  bool _descriptionExpanded = false;

  // Price tab (lazy regional pricing)
  RegionalPrices? _regionalPrices;
  bool _isLoadingRegionalPrices = false;
  bool _hasLoadedRegionalPrices = false;
  bool _showAllRegions = false;

  // Achievements tab (cached & shared with Overview summary)
  List<AchievementSet>? _achievements;
  bool _isLoadingAchievements = false;
  bool _hasLoadedAchievements = false;

  // Details tab (lazy assets)
  List<OfferAsset>? _assets;
  bool _isLoadingAssets = false;
  bool _hasLoadedAssets = false;

  // Related tab (lazy related offers + bundle contents)
  List<Offer>? _relatedOffers;
  OfferBundle? _bundle;
  bool _isLoadingRelated = false;
  bool _hasLoadedRelated = false;

  // Changelog tab (lazy preview)
  List<ChangelogItem>? _changelogPreview;
  int _changelogTotal = 0;
  bool _isLoadingChangelog = false;
  bool _hasLoadedChangelog = false;

  // Media tab (lazy media gallery)
  OfferMedia? _media;
  bool _isLoadingMedia = false;
  bool _hasLoadedMedia = false;

  // Follow action state
  bool _isFollowLoading = false;

  // Cached artwork URLs
  String? _cachedWideImageUrl;
  String? _cachedTallImageUrl;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolvedCountry =
        widget.country ?? AppSettingsScope.countryOf(context);
    if (!_initialized) {
      _initialized = true;
      _country = resolvedCountry;
      unawaited(_loadCoreAndOverview());
    } else if (resolvedCountry != _country) {
      _country = resolvedCountry;
      unawaited(_reloadForCountryChange());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _scrollOffset.dispose();
    if (_ownsApiService) {
      _apiService.dispose();
    }
    super.dispose();
  }

  void _onScroll() {
    _scrollOffset.value = _scrollController.offset;
  }

  void _updateCachedImageUrls() {
    final offer = _offer;
    if (offer != null) {
      _cachedWideImageUrl = _getWideImageUrl(offer);
      _cachedTallImageUrl = _getThumbnailUrl(offer);
    }
  }

  Future<void> _loadCoreAndOverview() async {
    final country = _country;
    final offerId = widget.offerId;

    // Fetch core offer and localized price in parallel.
    final priceFuture = _apiService
        .getOfferPrice(offerId, country: country)
        .catchError((_) => null);

    try {
      final offer = await _apiService.getOffer(offerId, country: country);
      if (!mounted) return;
      setState(() {
        _offer = offer;
        _isLoadingOffer = false;
        _error = null;
      });
      _updateCachedImageUrls();

      unawaited(
        AnalyticsService().logGameView(
          gameId: offerId,
          gameName: offer.title,
          offerType: offer.offerType,
        ),
      );

      // Kick off independent banner & overview loaders without blocking UI.
      unawaited(_loadContextualBanners(offer, country));
      unawaited(_loadOverviewData(country));
      unawaited(_ensureAchievementsLoaded());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoadingOffer = false;
        _isLoadingPrice = false;
        _isLoadingOverview = false;
      });
      return;
    }

    final price = await priceFuture;
    if (!mounted || country != _country) return;
    setState(() {
      _offerPrice = price ?? _offer?.price?.totalPrice;
      _isLoadingPrice = false;
    });
  }

  Future<void> _reloadForCountryChange() async {
    final country = _country;
    final offerId = widget.offerId;

    setState(() {
      _isLoadingPrice = true;
      _hasLoadedRelated = false;
      _relatedOffers = null;
      _bundle = null;
    });

    try {
      final results = await Future.wait([
        _apiService
            .getOffer(offerId, country: country)
            .then<Offer?>((value) => value)
            .catchError((_) => _offer),
        _apiService
            .getOfferPrice(offerId, country: country)
            .catchError((_) => null),
        _apiService
            .getOfferAgeRatings(offerId, country: country)
            .catchError((_) => _ageRatings),
        _apiService
            .getOfferInBundle(offerId, country: country)
            .catchError((_) => _inBundleOffers),
      ]);

      if (!mounted || country != _country) return;
      final updatedOffer = results[0] as Offer?;
      final updatedPrice = results[1] as TotalPrice?;
      setState(() {
        if (updatedOffer != null) _offer = updatedOffer;
        _offerPrice = updatedPrice ?? _offer?.price?.totalPrice;
        _ageRatings = results[2] as AgeRatings?;
        _inBundleOffers = results[3] as List<Offer>;
        _isLoadingPrice = false;
      });

      if (_activeTab == _OfferDetailTab.related) {
        unawaited(_ensureRelatedLoaded(force: true));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingPrice = false);
    }
  }

  Future<void> _loadContextualBanners(Offer offer, String country) async {
    final offerId = widget.offerId;

    // Giveaways
    unawaited(
      _apiService
          .getOfferGiveaways(offerId)
          .then((giveaways) {
            if (!mounted) return;
            setState(() => _giveaways = giveaways);
          })
          .catchError((_) {}),
    );

    // Included in bundles
    unawaited(
      _apiService
          .getOfferInBundle(offerId, country: country)
          .then((bundles) {
            if (!mounted || country != _country) return;
            final filtered = bundles.where((b) => b.id != offerId).toList();
            setState(() => _inBundleOffers = filtered);
          })
          .catchError((_) {}),
    );

    // Base game lookup when this offer is not itself a base game
    if (offer.offerType.toUpperCase() != 'BASE_GAME' &&
        offer.namespace.isNotEmpty) {
      unawaited(
        _apiService
            .getBaseGameBySandbox(offer.namespace, country: country)
            .then((baseGame) {
              if (!mounted || country != _country) return;
              if (baseGame != null && baseGame.id != offer.id) {
                setState(() => _baseGame = baseGame);
              }
            })
            .catchError((_) {}),
      );
    }
  }

  Future<void> _loadOverviewData(String country) async {
    final offerId = widget.offerId;

    final results = await Future.wait([
      _apiService.getOfferRatings(offerId).catchError((_) => null),
      _apiService.getOfferPolls(offerId).catchError((_) => null),
      _apiService.getOfferTops(offerId).catchError((_) => null),
      _apiService
          .getOfferAgeRatings(offerId, country: country)
          .catchError((_) => null),
      _apiService.getOfferHltb(offerId).catchError((_) => null),
      _apiService
          .getOfferFeatures(offerId)
          .catchError(
            (_) => OfferFeatures(launcher: '', features: [], epicFeatures: []),
          ),
    ]);

    if (!mounted) return;
    setState(() {
      _ratings = results[0] as OfferRatings?;
      _polls = results[1] as OfferPolls?;
      _tops = results[2] as OfferTops?;
      _ageRatings = results[3] as AgeRatings?;
      _hltb = results[4] as OfferHltb?;
      _features = results[5] as OfferFeatures?;
      _isLoadingOverview = false;
    });
  }

  Future<void> _ensureRegionalPricesLoaded() async {
    if (_hasLoadedRegionalPrices || _isLoadingRegionalPrices) return;
    setState(() => _isLoadingRegionalPrices = true);
    try {
      final prices = await _apiService.getOfferRegionalPrices(widget.offerId);
      if (!mounted) return;
      setState(() {
        _regionalPrices = prices;
        _hasLoadedRegionalPrices = true;
        _isLoadingRegionalPrices = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _regionalPrices = const RegionalPrices(byRegion: {});
        _hasLoadedRegionalPrices = true;
        _isLoadingRegionalPrices = false;
      });
    }
  }

  Future<void> _ensureAchievementsLoaded() async {
    if (_hasLoadedAchievements || _isLoadingAchievements) return;
    setState(() => _isLoadingAchievements = true);
    try {
      final sets = await _apiService.getOfferAchievements(widget.offerId);
      if (!mounted) return;
      setState(() {
        _achievements = sets;
        _hasLoadedAchievements = true;
        _isLoadingAchievements = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _achievements = const [];
        _hasLoadedAchievements = true;
        _isLoadingAchievements = false;
      });
    }
  }

  Future<void> _ensureAssetsLoaded() async {
    if (_hasLoadedAssets || _isLoadingAssets) return;
    setState(() => _isLoadingAssets = true);
    try {
      final assets = await _apiService.getOfferAssets(widget.offerId);
      if (!mounted) return;
      setState(() {
        _assets = assets;
        _hasLoadedAssets = true;
        _isLoadingAssets = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _assets = const [];
        _hasLoadedAssets = true;
        _isLoadingAssets = false;
      });
    }
  }

  Future<void> _ensureRelatedLoaded({bool force = false}) async {
    if (!force && (_hasLoadedRelated || _isLoadingRelated)) return;
    final country = _country;
    final isBundle = _offer?.offerType.toUpperCase() == 'BUNDLE';
    setState(() => _isLoadingRelated = true);
    try {
      final relatedFuture = _apiService
          .getOfferRelated(widget.offerId, country: country)
          .catchError((_) => <Offer>[]);
      final bundleFuture = isBundle
          ? _apiService
                .getOfferBundle(widget.offerId, country: country)
                .catchError((_) => null)
          : Future<OfferBundle?>.value(null);

      final results = await Future.wait([relatedFuture, bundleFuture]);
      if (!mounted || country != _country) return;
      final related = (results[0] as List<Offer>)
          .where((o) => o.id != widget.offerId)
          .toList();
      setState(() {
        _relatedOffers = related;
        _bundle = results[1] as OfferBundle?;
        _hasLoadedRelated = true;
        _isLoadingRelated = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _relatedOffers = const [];
        _hasLoadedRelated = true;
        _isLoadingRelated = false;
      });
    }
  }

  Future<void> _ensureChangelogLoaded() async {
    if (_hasLoadedChangelog || _isLoadingChangelog) return;
    setState(() => _isLoadingChangelog = true);
    try {
      final response = await _apiService.getOfferChangelog(
        widget.offerId,
        limit: 5,
      );
      if (!mounted) return;
      setState(() {
        _changelogPreview = response.elements;
        _changelogTotal = response.total;
        _hasLoadedChangelog = true;
        _isLoadingChangelog = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _changelogPreview = const [];
        _changelogTotal = 0;
        _hasLoadedChangelog = true;
        _isLoadingChangelog = false;
      });
    }
  }

  Future<void> _ensureMediaLoaded() async {
    if (_hasLoadedMedia || _isLoadingMedia) return;
    setState(() => _isLoadingMedia = true);
    try {
      final media = await _apiService.getOfferMedia(widget.offerId);
      if (!mounted) return;
      setState(() {
        _media = media;
        _hasLoadedMedia = true;
        _isLoadingMedia = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _media = null;
        _hasLoadedMedia = true;
        _isLoadingMedia = false;
      });
    }
  }

  void _onTabSelected(_OfferDetailTab tab) {
    if (_activeTab != tab) {
      setState(() => _activeTab = tab);
    }
    switch (tab) {
      case _OfferDetailTab.overview:
        break;
      case _OfferDetailTab.price:
        unawaited(_ensureRegionalPricesLoaded());
      case _OfferDetailTab.achievements:
        unawaited(_ensureAchievementsLoaded());
      case _OfferDetailTab.details:
        unawaited(_ensureAssetsLoaded());
      case _OfferDetailTab.related:
        unawaited(_ensureRelatedLoaded());
      case _OfferDetailTab.changelog:
        unawaited(_ensureChangelogLoaded());
      case _OfferDetailTab.media:
        unawaited(_ensureMediaLoaded());
    }
  }

  Future<void> _toggleFollow() async {
    final offer = _offer;
    if (!mounted || offer == null || _isFollowLoading) return;

    // Capture dependencies before async gaps so follow/unfollow finishes safely
    // even if the user navigates away mid-request.
    final offerId = widget.offerId;
    final followService = widget.followService;
    final pushService = widget.pushService;
    final currentlyFollowing = followService.isFollowing(offerId);

    setState(() => _isFollowLoading = true);

    try {
      if (currentlyFollowing) {
        if (followService.pushService == null &&
            pushService != null &&
            PlatformUtils.isMobile) {
          final topics = await followService.getNotificationTopics(offerId);
          if (topics.isNotEmpty) {
            await pushService.unsubscribeFromTopics(topics: topics);
          }
        }
        await followService.unfollowGame(offerId);
        unawaited(
          AnalyticsService().logFollowGame(
            gameId: offerId,
            gameName: offer.title,
            followed: false,
          ),
        );
      } else {
        final game = FollowedGame(
          offerId: offerId,
          title: offer.title,
          namespace: offer.namespace,
          thumbnailUrl: _getWideImageUrl(offer) ?? _getThumbnailUrl(offer),
          followedAt: DateTime.now(),
        );
        await followService.followGame(game);

        if (followService.pushService == null &&
            pushService != null &&
            PlatformUtils.isMobile) {
          final allTopic = OfferNotificationTopic.all.getTopicForOffer(offerId);
          await _persistTopicsFallback(
            [allTopic],
            offerId: offerId,
            followService: followService,
            pushService: pushService,
          );
        }

        unawaited(
          AnalyticsService().logFollowGame(
            gameId: offerId,
            gameName: offer.title,
            followed: true,
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to update follow status: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update follow status. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isFollowLoading = false);
      }
    }
  }

  Future<void> _showTopicSelector() async {
    if (!widget.followService.isFollowing(widget.offerId) ||
        !PlatformUtils.isMobile) {
      return;
    }

    final currentTopics = await widget.followService.getNotificationTopics(
      widget.offerId,
    );
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => NotificationTopicSelector(
        offerId: widget.offerId,
        currentTopics: currentTopics,
        onTopicsChanged: _updateTopics,
      ),
    );
  }

  Future<void> _updateTopics(List<String> newTopics) async {
    if (!mounted || _isFollowLoading) return;
    final offerId = widget.offerId;
    final followService = widget.followService;
    final pushService = widget.pushService;

    setState(() => _isFollowLoading = true);

    try {
      if (followService.pushService != null) {
        await followService.updateGameTopics(offerId, newTopics);
      } else {
        await _persistTopicsFallback(
          newTopics,
          offerId: offerId,
          followService: followService,
          pushService: pushService,
        );
      }
    } catch (e) {
      debugPrint('Failed to update notification topics: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update notifications. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isFollowLoading = false);
      }
    }
  }

  Future<void> _persistTopicsFallback(
    List<String> newTopics, {
    required String offerId,
    required FollowService followService,
    required PushService? pushService,
  }) async {
    final currentTopics = await followService.getNotificationTopics(offerId);
    final toAdd = newTopics.where((t) => !currentTopics.contains(t)).toList();
    final toRemove = currentTopics
        .where((t) => !newTopics.contains(t))
        .toList();

    if (pushService != null && PlatformUtils.isMobile) {
      if (toAdd.isNotEmpty) {
        await pushService.subscribeToTopics(topics: toAdd);
      }
      if (toRemove.isNotEmpty) {
        await pushService.unsubscribeFromTopics(topics: toRemove);
      }
    }

    await followService.updateNotificationTopics(offerId, newTopics);
  }

  Future<void> _toggleFollowForRelatedOffer(Offer offer) async {
    final isFollowing = widget.followService.isFollowing(offer.id);
    try {
      if (isFollowing) {
        await widget.followService.unfollowGame(offer.id);
      } else {
        await widget.followService.followGame(
          FollowedGame(
            offerId: offer.id,
            title: offer.title,
            namespace: offer.namespace,
            thumbnailUrl: _getWideImageUrl(offer) ?? _getThumbnailUrl(offer),
            followedAt: DateTime.now(),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to toggle follow for related offer: $e');
    }
  }

  Future<void> _openInBrowser() async {
    final url = Uri.parse('https://egdata.app/offers/${widget.offerId}');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openEpicStore() async {
    final offer = _offer;
    if (offer == null) return;
    final slug = (offer.productSlug != null && offer.productSlug!.isNotEmpty)
        ? offer.productSlug!
        : (offer.urlSlug != null && offer.urlSlug!.isNotEmpty)
        ? offer.urlSlug!
        : null;

    final Uri url;
    if (slug != null) {
      url = Uri.parse('https://store.epicgames.com/p/$slug');
    } else {
      url = Uri.https('store.epicgames.com', '/en-US/browse', {
        'q': offer.title,
      });
    }

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  void _navigateToOffer(Offer targetOffer) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => MobileOfferDetailPage(
          offerId: targetOffer.id,
          initialTitle: targetOffer.title,
          initialImageUrl: _getWideImageUrl(targetOffer),
          country: widget.country,
          followService: widget.followService,
          pushService: widget.pushService,
          apiService: _apiService,
        ),
      ),
    );
  }

  String? _getWideImageUrl(Offer offer) {
    if (offer.keyImages.isEmpty) return null;
    const wideTypes = [
      'DieselStoreFrontWide',
      'OfferImageWide',
      'DieselGameBoxWide',
      'Featured',
    ];
    for (final type in wideTypes) {
      final img = offer.keyImages
          .where((i) => i.type == type && i.url.isNotEmpty)
          .firstOrNull;
      if (img != null) return img.url;
    }
    return offer.keyImages.first.url.isNotEmpty
        ? offer.keyImages.first.url
        : null;
  }

  String? _getThumbnailUrl(Offer? offer) {
    if (offer == null || offer.keyImages.isEmpty) return null;
    const tallTypes = [
      'DieselGameBoxTall',
      'OfferImageTall',
      'DieselStoreFrontTall',
      'Thumbnail',
    ];
    for (final type in tallTypes) {
      final img = offer.keyImages
          .where((i) => i.type == type && i.url.isNotEmpty)
          .firstOrNull;
      if (img != null) return img.url;
    }
    return offer.keyImages.first.url.isNotEmpty
        ? offer.keyImages.first.url
        : null;
  }

  List<Achievement> get _allAchievements {
    final sets = _achievements;
    if (sets == null || sets.isEmpty) return const [];
    return sets.expand((s) => s.achievements).toList();
  }

  List<MediaImage> get _combinedMediaImages {
    final seen = <String>{};
    final result = <MediaImage>[];

    void addUrl(String url) {
      final trimmed = url.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) return;
      result.add(MediaImage(src: trimmed));
    }

    if (_media != null) {
      for (final img in _media!.images) {
        addUrl(img.src);
      }
    }
    if (_offer != null) {
      for (final img in _offer!.keyImages) {
        addUrl(img.url);
      }
    }
    return result;
  }

  int? _badgeCountForTab(_OfferDetailTab tab) {
    switch (tab) {
      case _OfferDetailTab.achievements:
        if (_hasLoadedAchievements && _allAchievements.isNotEmpty) {
          return _allAchievements.length;
        }
        return null;
      case _OfferDetailTab.related:
        if (_hasLoadedRelated) {
          final count =
              (_relatedOffers?.length ?? 0) + (_bundle?.offers.length ?? 0);
          return count > 0 ? count : null;
        }
        return null;
      case _OfferDetailTab.changelog:
        if (_hasLoadedChangelog && _changelogTotal > 0) {
          return _changelogTotal;
        }
        return null;
      case _OfferDetailTab.media:
        final count = _combinedMediaImages.length;
        return count > 0 ? count : null;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.of(context).padding.top;
    final expandedHeight = (MediaQuery.of(context).size.width * 0.58).clamp(
      210.0,
      300.0,
    );
    final collapsedHeight = kToolbarHeight + statusBarHeight;

    final subtitleName =
        _offer?.developerDisplayName ??
        _offer?.seller?.name ??
        _offer?.publisherDisplayName;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: EgdataAmbientCanvas(
        child: CustomScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            MobileOfferDetailHeader(
              expandedHeight: expandedHeight,
              collapsedHeight: collapsedHeight,
              statusBarHeight: statusBarHeight,
              scrollOffset: _scrollOffset,
              wideImageUrl: _cachedWideImageUrl ?? widget.initialImageUrl,
              tallImageUrl: _cachedTallImageUrl,
              title: _offer?.title ?? widget.initialTitle,
              developerName: subtitleName,
              onBack: () => Navigator.of(context).pop(),
              onOpenInBrowser: _openInBrowser,
            ),
            if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildErrorState(),
              )
            else if (_isLoadingOffer)
              const SliverToBoxAdapter(child: OfferDetailSkeleton())
            else
              SliverToBoxAdapter(
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildTopSummaryBlock(),
                        const SizedBox(height: 16),
                        _buildContextualBanners(),
                        _buildActionButtonsRow(),
                        const SizedBox(height: 20),
                        _buildPillTabBar(),
                        const SizedBox(height: 16),
                        _buildActiveTabContent(),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.destructive.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.destructive.withValues(alpha: 0.3),
                ),
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: AppColors.destructive,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Failed to load offer',
              style: AppTypography.display(18, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'Something went wrong while fetching offer data.',
              style: AppTypography.body(13, color: AppColors.mutedForeground),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () {
                setState(() {
                  _error = null;
                  _isLoadingOffer = true;
                  _isLoadingPrice = true;
                  _isLoadingOverview = true;
                });
                unawaited(_loadCoreAndOverview());
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopSummaryBlock() {
    final offer = _offer!;
    final price = _offerPrice ?? offer.price?.totalPrice;
    final offerTypeLabel = formatOfferType(offer.offerType);
    final seller = offer.seller?.name;
    final developer = offer.developerDisplayName;

    // Header already displays developer (or seller fallback); only show
    // a secondary line here when publisher/seller differs from developer.
    final distinctSeller =
        developer != null &&
            developer.isNotEmpty &&
            seller != null &&
            seller.isNotEmpty &&
            seller != developer
        ? seller
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Metadata badges row (offer type + pre-purchase / release date + region)
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (offerTypeLabel.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  offerTypeLabel,
                  style: AppTypography.body(
                    11,
                    weight: FontWeight.w700,
                    color: AppColors.primaryLight,
                  ),
                ),
              ),
            if (offer.prePurchase)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Pre-Purchase',
                  style: AppTypography.body(
                    11,
                    weight: FontWeight.w700,
                    color: AppColors.amber,
                  ),
                ),
              ),
            if (offer.releaseDate != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.cardTranslucent,
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(color: AppColors.borderHairline),
                ),
                child: Text(
                  DateFormat.yMMMd().format(offer.releaseDate!),
                  style: AppTypography.body(
                    11,
                    weight: FontWeight.w500,
                    color: AppColors.mutedForeground,
                    tabularFigures: true,
                  ),
                ),
              ),
          ],
        ),

        if (distinctSeller != null) ...[
          const SizedBox(height: 8),
          Text(
            'Published by $distinctSeller',
            style: AppTypography.body(
              13,
              weight: FontWeight.w500,
              color: AppColors.mutedForeground,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],

        const SizedBox(height: 12),

        // Price strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: _isLoadingPrice && price == null
                    ? const Shimmer(child: SkeletonBox(width: 120, height: 22))
                    : price != null
                    ? _buildHeroPriceDisplay(price)
                    : Text(
                        'Price unavailable in $_country',
                        style: AppTypography.body(
                          13,
                          color: AppColors.mutedForeground,
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.muted.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(color: AppColors.borderHairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (CountryUtils.getCountryFlag(_country).isNotEmpty) ...[
                      Text(
                        CountryUtils.getCountryFlag(_country),
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      _country,
                      style: AppTypography.mono(
                        11,
                        weight: FontWeight.w600,
                        color: AppColors.foreground,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeroPriceDisplay(TotalPrice price) {
    final isFree = price.discountPrice == 0;
    final discountPercent = price.discountPercent ?? 0;

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (isFree)
          const FreePill(label: 'FREE')
        else
          PriceDisplay(
            currentPrice: price.discountPrice,
            originalPrice: price.isOnSale ? price.originalPrice : null,
            currencyCode: price.currencyCode,
            discountPercent: discountPercent > 0 ? discountPercent : null,
            showDiscountPill: true,
          ),
        if (isFree && price.originalPrice > 0) ...[
          Text(
            CurrencyUtils.formatPrice(price.originalPrice, price.currencyCode),
            style: AppTypography.price(
              13,
              weight: FontWeight.w500,
              color: AppColors.mutedForeground,
              decoration: TextDecoration.lineThrough,
            ),
          ),
          const DiscountPill(100),
        ],
      ],
    );
  }

  Widget _buildContextualBanners() {
    final hasAny =
        _giveaways.isNotEmpty ||
        _baseGame != null ||
        _inBundleOffers.isNotEmpty;
    if (!hasAny) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_giveaways.isNotEmpty) ...[
          OfferGiveawayBanner(giveaways: _giveaways),
          const SizedBox(height: 12),
        ],
        if (_baseGame != null) ...[
          BaseGameBanner(
            baseGame: _baseGame!,
            onTap: () => _navigateToOffer(_baseGame!),
          ),
          const SizedBox(height: 12),
        ],
        if (_inBundleOffers.isNotEmpty) ...[
          _buildInBundleBanner(),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildInBundleBanner() {
    final count = _inBundleOffers.length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.platinum.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.platinum.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppColors.radiusSm),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 15,
                  color: AppColors.platinum,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                count == 1
                    ? 'Included in a Bundle'
                    : 'Included in $count Bundles',
                style: AppTypography.body(
                  12.5,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _inBundleOffers.take(4).map((bundle) {
              return Material(
                color: AppColors.muted.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(AppColors.radiusPill),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _navigateToOffer(bundle),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppColors.radiusPill),
                      border: Border.all(color: AppColors.borderHairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            bundle.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(
                              12,
                              weight: FontWeight.w600,
                              color: AppColors.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtonsRow() {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton.icon(
              onPressed: _openEpicStore,
              icon: const Icon(Icons.shopping_bag_outlined, size: 18),
              label: const Text('Epic Store'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        ListenableBuilder(
          listenable: widget.followService,
          builder: (context, _) {
            final isFollowing = widget.followService.isFollowing(
              widget.offerId,
            );
            return FollowButton(
              isFollowing: isFollowing,
              isLoading: _isFollowLoading,
              onToggle: _toggleFollow,
              onTopicsPressed: PlatformUtils.isMobile
                  ? _showTopicSelector
                  : null,
            );
          },
        ),
      ],
    );
  }

  Widget _buildPillTabBar() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: _OfferDetailTab.values.map((tab) {
            final isActive = _activeTab == tab;
            final badge = _badgeCountForTab(tab);
            return Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Semantics(
                button: true,
                selected: isActive,
                label: tab.label,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _onTabSelected(tab),
                    borderRadius: BorderRadius.circular(AppColors.radiusPill),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusPill,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            tab.icon,
                            size: 15,
                            color: isActive
                                ? AppColors.primaryForeground
                                : AppColors.mutedForeground,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            tab.label,
                            style: AppTypography.body(
                              12.5,
                              weight: isActive
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: isActive
                                  ? AppColors.primaryForeground
                                  : AppColors.mutedForeground,
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? AppColors.primaryForeground.withValues(
                                        alpha: 0.16,
                                      )
                                    : AppColors.muted,
                                borderRadius: BorderRadius.circular(
                                  AppColors.radiusPill,
                                ),
                              ),
                              child: Text(
                                badge > 99 ? '99+' : '$badge',
                                style: AppTypography.body(
                                  10,
                                  weight: FontWeight.w700,
                                  color: isActive
                                      ? AppColors.primaryForeground
                                      : AppColors.mutedForeground,
                                  tabularFigures: true,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildActiveTabContent() {
    switch (_activeTab) {
      case _OfferDetailTab.overview:
        return _buildOverviewTab();
      case _OfferDetailTab.price:
        return _buildPriceTab();
      case _OfferDetailTab.achievements:
        return _buildAchievementsTab();
      case _OfferDetailTab.details:
        return _buildDetailsTab();
      case _OfferDetailTab.related:
        return _buildRelatedTab();
      case _OfferDetailTab.changelog:
        return _buildChangelogTab();
      case _OfferDetailTab.media:
        return _buildMediaTab();
    }
  }

  // =========================================================================
  // Tab 1: Overview
  // =========================================================================

  Widget _buildOverviewTab() {
    final offer = _offer!;
    final parsedPolls = ParsedOfferPolls.fromOfferPolls(_polls);
    final ratingsCard = OfferRatingsCard(
      ratings: _ratings,
      tops: _tops,
      polls: parsedPolls.tags.isEmpty ? _polls : null,
    );
    final allFeatures = [...?_features?.features, ...?_features?.epicFeatures];
    final achievements = _allAchievements;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Ratings & Top Rankings
        if (_isLoadingOverview) ...[
          const SkeletonRatingsCard(),
          const SizedBox(height: 16),
        ] else ...[
          if (ratingsCard.hasData) ...[ratingsCard, const SizedBox(height: 16)],
          if (parsedPolls.tags.isNotEmpty) ...[
            OfferPollsCard(polls: _polls),
            const SizedBox(height: 16),
          ],
        ],

        // Age Rating + HLTB
        if (_ageRatings != null && _ageRatings!.hasRatings) ...[
          _buildOverviewCard(
            title: 'Age Rating',
            icon: Icons.verified_user_outlined,
            child: AgeRatingBadge(
              ageRatings: _ageRatings!,
              userCountry: _country,
            ),
          ),
          const SizedBox(height: 16),
        ],

        if (_hltb != null && _hltb!.gameTimes.isNotEmpty) ...[
          _buildHltbCard(),
          const SizedBox(height: 16),
        ],

        // Description
        if (offer.description.trim().isNotEmpty) ...[
          _buildDescriptionCard(offer.description.trim()),
          const SizedBox(height: 16),
        ],

        // Features
        if (_isLoadingOverview) ...[
          _buildSectionTitle('Features'),
          const SizedBox(height: 10),
          const SkeletonFeatures(),
          const SizedBox(height: 16),
        ] else if (allFeatures.isNotEmpty) ...[
          _buildSectionTitle('Features'),
          const SizedBox(height: 10),
          _buildFeaturesWrap(allFeatures),
          const SizedBox(height: 16),
        ],

        // Genres / Tags
        if (offer.tags.isNotEmpty) ...[
          _buildSectionTitle('Genres & Tags'),
          const SizedBox(height: 10),
          _buildTagsSection(offer.tags),
          const SizedBox(height: 16),
        ],

        // Achievements summary preview
        if (achievements.isNotEmpty) ...[
          _buildAchievementsSummaryPreview(achievements),
        ],
      ],
    );
  }

  Widget _buildOverviewCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: AppTypography.display(15, weight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildHltbCard() {
    final times = _hltb!.gameTimes;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                ),
                child: const Icon(
                  Icons.timer_outlined,
                  size: 17,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'How Long To Beat',
                style: AppTypography.display(16, weight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...times.asMap().entries.map((entry) {
            final item = entry.value;
            final isLast = entry.key == times.length - 1;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.category,
                          style: AppTypography.body(
                            13.5,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ),
                      Text(
                        item.time,
                        style: AppTypography.price(
                          14,
                          weight: FontWeight.w700,
                          color: AppColors.primaryLight,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isLast) Divider(height: 1, color: AppColors.borderSubtle),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDescriptionCard(String description) {
    final isLong = description.length > 260;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'About',
            style: AppTypography.display(16, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            description,
            maxLines: (!isLong || _descriptionExpanded) ? null : 5,
            overflow: (!isLong || _descriptionExpanded)
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: AppTypography.body(
              13.5,
              color: AppColors.mutedForeground,
              height: 1.55,
            ),
          ),
          if (isLong) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () =>
                  setState(() => _descriptionExpanded = !_descriptionExpanded),
              child: Text(
                _descriptionExpanded ? 'Show less' : 'Read more',
                style: AppTypography.body(
                  13,
                  weight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeaturesWrap(List<String> allFeatures) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: allFeatures.map((feature) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _getFeatureIcon(feature),
                size: 15,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                feature,
                style: AppTypography.body(
                  12.5,
                  weight: FontWeight.w500,
                  color: AppColors.foreground,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  IconData _getFeatureIcon(String feature) {
    final lower = feature.toLowerCase();
    if (lower.contains('single')) return Icons.person_outline_rounded;
    if (lower.contains('multi') ||
        lower.contains('coop') ||
        lower.contains('co-op')) {
      return Icons.people_outline_rounded;
    }
    if (lower.contains('controller')) return Icons.sports_esports_outlined;
    if (lower.contains('cloud')) return Icons.cloud_outlined;
    if (lower.contains('achievement')) return Icons.emoji_events_outlined;
    if (lower.contains('online')) return Icons.public_rounded;
    return Icons.check_circle_outline_rounded;
  }

  Widget _buildTagsSection(List<Tag> tags) {
    const maxVisible = 8;
    final hasMore = tags.length > maxVisible;
    final visible = hasMore ? tags.take(maxVisible).toList() : tags;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: visible.map((tag) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.cardTranslucent,
                borderRadius: BorderRadius.circular(AppColors.radiusPill),
                border: Border.all(color: AppColors.borderHairline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.sell_outlined,
                    size: 13,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tag.name,
                    style: AppTypography.body(
                      12.5,
                      weight: FontWeight.w500,
                      color: AppColors.foreground,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
        if (hasMore) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => _showAllTagsSheet(tags),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Show all ${tags.length} tags',
                  style: AppTypography.body(
                    13,
                    weight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _showAllTagsSheet(List<Tag> tags) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _TagsBottomSheet(tags: tags),
    );
  }

  Widget _buildAchievementsSummaryPreview(List<Achievement> achievements) {
    final totalXp = achievements.fold<int>(0, (sum, a) => sum + a.xp);
    final counts = _countAchievementTiers(achievements);

    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _onTabSelected(_OfferDetailTab.achievements),
        splashColor: AppColors.primary.withValues(alpha: 0.12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.emoji_events_rounded,
                      size: 18,
                      color: AppColors.gold,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${achievements.length} Achievements',
                          style: AppTypography.display(
                            15.5,
                            weight: FontWeight.w700,
                          ).copyWith(fontFeatures: AppTypography.tabular),
                        ),
                        Text(
                          '$totalXp XP total',
                          style: AppTypography.body(
                            12,
                            color: AppColors.mutedForeground,
                            tabularFigures: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'View all',
                    style: AppTypography.body(
                      12.5,
                      weight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildTierCountPills(counts),
              const SizedBox(height: 12),
              Row(
                children: achievements.take(5).map((achievement) {
                  final tier = AchievementTierExtension.fromXp(achievement.xp);
                  final iconUrl = achievement.unlockedIconLink.isNotEmpty
                      ? achievement.unlockedIconLink
                      : achievement.lockedIconLink;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: tier.gradientColors),
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusSmall,
                        ),
                        border: Border.all(
                          color: tier.color.withValues(alpha: 0.4),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: iconUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: ImageUtils.getThumbnailUrl(
                                  iconUrl,
                                  size: 96,
                                ),
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => Icon(
                                  Icons.emoji_events_rounded,
                                  size: 20,
                                  color: tier.color,
                                ),
                              )
                            : Icon(
                                Icons.emoji_events_rounded,
                                size: 20,
                                color: tier.color,
                              ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // Tab 2: Price & Regional Pricing
  // =========================================================================

  Widget _buildPriceTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PriceHistoryWidget(
          offerId: widget.offerId,
          country: _country,
          apiService: _apiService,
        ),
        const SizedBox(height: 16),
        _buildRegionalPricingCard(),
      ],
    );
  }

  Widget _buildRegionalPricingCard() {
    if (_isLoadingRegionalPrices && !_hasLoadedRegionalPrices) {
      return const SkeletonDetails();
    }

    final regional = _regionalPrices;
    if (regional == null || regional.isEmpty) {
      return _buildEmptyTabCard(
        icon: Icons.public_rounded,
        title: 'No regional pricing data',
        subtitle:
            'Regional price comparisons are not available for this offer.',
      );
    }

    final sorted = regional.sortedByUsdPrice;
    final cheapest = regional.cheapest;
    final userEntry =
        regional.forRegion(_country) ??
        sorted
            .where((e) => e.region.toUpperCase() == _country.toUpperCase())
            .firstOrNull;
    final usEntry = regional.forRegion('US');

    final visibleEntries = _showAllRegions ? sorted : sorted.take(10).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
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
                  Icons.public_rounded,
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
                      'Regional Pricing',
                      style: AppTypography.display(16, weight: FontWeight.w700),
                    ),
                    Text(
                      '${sorted.length} pricing ${sorted.length == 1 ? 'region' : 'regions'} compared in USD',
                      style: AppTypography.body(
                        11.5,
                        color: AppColors.mutedForeground,
                        tabularFigures: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Summary chips: Cheapest / Your Region / US Baseline
          Row(
            children: [
              if (cheapest != null)
                Expanded(
                  child: _buildRegionalHighlightBox(
                    label: 'Cheapest (${cheapest.region})',
                    primaryValue: cheapest.currentPriceUsd != null
                        ? CurrencyUtils.formatPrice(
                            cheapest.currentPriceUsd!,
                            'USD',
                          )
                        : _formatRegionalLocalPrice(cheapest),
                    secondaryValue: _formatRegionalLocalPrice(cheapest),
                    accentColor: AppColors.emeraldLight,
                  ),
                ),
              if (cheapest != null && (userEntry != null || usEntry != null))
                const SizedBox(width: 8),
              if (userEntry != null)
                Expanded(
                  child: _buildRegionalHighlightBox(
                    label: 'Your Region ($_country)',
                    primaryValue: _formatRegionalLocalPrice(userEntry),
                    secondaryValue: userEntry.currentPriceUsd != null
                        ? '≈ ${CurrencyUtils.formatPrice(userEntry.currentPriceUsd!, 'USD')}'
                        : userEntry.currencyCode,
                    accentColor: AppColors.primary,
                  ),
                )
              else if (usEntry != null)
                Expanded(
                  child: _buildRegionalHighlightBox(
                    label: 'US Baseline',
                    primaryValue: _formatRegionalLocalPrice(usEntry),
                    secondaryValue: 'USD',
                    accentColor: AppColors.primary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // Table header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'REGION',
                    style: AppTypography.body(
                      10.5,
                      weight: FontWeight.w700,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'LOCAL PRICE',
                    textAlign: TextAlign.right,
                    style: AppTypography.body(
                      10.5,
                      weight: FontWeight.w700,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'USD',
                    textAlign: TextAlign.right,
                    style: AppTypography.body(
                      10.5,
                      weight: FontWeight.w700,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.borderHairline),

          // Table rows
          ...visibleEntries.map((entry) {
            final isCheapest =
                cheapest != null && entry.region == cheapest.region;
            final isUserRegion =
                entry.region.toUpperCase() == _country.toUpperCase();
            final flag = CountryUtils.getCountryFlag(entry.region);

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: isUserRegion
                    ? AppColors.primary.withValues(alpha: 0.10)
                    : isCheapest
                    ? AppColors.emerald.withValues(alpha: 0.08)
                    : Colors.transparent,
                border: Border(
                  bottom: BorderSide(color: AppColors.borderSubtle, width: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        if (flag.isNotEmpty) ...[
                          Text(flag, style: const TextStyle(fontSize: 13)),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            entry.region,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.mono(
                              12,
                              weight: FontWeight.w600,
                              color: isUserRegion
                                  ? AppColors.primaryLight
                                  : isCheapest
                                  ? AppColors.emeraldLight
                                  : AppColors.foreground,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (entry.discountPercent > 0) ...[
                          DiscountPill(entry.discountPercent, compact: true),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            _formatRegionalLocalPrice(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: AppTypography.price(
                              12.5,
                              weight: FontWeight.w600,
                              color: AppColors.foreground,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      entry.currentPriceUsd != null
                          ? CurrencyUtils.formatPrice(
                              entry.currentPriceUsd!,
                              'USD',
                            )
                          : '—',
                      textAlign: TextAlign.right,
                      style: AppTypography.price(
                        12.5,
                        weight: FontWeight.w700,
                        color: isCheapest
                            ? AppColors.emeraldLight
                            : AppColors.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          if (sorted.length > 10) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => _showAllRegions = !_showAllRegions),
                child: Text(
                  _showAllRegions
                      ? 'Show fewer regions'
                      : 'Show all ${sorted.length} regions',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRegionalHighlightBox({
    required String label,
    required String primaryValue,
    required String secondaryValue,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body(
              11,
              weight: FontWeight.w600,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            primaryValue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.price(
              15,
              weight: FontWeight.w700,
              color: AppColors.foreground,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            secondaryValue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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

  String _formatRegionalLocalPrice(RegionalPriceEntry entry) {
    if (entry.discountPrice == 0) return 'Free';
    return CurrencyUtils.formatPrice(entry.discountPrice, entry.currencyCode);
  }

  // =========================================================================
  // Tab 3: Achievements
  // =========================================================================

  Widget _buildAchievementsTab() {
    if (_isLoadingAchievements && !_hasLoadedAchievements) {
      return const SkeletonDetails();
    }

    final achievements = _allAchievements;
    if (achievements.isEmpty) {
      return _buildEmptyTabCard(
        icon: Icons.emoji_events_outlined,
        title: 'No achievements tracked',
        subtitle: 'This offer does not currently expose Epic achievements.',
      );
    }

    final totalXp = achievements.fold<int>(0, (sum, a) => sum + a.xp);
    final counts = _countAchievementTiers(achievements);
    final sorted = List<Achievement>.from(achievements)
      ..sort((a, b) {
        final tierA = AchievementTierExtension.fromXp(a.xp);
        final tierB = AchievementTierExtension.fromXp(b.xp);
        final cmp = tierA.sortOrder.compareTo(tierB.sortOrder);
        if (cmp != 0) return cmp;
        return b.xp.compareTo(a.xp);
      });
    final inlineItems = sorted.take(20).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: AchievementTier.gold.gradientColors,
                      ),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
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
                          '${achievements.length} Achievements',
                          style: AppTypography.display(
                            17,
                            weight: FontWeight.w700,
                          ).copyWith(fontFeatures: AppTypography.tabular),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$totalXp XP Total',
                          style: AppTypography.price(
                            13,
                            weight: FontWeight.w600,
                            color: AppColors.primaryLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showAchievementsBottomSheet(achievements),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Search & Sort'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildTierCountPills(counts),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Inline achievements list
        ...inlineItems.map(
          (achievement) => _buildAchievementRowCard(achievement),
        ),

        if (achievements.length > inlineItems.length) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _showAchievementsBottomSheet(achievements),
              icon: const Icon(Icons.open_in_full_rounded, size: 16),
              label: Text('View all ${achievements.length} achievements'),
            ),
          ),
        ],
      ],
    );
  }

  Map<AchievementTier, int> _countAchievementTiers(
    List<Achievement> achievements,
  ) {
    final counts = <AchievementTier, int>{
      AchievementTier.platinum: 0,
      AchievementTier.gold: 0,
      AchievementTier.silver: 0,
      AchievementTier.bronze: 0,
    };
    for (final a in achievements) {
      final tier = AchievementTierExtension.fromXp(a.xp);
      counts[tier] = (counts[tier] ?? 0) + 1;
    }
    return counts;
  }

  Widget _buildTierCountPills(Map<AchievementTier, int> counts) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AchievementTier.values.map((tier) {
        final count = counts[tier] ?? 0;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: tier.gradientColors),
            borderRadius: BorderRadius.circular(AppColors.radiusPill),
            border: Border.all(color: tier.color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: tier.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${tier.label} $count',
                style: AppTypography.body(
                  11.5,
                  weight: FontWeight.w700,
                  color: tier.color,
                  tabularFigures: true,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildAchievementRowCard(Achievement achievement) {
    final tier = AchievementTierExtension.fromXp(achievement.xp);
    final iconUrl = achievement.unlockedIconLink.isNotEmpty
        ? achievement.unlockedIconLink
        : achievement.lockedIconLink;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(
          color: achievement.hidden
              ? AppColors.borderHairline
              : tier.color.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: tier.gradientColors),
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              border: Border.all(color: tier.color.withValues(alpha: 0.45)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: iconUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: ImageUtils.getThumbnailUrl(iconUrl, size: 128),
                      fit: BoxFit.cover,
                      placeholder: (_, _) => Center(
                        child: Icon(
                          Icons.emoji_events_rounded,
                          size: 22,
                          color: tier.color,
                        ),
                      ),
                      errorWidget: (_, _, _) => Center(
                        child: Icon(
                          Icons.emoji_events_rounded,
                          size: 22,
                          color: tier.color,
                        ),
                      ),
                    )
                  : Center(
                      child: Icon(
                        Icons.emoji_events_rounded,
                        size: 22,
                        color: tier.color,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        achievement.unlockedDisplayName,
                        style: AppTypography.display(
                          14,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (achievement.hidden)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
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
                ),
                if (achievement.unlockedDescription.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    achievement.unlockedDescription,
                    style: AppTypography.body(
                      12.5,
                      color: AppColors.mutedForeground,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${achievement.xp} XP',
                      style: AppTypography.price(
                        12,
                        weight: FontWeight.w700,
                        color: tier.color,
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

  void _showAchievementsBottomSheet(List<Achievement> achievements) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AchievementsBottomSheet(achievements: achievements),
    );
  }

  // =========================================================================
  // Tab 4: Details & Assets
  // =========================================================================

  Widget _buildDetailsTab() {
    final offer = _offer!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardTranslucent,
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(color: AppColors.borderHairline),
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
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.data_object_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Technical Metadata',
                    style: AppTypography.display(16, weight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildMetadataRow(
                'Offer ID',
                offer.id,
                mono: true,
                copyable: true,
              ),
              if (offer.namespace.isNotEmpty)
                _buildMetadataRow(
                  'Namespace',
                  offer.namespace,
                  mono: true,
                  copyable: true,
                ),
              _buildMetadataRow('Offer Type', formatOfferType(offer.offerType)),
              if (offer.seller?.name != null && offer.seller!.name.isNotEmpty)
                _buildMetadataRow('Seller', offer.seller!.name),
              if (offer.developerDisplayName != null &&
                  offer.developerDisplayName!.isNotEmpty)
                _buildMetadataRow('Developer', offer.developerDisplayName!),
              if (offer.publisherDisplayName != null &&
                  offer.publisherDisplayName!.isNotEmpty)
                _buildMetadataRow('Publisher', offer.publisherDisplayName!),
              if (offer.releaseDate != null)
                _buildMetadataRow(
                  'Release Date',
                  _formatDate(offer.releaseDate!),
                  mono: true,
                ),
              if (offer.effectiveDate != null)
                _buildMetadataRow(
                  'Effective Date',
                  _formatDate(offer.effectiveDate!),
                  mono: true,
                ),
              if (offer.lastModifiedDate != null)
                _buildMetadataRow(
                  'Last Modified',
                  _formatDate(offer.lastModifiedDate!),
                  mono: true,
                ),
              if (offer.refundType != null && offer.refundType!.isNotEmpty)
                _buildMetadataRow(
                  'Refund Policy',
                  _formatRefundPolicy(offer.refundType!),
                ),
              if (_ageRatings != null && _ageRatings!.hasRatings)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Age Rating',
                        style: AppTypography.body(
                          13,
                          color: AppColors.mutedForeground,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: AgeRatingBadge(
                          ageRatings: _ageRatings!,
                          userCountry: _country,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_isLoadingAssets && !_hasLoadedAssets)
          const SkeletonDetails()
        else if (_assets != null && _assets!.isNotEmpty)
          OfferAssetsCard(assets: _assets!)
        else
          _buildEmptyTabCard(
            icon: Icons.storage_rounded,
            title: 'No build assets recorded',
            subtitle:
                'Download and install sizes are not available for this offer.',
          ),
      ],
    );
  }

  Widget _buildMetadataRow(
    String label,
    String value, {
    bool mono = false,
    bool copyable = false,
  }) {
    final valueStyle = mono
        ? AppTypography.mono(12.5, color: AppColors.foreground)
        : AppTypography.body(
            13,
            weight: FontWeight.w600,
            color: AppColors.foreground,
          );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.borderSubtle, width: 0.6),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: AppTypography.body(12.5, color: AppColors.mutedForeground),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: copyable
                ? InkWell(
                    onTap: () => _copyValue(label, value),
                    borderRadius: BorderRadius.circular(AppColors.radiusXs),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Flexible(
                          child: Text(
                            value,
                            style: valueStyle,
                            textAlign: TextAlign.end,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.copy_rounded,
                          size: 13,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  )
                : Text(value, style: valueStyle, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return DateFormat('yyyy-MM-dd').format(date.toLocal());
  }

  String _formatRefundPolicy(String raw) {
    return raw
        .replaceAll('_', ' ')
        .toLowerCase()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  // =========================================================================
  // Tab 5: Related & Bundle Contents
  // =========================================================================

  Widget _buildRelatedTab() {
    if (_isLoadingRelated && !_hasLoadedRelated) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          SkeletonHorizontalList(itemWidth: 148, itemHeight: 198),
          SizedBox(height: 16),
          SkeletonHorizontalList(itemWidth: 148, itemHeight: 198),
        ],
      );
    }

    final bundleOffers = _bundle?.offers ?? const <Offer>[];
    final related = _relatedOffers ?? const <Offer>[];

    if (bundleOffers.isEmpty && related.isEmpty) {
      return _buildEmptyTabCard(
        icon: Icons.hub_outlined,
        title: 'No related offers',
        subtitle: 'No DLCs, editions, or related store offers were found.',
      );
    }

    final grouped = _groupRelatedOffers(related);

    return ListenableBuilder(
      listenable: widget.followService,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (bundleOffers.isNotEmpty) ...[
              _buildBundleContentsSection(_bundle!),
              const SizedBox(height: 20),
            ],
            ...grouped.entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: _buildOfferGroupCarousel(
                  title: entry.key,
                  offers: entry.value,
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _buildBundleContentsSection(OfferBundle bundle) {
    final bundlePrice = bundle.bundlePrice;
    final totalPrice = bundle.totalPrice;
    final hasSavings =
        bundlePrice != null &&
        totalPrice != null &&
        totalPrice.discountPrice > bundlePrice.discountPrice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Included in this Bundle',
                style: AppTypography.display(16, weight: FontWeight.w700),
              ),
            ),
            if (hasSavings)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(
                    color: AppColors.emerald.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Save ${CurrencyUtils.formatPrice(totalPrice.discountPrice - bundlePrice.discountPrice, bundlePrice.currencyCode)}',
                  style: AppTypography.price(
                    11,
                    weight: FontWeight.w700,
                    color: AppColors.emeraldLight,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _buildHorizontalOfferStrip(bundle.offers),
      ],
    );
  }

  Map<String, List<Offer>> _groupRelatedOffers(List<Offer> offers) {
    const groupOrder = [
      'Base Game',
      'Editions',
      'DLC',
      'Add-ons',
      'Bundles',
      'Others',
    ];
    final buckets = <String, List<Offer>>{};

    for (final offer in offers) {
      final type = offer.offerType.trim().toUpperCase();
      final String bucket;
      if (type == 'BASE_GAME') {
        bucket = 'Base Game';
      } else if (type == 'EDITION') {
        bucket = 'Editions';
      } else if (type == 'DLC') {
        bucket = 'DLC';
      } else if (type == 'BUNDLE' || type == 'SUBSCRIPTION_BUNDLE') {
        bucket = 'Bundles';
      } else if (type == 'ADD_ON' ||
          type == 'SEASON' ||
          type == 'PASS' ||
          type == 'DIGITAL_EXTRA' ||
          type == 'CONSUMABLE' ||
          type == 'UNLOCKABLE' ||
          type == 'IN_GAME_PURCHASE' ||
          type == 'INGAMEITEM' ||
          type == 'VIRTUAL_CURRENCY' ||
          type == 'INGAME_CURRENCY') {
        bucket = 'Add-ons';
      } else {
        bucket = 'Others';
      }
      buckets.putIfAbsent(bucket, () => []).add(offer);
    }

    final ordered = <String, List<Offer>>{};
    for (final key in groupOrder) {
      final list = buckets[key];
      if (list != null && list.isNotEmpty) {
        ordered[key] = list;
      }
    }
    return ordered;
  }

  Widget _buildOfferGroupCarousel({
    required String title,
    required List<Offer> offers,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: AppTypography.display(16, weight: FontWeight.w700),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.muted,
                borderRadius: BorderRadius.circular(AppColors.radiusPill),
                border: Border.all(color: AppColors.borderHairline),
              ),
              child: Text(
                '${offers.length}',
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
        const SizedBox(height: 10),
        _buildHorizontalOfferStrip(offers),
      ],
    );
  }

  Widget _buildHorizontalOfferStrip(List<Offer> offers) {
    return SizedBox(
      height: 204,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: offers.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final offer = offers[index];
          return OfferPosterCard.fromOffer(
            offer,
            width: 148,
            isFollowed: widget.followService.isFollowing(offer.id),
            onToggleFollow: () => _toggleFollowForRelatedOffer(offer),
            onTap: () => _navigateToOffer(offer),
          );
        },
      ),
    );
  }

  // =========================================================================
  // Tab 6: Changelog
  // =========================================================================

  Widget _buildChangelogTab() {
    if (_isLoadingChangelog && !_hasLoadedChangelog) {
      return const SkeletonDetails();
    }

    final preview = _changelogPreview;
    if (preview == null || preview.isEmpty) {
      return _buildEmptyTabCard(
        icon: Icons.history_rounded,
        title: 'No changelog entries yet',
        subtitle: 'Storefront updates for this offer will appear here.',
      );
    }

    return OfferChangelogCard(
      offerId: widget.offerId,
      preview: preview,
      totalCount: _changelogTotal,
      apiService: _apiService,
    );
  }

  // =========================================================================
  // Tab 7: Media
  // =========================================================================

  Widget _buildMediaTab() {
    if (_isLoadingMedia && !_hasLoadedMedia && _combinedMediaImages.isEmpty) {
      return const SkeletonHorizontalList(itemWidth: 300, itemHeight: 170);
    }

    final images = _combinedMediaImages;
    final videos = _media?.videos ?? const <MediaVideo>[];

    if (images.isEmpty && videos.isEmpty) {
      return _buildEmptyTabCard(
        icon: Icons.photo_library_outlined,
        title: 'No media available',
        subtitle: 'No screenshots or key artwork were found for this offer.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isNotEmpty) ...[
          Row(
            children: [
              Text(
                'Screenshots & Artwork',
                style: AppTypography.display(16, weight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.muted,
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(color: AppColors.borderHairline),
                ),
                child: Text(
                  '${images.length}',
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
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 16 / 9,
            ),
            itemCount: images.length,
            itemBuilder: (context, index) {
              final img = images[index];
              return Material(
                color: AppColors.cardTranslucent,
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _openScreenshotCarousel(images, index),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                      border: Border.all(color: AppColors.borderHairline),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: ProgressiveImage(
                        imageUrl: img.src,
                        fit: BoxFit.cover,
                        placeholderWidth: 32,
                        finalWidth: 520,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
        if (videos.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'Videos',
            style: AppTypography.display(16, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          ...videos.asMap().entries.map((entry) {
            final idx = entry.key;
            final video = entry.value;
            final videoUrl = video.bestVideoUrl;
            final thumb = video.thumbnailUrl;
            if (videoUrl == null) return const SizedBox.shrink();

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: AppColors.cardTranslucent,
                borderRadius: BorderRadius.circular(AppColors.radiusMedium),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () async {
                    final uri = Uri.parse(videoUrl);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusMedium,
                      ),
                      border: Border.all(color: AppColors.borderHairline),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppColors.radiusSmall,
                          ),
                          child: SizedBox(
                            width: 96,
                            height: 54,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (thumb != null)
                                  CachedNetworkImage(
                                    imageUrl: ImageUtils.getCardUrl(
                                      thumb,
                                      width: 220,
                                    ),
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) =>
                                        Container(color: AppColors.muted),
                                  )
                                else
                                  Container(color: AppColors.muted),
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.background.withValues(
                                        alpha: 0.78,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 18,
                                      color: AppColors.foreground,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Trailer ${idx + 1}',
                                style: AppTypography.body(
                                  14,
                                  weight: FontWeight.w600,
                                  color: AppColors.foreground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Open video externally',
                                style: AppTypography.body(
                                  12,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.open_in_new_rounded,
                          size: 18,
                          color: AppColors.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  void _openScreenshotCarousel(List<MediaImage> images, int initialIndex) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) =>
            ScreenshotCarousel(images: images, initialIndex: initialIndex),
      ),
    );
  }

  // =========================================================================
  // Shared Helpers
  // =========================================================================

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: AppTypography.display(16, weight: FontWeight.w700),
    );
  }

  Widget _buildEmptyTabCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 34, color: AppColors.mutedForeground),
          const SizedBox(height: 10),
          Text(
            title,
            style: AppTypography.display(15, weight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTypography.body(12.5, color: AppColors.mutedForeground),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _TagsBottomSheet extends StatelessWidget {
  final List<Tag> tags;

  const _TagsBottomSheet({required this.tags});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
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
                  const Icon(
                    Icons.sell_outlined,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'All Tags (${tags.length})',
                      style: AppTypography.display(17, weight: FontWeight.w700),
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: tags.map((tag) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardTranslucent,
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusPill,
                        ),
                        border: Border.all(color: AppColors.borderHairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.sell_outlined,
                            size: 13,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            tag.name,
                            style: AppTypography.body(
                              12.5,
                              weight: FontWeight.w500,
                              color: AppColors.foreground,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

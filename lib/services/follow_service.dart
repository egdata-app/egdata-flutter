import 'dart:async';

import 'package:flutter/foundation.dart';

import '../database/database_service.dart';
import '../models/followed_game.dart';
import '../models/notification_topics.dart';
import 'push_service.dart';

class FollowService extends ChangeNotifier {
  final DatabaseService _db;
  PushService? _pushService;

  final StreamController<List<FollowedGame>> _followedGamesController =
      StreamController<List<FollowedGame>>.broadcast();
  final StreamController<List<FollowedGameEntry>> _followedEntriesController =
      StreamController<List<FollowedGameEntry>>.broadcast();

  StreamSubscription<List<FollowedGameEntry>>? _dbWatchSub;
  bool _disposed = false;

  Stream<List<FollowedGame>> get followedGamesStream =>
      _followedGamesController.stream;

  Stream<List<FollowedGameEntry>> get followedEntriesStream =>
      _followedEntriesController.stream;

  List<FollowedGame> _followedGames = [];
  List<FollowedGameEntry> _followedEntries = [];

  List<FollowedGame> get followedGames => List.unmodifiable(_followedGames);
  List<FollowedGameEntry> get followedEntries =>
      List.unmodifiable(_followedEntries);

  PushService? get pushService => _pushService;

  FollowService({required DatabaseService db, PushService? pushService})
    : _db = db,
      _pushService = pushService;

  /// Attaches or replaces the [PushService] used to automatically manage
  /// per-offer FCM topic subscriptions when following, unfollowing, or
  /// updating topic preferences.
  void setPushService(PushService? pushService) {
    _pushService = pushService;
  }

  // Convert Isar entry to UI model
  FollowedGame _entryToModel(FollowedGameEntry entry) {
    return FollowedGame(
      offerId: entry.offerId,
      title: entry.title,
      namespace: entry.namespace,
      thumbnailUrl: entry.thumbnailUrl,
      followedAt: entry.followedAt,
      notificationTopics: List<String>.from(entry.notificationTopics),
    );
  }

  // Convert UI model to Isar entry
  FollowedGameEntry _modelToEntry(
    FollowedGame game, {
    List<String>? notificationTopics,
  }) {
    return FollowedGameEntry()
      ..offerId = game.offerId
      ..title = game.title
      ..namespace = game.namespace
      ..thumbnailUrl = game.thumbnailUrl
      ..followedAt = game.followedAt
      ..notificationTopics = List<String>.from(
        notificationTopics ?? game.notificationTopics,
      );
  }

  void _applyEntries(List<FollowedGameEntry> entries) {
    if (_disposed) return;
    _followedEntries = entries;
    _followedGames = entries.map(_entryToModel).toList();
    if (!_followedGamesController.isClosed) {
      _followedGamesController.add(_followedGames);
    }
    if (!_followedEntriesController.isClosed) {
      _followedEntriesController.add(_followedEntries);
    }
    notifyListeners();
  }

  void _ensureWatchingDatabase() {
    if (_dbWatchSub != null || _disposed) return;
    try {
      _dbWatchSub = _db
          .watchFollowedGames(fireImmediately: false)
          .listen(
            _applyEntries,
            onError: (Object error) {
              debugPrint(
                'FollowService: Error watching followed games: $error',
              );
            },
          );
    } catch (e) {
      debugPrint('FollowService: Unable to watch followed games stream: $e');
    }
  }

  Future<List<FollowedGame>> loadFollowedGames() async {
    _ensureWatchingDatabase();
    final entries = await _db.getAllFollowedGames();
    _applyEntries(entries);
    return _followedGames;
  }

  /// Follows [game], persisting it in Isar and automatically subscribing to
  /// its FCM offer topics (`offers-<offerId>-all` by default) when push
  /// notifications are enabled.
  Future<void> followGame(
    FollowedGame game, {
    List<String>? notificationTopics,
  }) async {
    final isAlreadyFollowing = await _db.isFollowing(game.offerId);
    if (isAlreadyFollowing) return;

    var pushSubscribed = false;
    if (_pushService != null) {
      try {
        final pushState = await _pushService!.getSubscriptionState();
        pushSubscribed = pushState.isSubscribed;
      } catch (e) {
        debugPrint('FollowService: Failed to read push state: $e');
      }
    }

    final resolvedTopics = <String>{
      if (notificationTopics != null)
        ...notificationTopics
      else if (game.notificationTopics.isNotEmpty)
        ...game.notificationTopics
      else if (pushSubscribed)
        OfferNotificationTopic.all.getTopicForOffer(game.offerId),
    }.toList();

    final entry = _modelToEntry(game, notificationTopics: resolvedTopics);
    await _db.saveFollowedGame(entry);

    if (pushSubscribed && resolvedTopics.isNotEmpty && _pushService != null) {
      try {
        await _pushService!.subscribeToTopics(topics: resolvedTopics);
      } catch (e) {
        debugPrint(
          'FollowService: Failed to subscribe to FCM topics for ${game.offerId}: $e',
        );
      }
    }

    await _refreshFollowedGames();
  }

  /// Unfollows the offer with [offerId], removing it from Isar and
  /// unsubscribing any associated FCM offer topics when push is enabled.
  Future<void> unfollowGame(String offerId) async {
    final existing = await _db.getFollowedGameByOfferId(offerId);
    await _db.deleteFollowedGame(offerId);

    if (_pushService != null) {
      try {
        final pushState = await _pushService!.getSubscriptionState();
        if (pushState.isSubscribed) {
          final prefix = 'offers-$offerId-';
          final topicsToRemove = <String>{
            ...?existing?.notificationTopics,
            ...pushState.topics.where((t) => t.startsWith(prefix)),
          }.toList();

          if (topicsToRemove.isNotEmpty) {
            await _pushService!.unsubscribeFromTopics(topics: topicsToRemove);
          }
        }
      } catch (e) {
        debugPrint(
          'FollowService: Failed to unsubscribe FCM topics for $offerId: $e',
        );
      }
    }

    await _refreshFollowedGames();
  }

  bool isFollowing(String offerId) {
    return _followedGames.any((game) => game.offerId == offerId);
  }

  Future<bool> isFollowingAsync(String offerId) async {
    return await _db.isFollowing(offerId);
  }

  FollowedGame? getFollowedGame(String offerId) {
    for (final game in _followedGames) {
      if (game.offerId == offerId) return game;
    }
    return null;
  }

  FollowedGameEntry? getFollowedGameEntrySync(String offerId) {
    for (final entry in _followedEntries) {
      if (entry.offerId == offerId) return entry;
    }
    return null;
  }

  Future<FollowedGameEntry?> getFollowedGameEntry(String offerId) async {
    return await _db.getFollowedGameByOfferId(offerId);
  }

  Future<void> _refreshFollowedGames() async {
    final entries = await _db.getAllFollowedGames();
    _applyEntries(entries);
  }

  /// Updates notification topics for a followed game in both Isar and FCM
  /// (when push notifications are active).
  Future<void> updateGameTopics(String offerId, List<String> topics) async {
    final entry = await _db.getFollowedGameByOfferId(offerId);
    if (entry == null) return;

    final oldTopics = List<String>.from(entry.notificationTopics);
    final newTopics = topics.toSet().toList();

    entry.notificationTopics = newTopics;
    await _db.saveFollowedGame(entry);

    if (_pushService != null) {
      try {
        final pushState = await _pushService!.getSubscriptionState();
        if (pushState.isSubscribed) {
          final toUnsubscribe = oldTopics
              .where((t) => !newTopics.contains(t))
              .toList();
          final toSubscribe = newTopics
              .where((t) => !oldTopics.contains(t))
              .toList();

          if (toUnsubscribe.isNotEmpty) {
            await _pushService!.unsubscribeFromTopics(topics: toUnsubscribe);
          }
          if (toSubscribe.isNotEmpty) {
            await _pushService!.subscribeToTopics(topics: toSubscribe);
          }
        }
      } catch (e) {
        debugPrint(
          'FollowService: Failed to update FCM topics for $offerId: $e',
        );
      }
    }

    await _refreshFollowedGames();
  }

  /// Alias for [updateGameTopics] kept for backwards compatibility.
  Future<void> updateNotificationTopics(String offerId, List<String> topics) {
    return updateGameTopics(offerId, topics);
  }

  /// Get notification topics for a followed game
  Future<List<String>> getNotificationTopics(String offerId) async {
    final entry = await _db.getFollowedGameByOfferId(offerId);
    return entry?.notificationTopics ?? [];
  }

  @override
  void dispose() {
    _disposed = true;
    _dbWatchSub?.cancel();
    _followedGamesController.close();
    _followedEntriesController.close();
    super.dispose();
  }
}

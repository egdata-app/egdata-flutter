import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../database/database_service.dart';
import '../utils/platform_utils.dart';
import 'notification_service.dart';

/// Generates a UUID v4
String _generateUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));

  // Set version (4) and variant bits
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int byte) => byte.toRadixString(16).padLeft(2, '0');

  return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
      '${hex(bytes[4])}${hex(bytes[5])}-'
      '${hex(bytes[6])}${hex(bytes[7])}-'
      '${hex(bytes[8])}${hex(bytes[9])}-'
      '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
}

/// Available general push notification topics for egdata.app
class PushTopics {
  static const String freeGames = 'free-games';
  static const String sales = 'sales';
  static const String releases = 'releases';

  static const List<String> all = [freeGames, sales, releases];
}

/// Service for managing egdata.app push notification subscriptions via FCM
class PushService {
  final DatabaseService _db;
  final NotificationService _notification;

  FirebaseMessaging? _messaging;
  String? _fcmToken;
  bool _initialized = false;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundMessageSub;
  StreamSubscription<RemoteMessage>? _messageOpenedAppSub;

  /// Callback invoked when the user taps a background FCM notification.
  void Function(Map<String, dynamic> data)? onNotificationOpened;

  PushService({
    required DatabaseService db,
    required NotificationService notification,
  }) : _db = db,
       _notification = notification;

  bool get isInitialized => _initialized;
  String? get fcmToken => _fcmToken;

  /// Check if push notifications are available (Firebase is configured)
  bool get isAvailable => PlatformUtils.isMobile && Firebase.apps.isNotEmpty;

  /// Initialize Firebase Messaging for mobile platforms
  Future<void> init() async {
    if (_initialized) return;

    // Firebase Messaging only works on mobile platforms
    if (!PlatformUtils.isMobile) {
      _initialized = true;
      return;
    }

    // Check if Firebase is initialized
    if (Firebase.apps.isEmpty) {
      debugPrint(
        'PushService: Firebase not initialized, push notifications disabled',
      );
      _initialized = true;
      return;
    }

    try {
      _messaging = FirebaseMessaging.instance;

      // On iOS, we need to wait for the APNS token before getting FCM token.
      // APNS tokens are not available on iOS simulators.
      if (Platform.isIOS) {
        final apnsToken = await _messaging!.getAPNSToken();
        if (apnsToken == null) {
          debugPrint(
            'PushService: APNS token not available (simulator or not configured)',
          );
          _fcmToken = null;
        } else {
          _fcmToken = await _messaging!.getToken();
        }
      } else {
        _fcmToken = await _messaging!.getToken();
      }
      debugPrint('PushService: FCM Token: $_fcmToken');

      // Listen for token refresh
      _tokenRefreshSub = _messaging!.onTokenRefresh.listen(_handleTokenRefresh);

      // Handle foreground messages
      _foregroundMessageSub = FirebaseMessaging.onMessage.listen(
        _handleForegroundMessage,
      );

      // Handle background message tap
      _messageOpenedAppSub = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleMessageOpenedApp,
      );

      _initialized = true;
    } catch (e) {
      debugPrint('PushService: Failed to initialize: $e');
      // Don't throw - push notifications are optional
      _initialized = true;
    }
  }

  Future<void> _handleTokenRefresh(String newToken) async {
    debugPrint('PushService: FCM Token refreshed: $newToken');
    _fcmToken = newToken;

    try {
      final subscriptions = await _db.getAllPushSubscriptions();
      if (subscriptions.isEmpty) return;

      final messaging = _messaging ?? FirebaseMessaging.instance;
      final topicsToResubscribe = <String>{};
      final now = DateTime.now();

      for (final subscription in subscriptions) {
        subscription.endpoint = newToken;
        subscription.updatedAt = now;
        await _db.savePushSubscription(subscription);
        topicsToResubscribe.addAll(subscription.topics);
      }

      for (final topic in topicsToResubscribe) {
        try {
          debugPrint('PushService: Re-subscribing to FCM topic: $topic');
          await messaging.subscribeToTopic(topic);
        } catch (e) {
          debugPrint('PushService: Failed to re-subscribe to $topic: $e');
        }
      }

      debugPrint(
        'PushService: Saved refreshed token and re-subscribed to '
        '${topicsToResubscribe.length} topics',
      );
    } catch (e) {
      debugPrint('PushService: Error handling token refresh: $e');
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    debugPrint(
      'PushService: Received foreground message: ${message.notification?.title}',
    );

    // Show local notification for foreground messages
    if (message.notification != null) {
      final offerId = message.data['offerId'] as String?;
      final type = message.data['type'] as String?;
      _notification.showNotification(
        title: message.notification!.title ?? 'egdata.app',
        body: message.notification!.body ?? '',
        payload: offerId ?? type,
      );
    }
  }

  void _handleMessageOpenedApp(RemoteMessage message) {
    debugPrint(
      'PushService: Message opened app: ${message.notification?.title}',
    );
    onNotificationOpened?.call(Map<String, dynamic>.from(message.data));
  }

  /// Returns the notification data payload if the app was launched from a
  /// terminated state by tapping an FCM notification, or `null` otherwise.
  Future<Map<String, dynamic>?> getInitialNotificationData() async {
    if (!PlatformUtils.isMobile || Firebase.apps.isEmpty) {
      return null;
    }

    try {
      final messaging = _messaging ?? FirebaseMessaging.instance;
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage == null) return null;
      return Map<String, dynamic>.from(initialMessage.data);
    } catch (e) {
      debugPrint('PushService: Failed to get initial notification message: $e');
      return null;
    }
  }

  /// Subscribe to push notifications using FCM topics
  Future<PushSubscriptionResult> subscribe({
    List<String> topics = const [],
  }) async {
    if (!PlatformUtils.isMobile) {
      return PushSubscriptionResult(
        success: false,
        error: 'Push notifications are only available on mobile devices',
      );
    }

    if (Firebase.apps.isEmpty || _messaging == null) {
      return PushSubscriptionResult(
        success: false,
        error:
            'Firebase not configured. Add google-services.json to enable push notifications.',
      );
    }

    try {
      // Request permission when user opts in
      final settings = await _messaging!.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return PushSubscriptionResult(
          success: false,
          error: 'Notification permission denied',
        );
      }

      // Get/refresh FCM token after permission is granted.
      // On iOS, APNS tokens are not available on simulators.
      if (Platform.isIOS) {
        final apnsToken = await _messaging!.getAPNSToken();
        if (apnsToken == null) {
          debugPrint(
            'PushService: APNS token not available - push notifications require a real device',
          );
          return PushSubscriptionResult(
            success: false,
            error:
                'Push notifications are not available on iOS Simulator. Please use a real device.',
          );
        }
        _fcmToken = await _messaging!.getToken();
      } else {
        _fcmToken = await _messaging!.getToken();
      }
      debugPrint('PushService: FCM Token after permission: $_fcmToken');

      final existing = await _db.getPushSubscription();
      final mergedTopics = {
        if (existing != null) ...existing.topics,
        ...topics,
      }.toList();

      // Subscribe to FCM topics directly
      for (final topic in mergedTopics) {
        debugPrint('PushService: Subscribing to FCM topic: $topic');
        await _messaging!.subscribeToTopic(topic);
      }

      final now = DateTime.now();
      final entry = existing ?? PushSubscriptionEntry()
        ..subscriptionId = existing?.subscriptionId ?? _generateUuid()
        ..createdAt = existing?.createdAt ?? now;
      entry
        ..endpoint = _fcmToken ?? 'fcm'
        ..topics = mergedTopics
        ..updatedAt = now;

      await _db.savePushSubscription(entry);

      debugPrint(
        'PushService: Successfully subscribed to ${mergedTopics.length} topics',
      );

      return PushSubscriptionResult(
        success: true,
        subscriptionId: entry.subscriptionId,
        message: 'Subscribed to egdata.app push notifications',
        topics: mergedTopics,
      );
    } catch (e) {
      debugPrint('PushService: Failed to subscribe: $e');
      return PushSubscriptionResult(
        success: false,
        error: 'Failed to subscribe: $e',
      );
    }
  }

  /// Unsubscribe from all push notifications
  Future<PushSubscriptionResult> unsubscribe() async {
    try {
      final subscriptions = await _db.getAllPushSubscriptions();
      debugPrint(
        'PushService: Unsubscribing, local subscriptions: ${subscriptions.length}',
      );

      if (subscriptions.isEmpty) {
        return PushSubscriptionResult(
          success: true,
          message: 'No active subscription',
        );
      }

      final allTopics = <String>{};
      for (final subscription in subscriptions) {
        allTopics.addAll(subscription.topics);
      }

      // Unsubscribe from all FCM topics
      if (_messaging != null) {
        for (final topic in allTopics) {
          debugPrint('PushService: Unsubscribing from FCM topic: $topic');
          await _messaging!.unsubscribeFromTopic(topic);
        }
      }

      // Delete all local subscriptions
      await _db.clearAllPushSubscriptions();
      debugPrint('PushService: Successfully unsubscribed from all topics');

      return PushSubscriptionResult(
        success: true,
        message: 'Successfully unsubscribed',
      );
    } catch (e) {
      debugPrint('PushService: Exception during unsubscribe: $e');
      return PushSubscriptionResult(
        success: false,
        error: 'Failed to unsubscribe: $e',
      );
    }
  }

  /// Subscribe to additional FCM topics
  Future<PushSubscriptionResult> subscribeToTopics({
    required List<String> topics,
  }) async {
    try {
      final subscription = await _db.getPushSubscription();
      debugPrint(
        'PushService: Subscribe to topics $topics, subscription: ${subscription?.subscriptionId}',
      );

      if (subscription == null) {
        return PushSubscriptionResult(
          success: false,
          error: 'No active subscription. Please subscribe first.',
        );
      }

      if (_messaging == null) {
        return PushSubscriptionResult(
          success: false,
          error: 'Firebase Messaging not initialized',
        );
      }

      final uniqueTopics = topics.toSet();

      // Subscribe to FCM topics directly
      for (final topic in uniqueTopics) {
        debugPrint('PushService: Subscribing to FCM topic: $topic');
        await _messaging!.subscribeToTopic(topic);
      }

      // Update local topics
      final updatedTopics = {...subscription.topics, ...uniqueTopics}.toList();
      await _db.updatePushSubscriptionTopics(
        subscription.subscriptionId,
        updatedTopics,
      );

      debugPrint(
        'PushService: Successfully subscribed to topics: $updatedTopics',
      );

      return PushSubscriptionResult(
        success: true,
        subscriptionId: subscription.subscriptionId,
        message: 'Subscribed to topics',
        topics: updatedTopics,
      );
    } catch (e) {
      debugPrint('PushService: Exception subscribing to topics: $e');
      return PushSubscriptionResult(
        success: false,
        error: 'Failed to subscribe to topics: $e',
      );
    }
  }

  /// Unsubscribe from specific FCM topics
  Future<PushSubscriptionResult> unsubscribeFromTopics({
    required List<String> topics,
  }) async {
    try {
      final subscription = await _db.getPushSubscription();
      debugPrint(
        'PushService: Unsubscribe from topics $topics, subscription: ${subscription?.subscriptionId}',
      );

      if (subscription == null) {
        return PushSubscriptionResult(
          success: false,
          error: 'No active subscription',
        );
      }

      if (_messaging == null) {
        return PushSubscriptionResult(
          success: false,
          error: 'Firebase Messaging not initialized',
        );
      }

      final uniqueTopics = topics.toSet();

      // Unsubscribe from FCM topics directly
      for (final topic in uniqueTopics) {
        debugPrint('PushService: Unsubscribing from FCM topic: $topic');
        await _messaging!.unsubscribeFromTopic(topic);
      }

      // Update local topics
      final updatedTopics = subscription.topics
          .where((t) => !uniqueTopics.contains(t))
          .toList();
      await _db.updatePushSubscriptionTopics(
        subscription.subscriptionId,
        updatedTopics,
      );

      debugPrint(
        'PushService: Successfully unsubscribed, remaining topics: $updatedTopics',
      );

      return PushSubscriptionResult(
        success: true,
        subscriptionId: subscription.subscriptionId,
        message: 'Unsubscribed from topics',
        topics: updatedTopics,
      );
    } catch (e) {
      debugPrint('PushService: Exception unsubscribing from topics: $e');
      return PushSubscriptionResult(
        success: false,
        error: 'Failed to unsubscribe from topics: $e',
      );
    }
  }

  /// Cleanly toggles a single topic (such as [PushTopics.freeGames],
  /// [PushTopics.sales], or [PushTopics.releases]) and persists its state in Isar.
  Future<PushSubscriptionResult> setTopicEnabled(
    String topic,
    bool enabled,
  ) async {
    final subscription = await _db.getPushSubscription();

    if (enabled) {
      if (subscription == null) {
        return subscribe(topics: [topic]);
      }
      if (subscription.topics.contains(topic)) {
        return PushSubscriptionResult(
          success: true,
          subscriptionId: subscription.subscriptionId,
          message: 'Already subscribed to $topic',
          topics: subscription.topics,
        );
      }
      return subscribeToTopics(topics: [topic]);
    } else {
      if (subscription == null || !subscription.topics.contains(topic)) {
        return PushSubscriptionResult(
          success: true,
          subscriptionId: subscription?.subscriptionId,
          message: 'Already unsubscribed from $topic',
          topics: subscription?.topics ?? const [],
        );
      }
      return unsubscribeFromTopics(topics: [topic]);
    }
  }

  /// Synchronizes the general notification topics ([PushTopics.freeGames],
  /// [PushTopics.sales], [PushTopics.releases]) while preserving any per-offer
  /// topic subscriptions in Isar.
  Future<PushSubscriptionResult> syncGeneralTopics({
    required bool freeGames,
    required bool sales,
    required bool releases,
  }) async {
    final desiredGeneral = <String>[
      if (freeGames) PushTopics.freeGames,
      if (sales) PushTopics.sales,
      if (releases) PushTopics.releases,
    ];

    final subscription = await _db.getPushSubscription();
    if (subscription == null) {
      if (desiredGeneral.isEmpty) {
        return PushSubscriptionResult(
          success: true,
          message: 'No topics to subscribe',
          topics: const [],
        );
      }
      return subscribe(topics: desiredGeneral);
    }

    final currentTopics = subscription.topics.toSet();
    final toSubscribe = desiredGeneral
        .where((topic) => !currentTopics.contains(topic))
        .toList();
    final toUnsubscribe = PushTopics.all
        .where(
          (topic) =>
              !desiredGeneral.contains(topic) && currentTopics.contains(topic),
        )
        .toList();

    PushSubscriptionResult? result;
    if (toUnsubscribe.isNotEmpty) {
      result = await unsubscribeFromTopics(topics: toUnsubscribe);
      if (!result.success) return result;
    }
    if (toSubscribe.isNotEmpty) {
      result = await subscribeToTopics(topics: toSubscribe);
      if (!result.success) return result;
    }

    final updated = await _db.getPushSubscription();
    return PushSubscriptionResult(
      success: true,
      subscriptionId: updated?.subscriptionId ?? subscription.subscriptionId,
      message: 'General topics synchronized',
      topics: updated?.topics ?? subscription.topics,
    );
  }

  /// Get current subscription status
  Future<PushSubscriptionState> getSubscriptionState() async {
    final localSubscription = await _db.getPushSubscription();
    return PushSubscriptionState(
      isSubscribed: localSubscription != null,
      subscriptionId: localSubscription?.subscriptionId,
      topics: localSubscription?.topics ?? [],
    );
  }

  /// Check if subscribed to a specific topic
  Future<bool> isSubscribedToTopic(String topic) async {
    final subscription = await _db.getPushSubscription();
    return subscription?.topics.contains(topic) ?? false;
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundMessageSub?.cancel();
    _messageOpenedAppSub?.cancel();
    onNotificationOpened = null;
  }
}

/// Result of a push subscription operation
class PushSubscriptionResult {
  final bool success;
  final String? subscriptionId;
  final String? deviceId;
  final String? message;
  final String? error;
  final List<String>? topics;

  PushSubscriptionResult({
    required this.success,
    this.subscriptionId,
    this.deviceId,
    this.message,
    this.error,
    this.topics,
  });
}

/// Current state of push subscription
class PushSubscriptionState {
  final bool isSubscribed;
  final String? subscriptionId;
  final List<String> topics;

  PushSubscriptionState({
    required this.isSubscribed,
    this.subscriptionId,
    required this.topics,
  });
}

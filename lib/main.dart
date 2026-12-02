// Dart libraries
import 'dart:async';
import 'dart:ui';

// Package imports
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_in_app_messaging/firebase_in_app_messaging.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:fluquery/fluquery.dart';

// Local imports
import 'app_shell.dart';
import 'database/database_service.dart';
import 'models/app_page.dart';
import 'services/analytics_service.dart';
import 'services/app_settings_scope.dart';
import 'services/notification_service.dart';
import 'shell_controller.dart';
import 'theme/app_theme.dart';
import 'utils/platform_utils.dart';

export 'theme/app_theme.dart' show AppColors;

// App version - keep in sync with pubspec.yaml (updated by CI release workflow)
const String appVersion = '1.4.0';

/// Global navigator key for routing from platform channels and deep links.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load optional environment variables.
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    debugPrint('Warning: .env file not found (optional).');
  }

  // Initialize local Isar database.
  final dbService = await DatabaseService.getInstance();

  // Initialize local notifications.
  final notificationService = NotificationService();
  try {
    await notificationService.init();
  } catch (e) {
    debugPrint('Notification service initialization failed: $e');
  }

  // Load persisted mobile settings (country, notification preferences).
  final settingsController = AppSettingsController();
  try {
    await settingsController.load();
  } catch (e) {
    debugPrint('Settings load failed, using defaults: $e');
  }

  // Initialize Firebase services on mobile platforms.
  if (PlatformUtils.isMobile) {
    try {
      await Firebase.initializeApp();

      // Activate App Check (Play Integrity for Android, App Attest for iOS).
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode
            ? const AppleDebugProvider()
            : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );

      // Configure Crashlytics fatal error reporting.
      FlutterError.onError =
          FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };

      // Enable Performance Monitoring, Analytics, and In-App Messaging.
      unawaited(
        FirebasePerformance.instance.setPerformanceCollectionEnabled(true),
      );
      await AnalyticsService().initialize();
      unawaited(AnalyticsService().setUserCountry(settingsController.country));
      unawaited(FirebaseInAppMessaging.instance.setMessagesSuppressed(false));
    } catch (e) {
      debugPrint('Firebase initialization failed: $e');
    }
  }

  runApp(
    EGDataApp(
      dbService: dbService,
      notificationService: notificationService,
      settingsController: settingsController,
    ),
  );
}

class EGDataApp extends StatefulWidget {
  final DatabaseService dbService;
  final NotificationService notificationService;
  final AppSettingsController? settingsController;

  const EGDataApp({
    super.key,
    required this.dbService,
    required this.notificationService,
    this.settingsController,
  });

  @override
  State<EGDataApp> createState() => _EGDataAppState();
}

class _EGDataAppState extends State<EGDataApp> {
  static const MethodChannel _widgetChannel = MethodChannel(
    'com.ignacioaldama.egdata/widget',
  );

  late final QueryClient _queryClient;
  late final AppSettingsController _settingsController;
  late final bool _ownsSettingsController;
  final ShellController _shellController = ShellController();
  final GlobalKey<AppShellState> _shellKey = GlobalKey<AppShellState>();

  @override
  void initState() {
    super.initState();
    _queryClient = QueryClient();
    _ownsSettingsController = widget.settingsController == null;
    _settingsController = widget.settingsController ?? AppSettingsController();
    if (_ownsSettingsController) {
      unawaited(_settingsController.load());
    }

    _initWidgetChannel();
  }

  void _initWidgetChannel() {
    if (!PlatformUtils.isMobile) return;

    _widgetChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onOfferSelected':
          final offerId = call.arguments as String?;
          if (offerId != null && offerId.trim().isNotEmpty) {
            _openOffer(offerId);
          }
        case 'onAction':
          _handleWidgetActionPayload(call.arguments);
        default:
          break;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkInitialWidgetAction());
    });
  }

  Future<void> _checkInitialWidgetAction() async {
    try {
      final dynamic pendingAction = await _widgetChannel.invokeMethod<dynamic>(
        'getPendingAction',
      );
      if (_handleWidgetActionPayload(pendingAction)) {
        return;
      }
    } catch (e) {
      debugPrint('Widget channel getPendingAction failed: $e');
    }

    // Check legacy/home-widget pending offer ID channels.
    for (final method in const ['getPendingOfferId', 'getPendingOffer']) {
      try {
        final String? offerId = await _widgetChannel.invokeMethod<String>(
          method,
        );
        if (offerId != null && offerId.trim().isNotEmpty) {
          _openOffer(offerId);
          return;
        }
      } on MissingPluginException {
        // Channel method not registered on this platform.
      } on PlatformException {
        // Unimplemented method variant; continue checking fallback.
      } catch (e) {
        debugPrint('Widget channel $method failed: $e');
      }
    }
  }

  bool _handleWidgetActionPayload(dynamic payload) {
    if (payload == null) return false;

    String? action;
    String? offerId;

    if (payload is Map) {
      action = payload['action'] as String?;
      offerId = payload['offerId'] as String?;
    } else if (payload is String) {
      action = payload;
    }

    final normalizedAction = action?.trim().toLowerCase();
    final trimmedOfferId = offerId?.trim();

    if (normalizedAction == 'open_offer' &&
        trimmedOfferId != null &&
        trimmedOfferId.isNotEmpty) {
      _openOffer(trimmedOfferId);
      return true;
    }

    if (normalizedAction == 'free_games' || normalizedAction == 'freebies') {
      _selectShellTab(AppPage.freeGames);
      return true;
    }

    if (normalizedAction == 'home' || normalizedAction == 'dashboard') {
      _selectShellTab(AppPage.dashboard);
      return true;
    }

    if (normalizedAction == null &&
        trimmedOfferId != null &&
        trimmedOfferId.isNotEmpty) {
      _openOffer(trimmedOfferId);
      return true;
    }

    return false;
  }

  void _openOffer(String offerId) {
    final trimmed = offerId.trim();
    if (trimmed.isEmpty) return;

    final shellState = _shellKey.currentState;
    if (shellState != null) {
      shellState.openOffer(trimmed);
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shellKey.currentState?.openOffer(trimmed);
    });
  }

  void _selectShellTab(AppPage page) {
    final shellState = _shellKey.currentState;
    if (shellState != null) {
      shellState.selectTab(page, popToRoot: true);
      return;
    }

    _shellController.selectPage(page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shellKey.currentState?.selectTab(page, popToRoot: true);
    });
  }

  @override
  void dispose() {
    if (PlatformUtils.isMobile) {
      _widgetChannel.setMethodCallHandler(null);
    }
    _queryClient.dispose();
    _shellController.dispose();
    if (_ownsSettingsController) {
      _settingsController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return QueryClientProvider(
      client: _queryClient,
      child: AppSettingsScope(
        controller: _settingsController,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          title: 'egdata.app',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.dark,
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          navigatorObservers: [
            if (AnalyticsService().observer != null)
              AnalyticsService().observer!,
          ],
          home: AppShell(
            key: _shellKey,
            dbService: widget.dbService,
            notificationService: widget.notificationService,
            settingsController: _settingsController,
            shellController: _shellController,
            queryClient: _queryClient,
          ),
        ),
      ),
    );
  }
}

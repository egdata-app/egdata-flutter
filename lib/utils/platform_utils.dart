import 'dart:io';

/// Utility class for mobile platform detection in egdata.app.
class PlatformUtils {
  PlatformUtils._();

  /// Whether the app is running on a mobile platform (Android or iOS).
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// Whether the app is running on Android.
  static bool get isAndroid => Platform.isAndroid;

  /// Whether the app is running on iOS.
  static bool get isIOS => Platform.isIOS;

  /// Whether the platform supports local notifications.
  static bool get supportsLocalNotifications => isMobile;

  /// Whether the platform supports push notifications.
  static bool get supportsPushNotifications => isMobile;
}

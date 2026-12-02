import 'package:egdata_flutter/models/settings.dart';
import 'package:egdata_flutter/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SettingsService', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('loadSettings returns default mobile settings when empty', () async {
      final service = SettingsService();
      final settings = await service.loadSettings();

      expect(settings.country, 'US');
      expect(settings.deviceId, isNull);
      expect(settings.pushNotificationsEnabled, isFalse);
      expect(settings.hasSeenFreeGamesNotificationPrompt, isFalse);
      expect(settings.notifyFreeGames, isTrue);
      expect(settings.notifySales, isTrue);
      expect(settings.notifyReleases, isFalse);
      expect(settings.notifyFollowedUpdates, isTrue);
    });

    test(
      'saveSettings round-trips mobile notification and region fields',
      () async {
        final service = SettingsService();
        const newSettings = AppSettings(
          country: 'ES',
          deviceId: 'dev-123',
          pushNotificationsEnabled: true,
          hasSeenFreeGamesNotificationPrompt: true,
          notifyFreeGames: true,
          notifySales: false,
          notifyReleases: true,
          notifyFollowedUpdates: false,
        );

        await service.saveSettings(newSettings);
        final loaded = await service.loadSettings();

        expect(loaded.country, 'ES');
        expect(loaded.deviceId, 'dev-123');
        expect(loaded.pushNotificationsEnabled, isTrue);
        expect(loaded.hasSeenFreeGamesNotificationPrompt, isTrue);
        expect(loaded.notifyFreeGames, isTrue);
        expect(loaded.notifySales, isFalse);
        expect(loaded.notifyReleases, isTrue);
        expect(loaded.notifyFollowedUpdates, isFalse);
      },
    );

    test('copyWith can clear nullable deviceId and preserves when omitted', () {
      const settings = AppSettings(deviceId: 'dev-123', country: 'DE');

      final cleared = settings.copyWith(deviceId: null);
      expect(cleared.deviceId, isNull);
      expect(cleared.country, 'DE');

      final updated = settings.copyWith(notifyReleases: true);
      expect(updated.deviceId, 'dev-123');
      expect(updated.notifyReleases, isTrue);
    });

    test('saveSettings persists settings JSON', () async {
      final service = SettingsService();
      const newSettings = AppSettings(
        country: 'FR',
        pushNotificationsEnabled: true,
        notifyReleases: true,
      );

      await service.saveSettings(newSettings);

      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString('app_settings');
      expect(jsonString, isNotNull);
      expect(jsonString, contains('"country":"FR"'));
      expect(jsonString, contains('"pushNotificationsEnabled":true'));
      expect(jsonString, contains('"notifyReleases":true'));
    });

    test('loadSettings handles corrupted json gracefully', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_settings', '{ corrupted json ');

      final service = SettingsService();
      final settings = await service.loadSettings();

      expect(settings.country, 'US');
      expect(settings.notifyFreeGames, isTrue);
    });
  });
}

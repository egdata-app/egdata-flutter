import 'package:flutter/widgets.dart';

import '../models/settings.dart';
import 'settings_service.dart';

/// Reactive controller for loading, updating, and persisting [AppSettings]
/// across the egdata.app widget tree.
class AppSettingsController extends ChangeNotifier {
  final SettingsService _settingsService;

  AppSettings _settings;
  bool _isLoaded = false;

  AppSettingsController({
    SettingsService? settingsService,
    AppSettings initialSettings = const AppSettings(),
  }) : _settingsService = settingsService ?? SettingsService(),
       _settings = initialSettings;

  AppSettings get settings => _settings;
  String get country => _settings.country;
  bool get isLoaded => _isLoaded;

  /// Loads persisted [AppSettings] from storage and notifies listeners.
  Future<AppSettings> load() async {
    final loaded = await _settingsService.loadSettings();
    _settings = loaded;
    _isLoaded = true;
    notifyListeners();
    return _settings;
  }

  /// Replaces the current [AppSettings], notifies listeners, and persists them.
  Future<void> updateSettings(AppSettings next) async {
    if (next == _settings && _isLoaded) return;
    _settings = next;
    _isLoaded = true;
    notifyListeners();
    await _settingsService.saveSettings(next);
  }

  /// Transforms the current [AppSettings] and persists the result.
  Future<void> update(AppSettings Function(AppSettings current) transform) {
    return updateSettings(transform(_settings));
  }

  /// Updates the active storefront country code (e.g., `US`, `GB`, `DE`).
  Future<void> setCountry(String country) async {
    final normalized = country.trim().toUpperCase();
    if (normalized.isEmpty || normalized == _settings.country) return;
    await updateSettings(_settings.copyWith(country: normalized));
  }
}

/// Inherited scope exposing [AppSettingsController] so screens and widgets can
/// reactively read `country` and update settings.
class AppSettingsScope extends InheritedNotifier<AppSettingsController> {
  const AppSettingsScope({
    super.key,
    required AppSettingsController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Returns the nearest [AppSettingsController] and subscribes to updates.
  static AppSettingsController of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    if (scope == null || scope.notifier == null) {
      throw FlutterError(
        'AppSettingsScope.of() called with a context that does not contain '
        'an AppSettingsScope.',
      );
    }
    return scope.notifier!;
  }

  /// Returns the nearest [AppSettingsController] if present, subscribing to updates.
  static AppSettingsController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppSettingsScope>()
        ?.notifier;
  }

  /// Convenience accessor for the active country code, defaulting to `'US'`.
  static String countryOf(BuildContext context) {
    return maybeOf(context)?.country ?? 'US';
  }
}

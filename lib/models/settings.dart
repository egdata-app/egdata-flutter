const Object _unset = Object();

/// Mobile application settings for egdata.app.
class AppSettings {
  final String country;
  // Auto-generated UUID for push registration / API identification.
  final String? deviceId;
  final bool pushNotificationsEnabled;
  final bool hasSeenFreeGamesNotificationPrompt;
  final bool notifyFreeGames;
  final bool notifyReleases;
  final bool notifySales;
  final bool notifyFollowedUpdates;

  const AppSettings({
    this.country = 'US',
    this.deviceId,
    this.pushNotificationsEnabled = false,
    this.hasSeenFreeGamesNotificationPrompt = false,
    this.notifyFreeGames = true,
    this.notifyReleases = false,
    this.notifySales = true,
    this.notifyFollowedUpdates = true,
  });

  AppSettings copyWith({
    String? country,
    Object? deviceId = _unset,
    bool? pushNotificationsEnabled,
    bool? hasSeenFreeGamesNotificationPrompt,
    bool? notifyFreeGames,
    bool? notifyReleases,
    bool? notifySales,
    bool? notifyFollowedUpdates,
  }) {
    return AppSettings(
      country: country ?? this.country,
      deviceId: identical(deviceId, _unset)
          ? this.deviceId
          : deviceId as String?,
      pushNotificationsEnabled:
          pushNotificationsEnabled ?? this.pushNotificationsEnabled,
      hasSeenFreeGamesNotificationPrompt:
          hasSeenFreeGamesNotificationPrompt ??
          this.hasSeenFreeGamesNotificationPrompt,
      notifyFreeGames: notifyFreeGames ?? this.notifyFreeGames,
      notifyReleases: notifyReleases ?? this.notifyReleases,
      notifySales: notifySales ?? this.notifySales,
      notifyFollowedUpdates:
          notifyFollowedUpdates ?? this.notifyFollowedUpdates,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'country': country,
      'deviceId': deviceId,
      'pushNotificationsEnabled': pushNotificationsEnabled,
      'hasSeenFreeGamesNotificationPrompt': hasSeenFreeGamesNotificationPrompt,
      'notifyFreeGames': notifyFreeGames,
      'notifyReleases': notifyReleases,
      'notifySales': notifySales,
      'notifyFollowedUpdates': notifyFollowedUpdates,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      country: (json['country'] as String?) ?? 'US',
      deviceId: json['deviceId'] as String?,
      pushNotificationsEnabled:
          (json['pushNotificationsEnabled'] as bool?) ?? false,
      hasSeenFreeGamesNotificationPrompt:
          (json['hasSeenFreeGamesNotificationPrompt'] as bool?) ?? false,
      notifyFreeGames: (json['notifyFreeGames'] as bool?) ?? true,
      notifyReleases: (json['notifyReleases'] as bool?) ?? false,
      notifySales: (json['notifySales'] as bool?) ?? true,
      notifyFollowedUpdates: (json['notifyFollowedUpdates'] as bool?) ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.country == country &&
        other.deviceId == deviceId &&
        other.pushNotificationsEnabled == pushNotificationsEnabled &&
        other.hasSeenFreeGamesNotificationPrompt ==
            hasSeenFreeGamesNotificationPrompt &&
        other.notifyFreeGames == notifyFreeGames &&
        other.notifyReleases == notifyReleases &&
        other.notifySales == notifySales &&
        other.notifyFollowedUpdates == notifyFollowedUpdates;
  }

  @override
  int get hashCode => Object.hash(
    country,
    deviceId,
    pushNotificationsEnabled,
    hasSeenFreeGamesNotificationPrompt,
    notifyFreeGames,
    notifyReleases,
    notifySales,
    notifyFollowedUpdates,
  );
}

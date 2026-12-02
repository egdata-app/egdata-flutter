import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/analytics_service.dart';
import '../services/api_service.dart';
import '../services/app_settings_scope.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../utils/country_utils.dart';

/// Fallback list of storefront countries when the `/countries` endpoint cannot
/// be reached.
const List<String> _fallbackCountryCodes = [
  'US',
  'GB',
  'CA',
  'DE',
  'FR',
  'ES',
  'IT',
  'NL',
  'PL',
  'SE',
  'NO',
  'DK',
  'CH',
  'AU',
  'NZ',
  'JP',
  'KR',
  'BR',
  'MX',
  'AR',
  'CL',
  'CO',
  'IN',
  'TR',
  'UA',
  'ZA',
  'SA',
  'AE',
  'SG',
  'HK',
  'TW',
  'ID',
  'TH',
  'PH',
  'MY',
  'VN',
];

/// Maps ISO-3166 alpha-2 country codes to their typical storefront currency.
const Map<String, String> _countryCurrencyMap = {
  'US': 'USD',
  'PR': 'USD',
  'EC': 'USD',
  'SV': 'USD',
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
  'PE': 'PEN',
  'UY': 'UYU',
  'TR': 'TRY',
  'UA': 'UAH',
  'PL': 'PLN',
  'CZ': 'CZK',
  'HU': 'HUF',
  'RO': 'RON',
  'BG': 'BGN',
  'SE': 'SEK',
  'NO': 'NOK',
  'DK': 'DKK',
  'IS': 'ISK',
  'CH': 'CHF',
  'ZA': 'ZAR',
  'SA': 'SAR',
  'AE': 'AED',
  'QA': 'QAR',
  'KW': 'KWD',
  'IL': 'ILS',
  'EG': 'EGP',
  'KZ': 'KZT',
  // Eurozone
  'AD': 'EUR',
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
  'MC': 'EUR',
  'MT': 'EUR',
  'NL': 'EUR',
  'PT': 'EUR',
  'SI': 'EUR',
  'SK': 'EUR',
  'SM': 'EUR',
  'VA': 'EUR',
};

String _currencyForCountry(String countryCode) {
  return _countryCurrencyMap[countryCode.toUpperCase()] ?? 'USD';
}

/// In-memory cache of `/v1/countries` so opening the country sheet is instant.
List<String>? _cachedCountryCodes;

/// Opens a searchable storefront region & currency picker bottom sheet and
/// updates [AppSettingsScope] when the user picks a country.
Future<void> showCountryPickerSheet(
  BuildContext context, {
  ApiService? apiService,
}) async {
  final settingsController = AppSettingsScope.maybeOf(context);
  final currentCountry = settingsController?.country ?? 'US';

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => _CountryPickerSheet(
      currentCountry: currentCountry,
      apiService: apiService,
      onSelected: (countryCode) async {
        if (settingsController != null) {
          await settingsController.setCountry(countryCode);
        }
        await AnalyticsService().setUserCountry(countryCode);
      },
    ),
  );
}

class _CountryPickerSheet extends StatefulWidget {
  final String currentCountry;
  final ApiService? apiService;
  final Future<void> Function(String countryCode) onSelected;

  const _CountryPickerSheet({
    required this.currentCountry,
    this.apiService,
    required this.onSelected,
  });

  @override
  State<_CountryPickerSheet> createState() => _CountryPickerSheetState();
}

class _CountryPickerSheetState extends State<_CountryPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  late List<String> _availableCodes;
  bool _isLoading = false;
  ApiService? _ownedApiService;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _availableCodes = _cachedCountryCodes ?? _fallbackCountryCodes;
    _searchController.addListener(() {
      if (mounted) {
        setState(() => _query = _searchController.text.trim());
      }
    });
    if (_cachedCountryCodes == null) {
      _loadCountries();
    }
  }

  Future<void> _loadCountries() async {
    setState(() => _isLoading = true);
    try {
      final api = widget.apiService ?? (_ownedApiService ??= ApiService());
      final fetched = await api.getCountries();
      if (fetched.isNotEmpty) {
        final unique = fetched
            .map((c) => c.toUpperCase())
            .where((c) => CountryUtils.getCountry(c) != null)
            .toSet()
            .toList();
        unique.sort(
          (a, b) => CountryUtils.getCountryName(
            a,
          ).compareTo(CountryUtils.getCountryName(b)),
        );
        _cachedCountryCodes = unique;
        if (mounted) {
          setState(() {
            _availableCodes = unique;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('CountryPicker: failed to fetch countries: $e');
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _ownedApiService?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lowerQuery = _query.toLowerCase();
    final countries =
        CountryUtils.getCountriesForCodes(_availableCodes).where((c) {
          if (lowerQuery.isEmpty) return true;
          final currency = _currencyForCountry(c.code).toLowerCase();
          return c.name.toLowerCase().contains(lowerQuery) ||
              c.code.toLowerCase().contains(lowerQuery) ||
              currency.contains(lowerQuery);
        }).toList()..sort((a, b) {
          // Keep currently selected country at top when not searching
          if (lowerQuery.isEmpty) {
            if (a.code == widget.currentCountry) return -1;
            if (b.code == widget.currentCountry) return 1;
          }
          return a.name.compareTo(b.name);
        });

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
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
              children: [
                // Handle
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderLight,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),

                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(
                            AppColors.radiusSmall,
                          ),
                        ),
                        child: const Icon(
                          Icons.public_rounded,
                          color: AppColors.primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Region & Currency',
                              style: AppTypography.display(
                                17,
                                weight: FontWeight.w700,
                                color: AppColors.foreground,
                              ),
                            ),
                            Text(
                              'Storefront pricing follows your selected country',
                              style: AppTypography.body(
                                12,
                                color: AppColors.mutedForeground,
                              ),
                            ),
                          ],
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

                // Search input
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    style: AppTypography.body(14, color: AppColors.foreground),
                    decoration: InputDecoration(
                      hintText: 'Search country, code, or currency...',
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppColors.mutedForeground,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: _searchController.clear,
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.mutedForeground,
                              ),
                            )
                          : _isLoading
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),

                Divider(height: 1, color: AppColors.borderHairline),

                // Country list
                Expanded(
                  child: countries.isEmpty
                      ? Center(
                          child: Text(
                            'No matching countries',
                            style: AppTypography.body(
                              14,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          itemCount: countries.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (context, index) {
                            final country = countries[index];
                            final isSelected =
                                country.code == widget.currentCountry;
                            final currency = _currencyForCountry(country.code);

                            return Material(
                              color: isSelected
                                  ? AppColors.primary.withValues(alpha: 0.14)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(
                                AppColors.radiusSmall,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () async {
                                  await widget.onSelected(country.code);
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      AppColors.radiusSmall,
                                    ),
                                    border: isSelected
                                        ? Border.all(
                                            color: AppColors.primary.withValues(
                                              alpha: 0.45,
                                            ),
                                          )
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        country.flag,
                                        style: const TextStyle(fontSize: 20),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          country.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.body(
                                            14,
                                            weight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: isSelected
                                                ? AppColors.primaryLight
                                                : AppColors.foreground,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.muted,
                                          borderRadius: BorderRadius.circular(
                                            AppColors.radiusXs,
                                          ),
                                        ),
                                        child: Text(
                                          '${country.code} · $currency',
                                          style: AppTypography.mono(
                                            11,
                                            color: AppColors.mutedForeground,
                                          ),
                                        ),
                                      ),
                                      if (isSelected) ...[
                                        const SizedBox(width: 8),
                                        const Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: AppColors.primary,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Mobile settings screen for egdata.app.
class SettingsPage extends StatefulWidget {
  final PushService? pushService;
  final ApiService? apiService;
  final String appVersion;

  const SettingsPage({
    super.key,
    this.pushService,
    this.apiService,
    this.appVersion = '1.4.0',
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _notificationChannel = MethodChannel(
    'com.ignacioaldama.egdata/notification',
  );

  PushSubscriptionState? _pushState;
  bool _isTogglingPush = false;
  final Set<String> _busyTopics = {};
  String? _pushError;
  bool _isTestingNotification = false;

  String? _resolvedCountry;
  String? _resolvedCurrency;

  @override
  void initState() {
    super.initState();
    _loadPushState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final country = AppSettingsScope.countryOf(context);
    if (_resolvedCountry != country) {
      _resolvedCountry = country;
      _resolvedCurrency = _currencyForCountry(country);
      _fetchRegionCurrency(country);
    }
  }

  Future<void> _fetchRegionCurrency(String country) async {
    final api = widget.apiService;
    if (api == null) return;
    try {
      final region = await api.getRegion(country);
      if (mounted &&
          _resolvedCountry == country &&
          region.currencyCode.isNotEmpty) {
        setState(() => _resolvedCurrency = region.currencyCode.toUpperCase());
      }
    } catch (_) {
      // Fallback static map already applied.
    }
  }

  Future<void> _loadPushState() async {
    final pushService = widget.pushService;
    if (pushService == null) return;
    try {
      final state = await pushService.getSubscriptionState();
      if (mounted) {
        setState(() => _pushState = state);
      }
    } catch (e) {
      debugPrint('SettingsPage: failed to read push state: $e');
    }
  }

  Future<void> _toggleMasterPush(bool enable) async {
    final pushService = widget.pushService;
    if (pushService == null || _isTogglingPush) return;

    final settingsController = AppSettingsScope.of(context);
    final current = settingsController.settings;

    setState(() {
      _isTogglingPush = true;
      _pushError = null;
    });

    try {
      if (enable) {
        final desiredTopics = <String>[
          if (current.notifyFreeGames) PushTopics.freeGames,
          if (current.notifySales) PushTopics.sales,
          if (current.notifyReleases) PushTopics.releases,
        ];
        if (desiredTopics.isEmpty) {
          desiredTopics.add(PushTopics.freeGames);
        }

        final result = await pushService.subscribe(topics: desiredTopics);
        if (!mounted) return;

        if (result.success) {
          await settingsController.update(
            (s) => s.copyWith(
              pushNotificationsEnabled: true,
              notifyFreeGames: desiredTopics.contains(PushTopics.freeGames),
              notifySales: desiredTopics.contains(PushTopics.sales),
              notifyReleases: desiredTopics.contains(PushTopics.releases),
            ),
          );
          await _loadPushState();
        } else {
          setState(() => _pushError = result.error ?? 'Failed to enable push');
        }
      } else {
        final result = await pushService.unsubscribe();
        if (!mounted) return;

        if (result.success) {
          await settingsController.update(
            (s) => s.copyWith(pushNotificationsEnabled: false),
          );
          setState(() {
            _pushState = PushSubscriptionState(isSubscribed: false, topics: []);
          });
        } else {
          setState(() => _pushError = result.error ?? 'Failed to disable push');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isTogglingPush = false);
      }
    }
  }

  Future<void> _toggleTopic(String topic, bool enabled) async {
    final pushService = widget.pushService;
    if (pushService == null || _busyTopics.contains(topic)) return;

    final settingsController = AppSettingsScope.of(context);

    setState(() {
      _busyTopics.add(topic);
      _pushError = null;
    });

    try {
      final result = await pushService.setTopicEnabled(topic, enabled);
      if (!mounted) return;

      if (result.success) {
        await settingsController.update((s) {
          return s.copyWith(
            pushNotificationsEnabled: enabled
                ? true
                : s.pushNotificationsEnabled,
            notifyFreeGames: topic == PushTopics.freeGames
                ? enabled
                : s.notifyFreeGames,
            notifySales: topic == PushTopics.sales ? enabled : s.notifySales,
            notifyReleases: topic == PushTopics.releases
                ? enabled
                : s.notifyReleases,
          );
        });
        await _loadPushState();
      } else {
        setState(
          () => _pushError = result.error ?? 'Failed to update notification',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busyTopics.remove(topic));
      }
    }
  }

  Future<void> _testNotification() async {
    if (!Platform.isAndroid || _isTestingNotification) return;

    setState(() => _isTestingNotification = true);
    try {
      const testOfferId = '9064fdd49de04718abe631788ad5a759';
      await _notificationChannel.invokeMethod('testFreeGameNotification', {
        'offerId': testOfferId,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Test notification dispatched')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send test notification: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isTestingNotification = false);
      }
    }
  }

  Future<void> _openExternalUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsController = AppSettingsScope.of(context);
    final settings = settingsController.settings;
    final country = settings.country.toUpperCase();
    final countryName = CountryUtils.getCountryName(country);
    final countryFlag = CountryUtils.getCountryFlag(country);
    final currency = _resolvedCurrency ?? _currencyForCountry(country);

    final pushService = widget.pushService;
    final isPushAvailable = pushService?.isAvailable ?? false;
    final isPushSubscribed = _pushState?.isSubscribed ?? false;
    final activeTopics = _pushState?.topics ?? const <String>[];

    final freeGamesEnabled = isPushSubscribed
        ? activeTopics.contains(PushTopics.freeGames)
        : false;
    final salesEnabled = isPushSubscribed
        ? activeTopics.contains(PushTopics.sales)
        : false;
    final releasesEnabled = isPushSubscribed
        ? activeTopics.contains(PushTopics.releases)
        : false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: EgdataAmbientCanvas(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
            children: [
              // Region & Currency
              _SectionTitle(label: 'REGION & CURRENCY'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  _SettingsTapTile(
                    icon: Icons.public_rounded,
                    iconColor: AppColors.primary,
                    title: 'Storefront Country',
                    subtitle: 'Pricing, discounts, and regional availability',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.muted,
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusPill,
                            ),
                            border: Border.all(color: AppColors.borderHairline),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (countryFlag.isNotEmpty) ...[
                                Text(
                                  countryFlag,
                                  style: const TextStyle(fontSize: 14),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                '$country · $currency',
                                style: AppTypography.mono(
                                  11.5,
                                  weight: FontWeight.w600,
                                  color: AppColors.foreground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: AppColors.mutedForeground,
                        ),
                      ],
                    ),
                    onTap: () => showCountryPickerSheet(
                      context,
                      apiService: widget.apiService,
                    ),
                  ),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: AppColors.mutedForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Active storefront: $countryName ($currency)',
                            style: AppTypography.body(
                              12,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // Notifications
              _SectionTitle(label: 'NOTIFICATIONS'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  if (!isPushAvailable)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(
                                AppColors.radiusSmall,
                              ),
                            ),
                            child: const Icon(
                              Icons.notifications_off_outlined,
                              size: 18,
                              color: AppColors.amber,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Push Alerts Unavailable',
                                  style: AppTypography.body(
                                    14,
                                    weight: FontWeight.w600,
                                    color: AppColors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Push notifications are not available on this device configuration.',
                                  style: AppTypography.body(
                                    12.5,
                                    color: AppColors.mutedForeground,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    _SettingsSwitchTile(
                      icon: Icons.notifications_active_rounded,
                      iconColor: AppColors.primary,
                      title: 'Push Notifications',
                      subtitle: isPushSubscribed
                          ? 'Receiving real-time alerts from egdata.app'
                          : 'Enable alerts for freebies, sales, and followed games',
                      value: isPushSubscribed,
                      loading: _isTogglingPush,
                      onChanged: _toggleMasterPush,
                    ),
                    if (_pushError != null) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.destructive.withValues(
                              alpha: 0.12,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSmall,
                            ),
                            border: Border.all(
                              color: AppColors.destructive.withValues(
                                alpha: 0.35,
                              ),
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
                                  _pushError!,
                                  style: AppTypography.body(
                                    12,
                                    color: AppColors.destructive,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    Divider(height: 1, color: AppColors.borderSubtle),
                    _SettingsSwitchTile(
                      icon: Icons.card_giftcard_rounded,
                      iconColor: AppColors.emeraldLight,
                      title: 'Free Games',
                      subtitle: 'Weekly Epic Games Store giveaways',
                      value: freeGamesEnabled,
                      loading: _busyTopics.contains(PushTopics.freeGames),
                      onChanged: (value) =>
                          _toggleTopic(PushTopics.freeGames, value),
                    ),
                    Divider(height: 1, color: AppColors.borderSubtle),
                    _SettingsSwitchTile(
                      icon: Icons.local_offer_rounded,
                      iconColor: AppColors.primaryLight,
                      title: 'Sales & Price Drops',
                      subtitle: 'Major store-wide sales and price drops',
                      value: salesEnabled,
                      loading: _busyTopics.contains(PushTopics.sales),
                      onChanged: (value) =>
                          _toggleTopic(PushTopics.sales, value),
                    ),
                    Divider(height: 1, color: AppColors.borderSubtle),
                    _SettingsSwitchTile(
                      icon: Icons.rocket_launch_rounded,
                      iconColor: AppColors.amber,
                      title: 'New Releases',
                      subtitle: 'Notable launches on the Epic Games Store',
                      value: releasesEnabled,
                      loading: _busyTopics.contains(PushTopics.releases),
                      onChanged: (value) =>
                          _toggleTopic(PushTopics.releases, value),
                    ),
                  ],
                ],
              ),

              // Developer / Debug section (strictly debug builds only)
              if (kDebugMode) ...[
                const SizedBox(height: 22),
                _SectionTitle(label: 'DEVELOPER'),
                const SizedBox(height: 8),
                _SettingsCard(
                  children: [
                    if (Platform.isAndroid) ...[
                      _SettingsTapTile(
                        icon: Icons.bug_report_rounded,
                        iconColor: AppColors.amber,
                        title: 'Test Free Game Notification',
                        subtitle:
                            'Dispatch a sample rich notification via Android channel',
                        trailing: _isTestingNotification
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.send_rounded,
                                size: 18,
                                color: AppColors.primary,
                              ),
                        onTap: _testNotification,
                      ),
                      Divider(height: 1, color: AppColors.borderSubtle),
                    ],
                    _SettingsTapTile(
                      icon: Icons.key_rounded,
                      iconColor: AppColors.mutedForeground,
                      title: 'FCM Token',
                      subtitle: pushService?.fcmToken != null
                          ? '${pushService!.fcmToken!.substring(0, pushService.fcmToken!.length.clamp(0, 28))}...'
                          : 'No token available',
                      trailing: const Icon(
                        Icons.copy_rounded,
                        size: 17,
                        color: AppColors.mutedForeground,
                      ),
                      onTap: () {
                        final token = pushService?.fcmToken;
                        if (token == null || token.isEmpty) return;
                        Clipboard.setData(ClipboardData(text: token));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('FCM token copied to clipboard'),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: AppColors.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Subscribed Topics (${activeTopics.length})',
                            style: AppTypography.body(
                              12,
                              weight: FontWeight.w600,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            activeTopics.isEmpty
                                ? 'None'
                                : activeTopics.join(', '),
                            style: AppTypography.mono(
                              11,
                              color: AppColors.foreground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 22),

              // About
              _SectionTitle(label: 'ABOUT'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            'assets/logo.png',
                            width: 44,
                            height: 44,
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'egdata.app',
                                style: AppTypography.display(
                                  18,
                                  weight: FontWeight.w700,
                                  color: AppColors.foreground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Version ${widget.appVersion}',
                                style: AppTypography.mono(
                                  12,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  _SettingsTapTile(
                    icon: Icons.language_rounded,
                    iconColor: AppColors.primary,
                    title: 'Visit egdata.app',
                    subtitle: 'https://egdata.app',
                    trailing: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: AppColors.mutedForeground,
                    ),
                    onTap: () => _openExternalUrl('https://egdata.app'),
                  ),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  _SettingsTapTile(
                    icon: Icons.privacy_tip_outlined,
                    iconColor: AppColors.mutedForeground,
                    title: 'Privacy Policy',
                    subtitle: 'How egdata.app handles your data',
                    trailing: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: AppColors.mutedForeground,
                    ),
                    onTap: () => _openExternalUrl('https://egdata.app/privacy'),
                  ),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  _SettingsTapTile(
                    icon: Icons.gavel_rounded,
                    iconColor: AppColors.mutedForeground,
                    title: 'Fair Use & Attribution',
                    subtitle: 'Independent database — not affiliated with Epic',
                    trailing: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: AppColors.mutedForeground,
                    ),
                    onTap: () => _openExternalUrl('https://egdata.app/about'),
                  ),
                ],
              ),

              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  'egdata.app is an independent Epic Games Store database and price tracker and is not affiliated with or endorsed by Epic Games, Inc.',
                  textAlign: TextAlign.center,
                  style: AppTypography.body(
                    11.5,
                    color: AppColors.textMuted,
                    height: 1.45,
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

class _SectionTitle extends StatelessWidget {
  final String label;

  const _SectionTitle({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: AppTypography.body(
          11.5,
          weight: FontWeight.w700,
          color: AppColors.mutedForeground,
        ).copyWith(letterSpacing: 0.9),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _SettingsTapTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  const _SettingsTapTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                ),
                child: Icon(icon, size: 19, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.body(
                        14.5,
                        weight: FontWeight.w600,
                        color: AppColors.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        12,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final bool loading;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    this.loading = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
            ),
            child: Icon(icon, size: 19, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.body(
                    14.5,
                    weight: FontWeight.w600,
                    color: AppColors.foreground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTypography.body(
                    12,
                    color: AppColors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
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

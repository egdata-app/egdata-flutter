import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/wear_service.dart';
import '../theme/app_theme.dart';

/// A widget that shows a bottom sheet prompting users to install the egdata.app
/// companion app on their Wear OS watch when connected.
class WearInstallPrompt extends StatefulWidget {
  const WearInstallPrompt({super.key});

  @override
  State<WearInstallPrompt> createState() => _WearInstallPromptState();
}

class _WearInstallPromptState extends State<WearInstallPrompt> {
  static const _dismissedDevicesKey = 'wear_install_dismissed_devices';

  final _wearService = WearService();
  bool _hasChecked = false;
  bool _sheetShown = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 500), _checkWearDevices);
  }

  Future<Set<String>> _getDismissedDevices() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_dismissedDevicesKey) ?? [];
    return list.toSet();
  }

  Future<void> _addDismissedDevice(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_dismissedDevicesKey) ?? [];
    if (!list.contains(deviceId)) {
      list.add(deviceId);
      await prefs.setStringList(_dismissedDevicesKey, list);
    }
  }

  Future<void> _checkWearDevices() async {
    if (!_wearService.isAvailable || _hasChecked || _sheetShown) return;
    _hasChecked = true;

    final devices = await _wearService.getDevicesNeedingApp();
    if (devices.isEmpty || !mounted) return;

    final dismissedIds = await _getDismissedDevices();
    final eligibleDevices = devices
        .where((device) => !dismissedIds.contains(device.id))
        .toList();

    if (eligibleDevices.isNotEmpty && mounted) {
      _sheetShown = true;
      _showInstallSheet(eligibleDevices.first);
    }
  }

  void _showInstallSheet(WearDevice device) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      builder: (context) => _WearInstallSheet(
        device: device,
        wearService: _wearService,
        onDismiss: () => _addDismissedDevice(device.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class _WearInstallSheet extends StatefulWidget {
  final WearDevice device;
  final WearService wearService;
  final VoidCallback onDismiss;

  const _WearInstallSheet({
    required this.device,
    required this.wearService,
    required this.onDismiss,
  });

  @override
  State<_WearInstallSheet> createState() => _WearInstallSheetState();
}

class _WearInstallSheetState extends State<_WearInstallSheet> {
  bool _isInstalling = false;

  Future<void> _installOnWatch() async {
    developer.log(
      'Install button tapped for device: ${widget.device}',
      name: 'WearInstallPrompt',
    );

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final deviceName = widget.device.displayName;
    final deviceId = widget.device.id;

    setState(() => _isInstalling = true);

    final success = await widget.wearService.openPlayStoreOnWatch(deviceId);

    if (mounted) {
      setState(() => _isInstalling = false);

      if (success) {
        navigator.pop();
        scaffoldMessenger.showSnackBar(
          SnackBar(content: Text('Opening Play Store on $deviceName...')),
        );
      } else {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Failed to open Play Store on watch. This may not work on emulators.',
            ),
            backgroundColor: AppColors.destructive,
            duration: Duration(seconds: 4),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.popover,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.borderHairline, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderLight,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
              child: Column(
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.primary.withValues(alpha: 0.22),
                          AppColors.primary.withValues(alpha: 0.06),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.primary.withValues(alpha: 0.16),
                        ),
                        child: const Icon(
                          IconsaxPlusBold.watch,
                          color: AppColors.primary,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    widget.device.displayName,
                    style: AppTypography.display(
                      19,
                      weight: FontWeight.w700,
                      color: AppColors.foreground,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Install egdata.app on your watch to get free game alerts right on your wrist.',
                    style: AppTypography.body(
                      13.5,
                      color: AppColors.mutedForeground,
                      height: 1.45,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isInstalling ? null : _installOnWatch,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      child: _isInstalling
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppColors.primaryForeground,
                                ),
                              ),
                            )
                          : const Text('Install on Watch'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      widget.onDismiss();
                      Navigator.pop(context);
                    },
                    child: Text(
                      'Not now',
                      style: AppTypography.body(
                        13.5,
                        weight: FontWeight.w500,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/country_utils.dart';

/// Sticky glass top bar for the egdata.app mobile shell.
///
/// Displays the `egdata.app` emblem and lowercase wordmark on the left, and a
/// tappable Country selector pill + Settings gear button on the right.
class EgdataTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String countryCode;
  final VoidCallback? onCountryTap;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onLogoTap;
  final List<Widget>? extraActions;

  const EgdataTopBar({
    super.key,
    required this.countryCode,
    this.onCountryTap,
    this.onSettingsTap,
    this.onLogoTap,
    this.extraActions,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final normalizedCode = countryCode.toUpperCase();
    final flag = CountryUtils.getCountryFlag(normalizedCode);
    final countryName = CountryUtils.getCountryName(normalizedCode);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.88),
            border: Border(
              bottom: BorderSide(color: AppColors.borderHairline, width: 1),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    // Brand emblem + wordmark
                    Semantics(
                      label: 'egdata.app',
                      button: onLogoTap != null,
                      child: InkWell(
                        onTap: onLogoTap,
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusSmall,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 6,
                            horizontal: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.asset(
                                  'assets/logo.png',
                                  width: 26,
                                  height: 26,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Text(
                                'egdata.app',
                                style: AppTypography.display(
                                  18,
                                  weight: FontWeight.w700,
                                  color: AppColors.foreground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (extraActions != null) ...extraActions!,
                    // Country selector pill
                    Semantics(
                      button: true,
                      label: 'Store region $countryName ($normalizedCode)',
                      child: Tooltip(
                        message: 'Change store country ($countryName)',
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: onCountryTap,
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusPill,
                            ),
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.cardTranslucent,
                                borderRadius: BorderRadius.circular(
                                  AppColors.radiusPill,
                                ),
                                border: Border.all(
                                  color: AppColors.borderHairline,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (flag.isNotEmpty) ...[
                                    Text(
                                      flag,
                                      style: const TextStyle(fontSize: 15),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Text(
                                    normalizedCode,
                                    style: AppTypography.mono(
                                      12,
                                      weight: FontWeight.w600,
                                      color: AppColors.foreground,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: AppColors.mutedForeground,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Settings gear button
                    Semantics(
                      button: true,
                      label: 'Settings',
                      child: Tooltip(
                        message: 'Settings',
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: onSettingsTap,
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSmall,
                            ),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppColors.cardTranslucent,
                                borderRadius: BorderRadius.circular(
                                  AppColors.radiusSmall,
                                ),
                                border: Border.all(
                                  color: AppColors.borderHairline,
                                ),
                              ),
                              child: const Icon(
                                Icons.settings_outlined,
                                size: 19,
                                color: AppColors.foreground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

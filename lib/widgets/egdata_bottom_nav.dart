import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/app_page.dart';
import '../theme/app_theme.dart';

/// Dark translucent bottom navigation bar for the egdata.app mobile shell.
///
/// Designed to live inside `Scaffold.bottomNavigationBar` so modals and bottom
/// sheets naturally overlay it. Renders 4 labeled destinations with clear
/// accessibility semantics and primary-tinted active state.
class EgdataBottomNav extends StatelessWidget {
  final AppPage currentPage;
  final ValueChanged<AppPage> onPageSelected;

  /// Optional count badge shown on the Following tab.
  final int? followingBadgeCount;

  const EgdataBottomNav({
    super.key,
    required this.currentPage,
    required this.onPageSelected,
    this.followingBadgeCount,
  });

  static const List<_NavDestination> _destinations = [
    _NavDestination(
      page: AppPage.dashboard,
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    _NavDestination(
      page: AppPage.browse,
      label: 'Browse',
      icon: Icons.explore_outlined,
      activeIcon: Icons.explore_rounded,
    ),
    _NavDestination(
      page: AppPage.freeGames,
      label: 'Freebies',
      icon: Icons.card_giftcard_outlined,
      activeIcon: Icons.card_giftcard_rounded,
    ),
    _NavDestination(
      page: AppPage.following,
      label: 'Following',
      icon: Icons.bookmark_outline_rounded,
      activeIcon: Icons.bookmark_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.popover.withValues(alpha: 0.92),
            border: Border(
              top: BorderSide(color: AppColors.borderHairline, width: 1),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: _destinations.map((dest) {
                  final isActive = currentPage == dest.page;
                  final badgeCount = dest.page == AppPage.following
                      ? followingBadgeCount
                      : null;
                  return Expanded(
                    child: _NavTabButton(
                      destination: dest,
                      isActive: isActive,
                      badgeCount: badgeCount,
                      onTap: () => onPageSelected(dest.page),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavDestination {
  final AppPage page;
  final String label;
  final IconData icon;
  final IconData activeIcon;

  const _NavDestination({
    required this.page,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class _NavTabButton extends StatelessWidget {
  final _NavDestination destination;
  final bool isActive;
  final int? badgeCount;
  final VoidCallback onTap;

  const _NavTabButton({
    required this.destination,
    required this.isActive,
    required this.onTap,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primary : AppColors.mutedForeground;

    return Semantics(
      button: true,
      selected: isActive,
      label: destination.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        splashColor: AppColors.primary.withValues(alpha: 0.14),
        highlightColor: AppColors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.primary.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      isActive ? destination.activeIcon : destination.icon,
                      size: 22,
                      color: color,
                    ),
                    if (badgeCount != null && badgeCount! > 0)
                      Positioned(
                        top: -4,
                        right: -10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusPill,
                            ),
                          ),
                          constraints: const BoxConstraints(minWidth: 16),
                          child: Text(
                            badgeCount! > 99 ? '99+' : '$badgeCount',
                            textAlign: TextAlign.center,
                            style: AppTypography.body(
                              9,
                              weight: FontWeight.w700,
                              color: AppColors.primaryForeground,
                              tabularFigures: true,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body(
                  11,
                  weight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

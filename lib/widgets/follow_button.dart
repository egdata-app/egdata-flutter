import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Follow / Unfollow button matching the egdata.app Material 3 button theme.
///
/// Renders at a consistent `44px` height so it pairs cleanly alongside primary
/// CTA buttons. When [isFollowing] is true and [onTopicsPressed] is provided,
/// also displays a visible companion notification bell button so alert topic
/// customization is immediately discoverable (no hidden long-press required).
class FollowButton extends StatelessWidget {
  final bool isFollowing;
  final VoidCallback onToggle;
  final VoidCallback? onLongPress;
  final VoidCallback? onTopicsPressed;
  final bool isLoading;
  final bool compact;

  const FollowButton({
    super.key,
    required this.isFollowing,
    required this.onToggle,
    this.onLongPress,
    this.onTopicsPressed,
    this.isLoading = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final showBell = isFollowing && onTopicsPressed != null;

    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCompactButton(),
          if (showBell) ...[
            const SizedBox(width: 8),
            _buildTopicsBellButton(size: 40),
          ],
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: _buildFullButton()),
        if (showBell) ...[
          const SizedBox(width: 8),
          _buildTopicsBellButton(size: 44),
        ],
      ],
    );
  }

  Widget _buildCompactButton() {
    return Semantics(
      button: true,
      label: isFollowing ? 'Unfollow' : 'Follow',
      child: Tooltip(
        message: isLoading
            ? 'Saving...'
            : (isFollowing ? 'Following' : 'Follow'),
        child: Material(
          color: isFollowing
              ? AppColors.primary.withValues(alpha: 0.14)
              : AppColors.cardTranslucent,
          borderRadius: BorderRadius.circular(AppColors.radiusSmall),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isLoading ? null : onToggle,
            onLongPress: isLoading ? null : (onTopicsPressed ?? onLongPress),
            splashColor: AppColors.primary.withValues(alpha: 0.16),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                border: Border.all(
                  color: isFollowing
                      ? AppColors.primary.withValues(alpha: 0.45)
                      : AppColors.borderHairline,
                ),
              ),
              child: Center(
                child: isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      )
                    : Icon(
                        isFollowing
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        size: 19,
                        color: isFollowing
                            ? AppColors.primary
                            : AppColors.foreground,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFullButton() {
    final background = isFollowing
        ? AppColors.primary.withValues(alpha: 0.14)
        : AppColors.cardTranslucent;
    final borderColor = isFollowing
        ? AppColors.primary.withValues(alpha: 0.5)
        : AppColors.borderHairline;
    final foreground = isFollowing ? AppColors.primary : AppColors.foreground;

    return Semantics(
      button: true,
      label: isFollowing ? 'Following, tap to unfollow' : 'Follow game',
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isLoading ? null : onToggle,
          onLongPress: isLoading ? null : (onTopicsPressed ?? onLongPress),
          splashColor: AppColors.primary.withValues(alpha: 0.16),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              border: Border.all(color: borderColor, width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading) ...[
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else ...[
                  Icon(
                    isFollowing
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    size: 18,
                    color: foreground,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    isLoading
                        ? 'Saving...'
                        : (isFollowing ? 'Following' : 'Follow'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      14,
                      weight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopicsBellButton({required double size}) {
    return Semantics(
      button: true,
      label: 'Customize notification topics',
      child: Tooltip(
        message: 'Notification alerts',
        child: Material(
          color: AppColors.cardTranslucent,
          borderRadius: BorderRadius.circular(AppColors.radiusSmall),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isLoading ? null : onTopicsPressed,
            splashColor: AppColors.primary.withValues(alpha: 0.16),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                border: Border.all(color: AppColors.borderHairline, width: 1),
              ),
              child: const Icon(
                Icons.notifications_active_outlined,
                size: 19,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

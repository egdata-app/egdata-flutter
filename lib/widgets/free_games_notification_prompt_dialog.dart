import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Dialog inviting users to opt into free-game notifications on egdata.app.
class FreeGamesNotificationPromptDialog extends StatelessWidget {
  const FreeGamesNotificationPromptDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.popover,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusLarge),
        side: BorderSide(color: AppColors.borderHairline),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.emerald.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              color: AppColors.emeraldLight,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Never Miss a Freebie',
              style: AppTypography.display(
                18,
                weight: FontWeight.w700,
                color: AppColors.foreground,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Want egdata.app to notify you when new free games go live on the Epic Games Store?',
            style: AppTypography.body(
              14,
              color: AppColors.mutedForeground,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(AppColors.radiusSmall),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.notifications_active_rounded,
                  color: AppColors.primary,
                  size: 19,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Instant push alerts as soon as weekly giveaways drop',
                    style: AppTypography.body(
                      12.5,
                      color: AppColors.foreground,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'You can manage notifications anytime in Settings.',
            style: AppTypography.body(12, color: AppColors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(
            'Not Now',
            style: AppTypography.body(
              13.5,
              weight: FontWeight.w600,
              color: AppColors.mutedForeground,
            ),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Enable Alerts'),
        ),
      ],
    );
  }
}

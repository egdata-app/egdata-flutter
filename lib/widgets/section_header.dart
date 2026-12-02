import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Section header mirroring egdata.app's web section headers.
///
/// Renders a `Sora` display title, optional subtitle or badge, an optional
/// `"See all"` action button on the right, and a subtle bottom hairline.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? badge;
  final String? badgeLabel;
  final Widget? trailing;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool showDivider;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeLabel,
    this.trailing,
    this.actionLabel = 'See all',
    this.onAction,
    this.showDivider = true,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.display(
                              18,
                              weight: FontWeight.w700,
                              color: AppColors.foreground,
                            ),
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          badge!,
                        ] else if (badgeLabel != null &&
                            badgeLabel!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.muted,
                              borderRadius: BorderRadius.circular(
                                AppColors.radiusPill,
                              ),
                              border: Border.all(
                                color: AppColors.borderHairline,
                              ),
                            ),
                            child: Text(
                              badgeLabel!,
                              style: AppTypography.body(
                                11,
                                weight: FontWeight.w600,
                                color: AppColors.mutedForeground,
                                tabularFigures: true,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          12,
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              if (onAction != null) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: '$actionLabel $title',
                  child: InkWell(
                    onTap: onAction,
                    borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            actionLabel,
                            style: AppTypography.body(
                              13,
                              weight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 15,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (showDivider) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: AppColors.borderSubtle),
          ],
        ],
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/image_utils.dart';
import 'progressive_image.dart';
import 'skeleton_loading.dart';

/// Collapsing sliver hero header for the egdata.app mobile offer detail page.
///
/// Uses smooth opacity crossfading onto an `AppColors.popover` bar without
/// per-frame animated `BackdropFilter` sigma changes to stay jank-free during
/// fast scrolling.
class MobileOfferDetailHeader extends StatelessWidget {
  final double expandedHeight;
  final double collapsedHeight;
  final double statusBarHeight;
  final ValueNotifier<double> scrollOffset;
  final String? wideImageUrl;
  final String? tallImageUrl;
  final String? title;
  final String? developerName;
  final VoidCallback onBack;
  final VoidCallback onOpenInBrowser;

  const MobileOfferDetailHeader({
    super.key,
    required this.expandedHeight,
    required this.collapsedHeight,
    required this.statusBarHeight,
    required this.scrollOffset,
    this.wideImageUrl,
    this.tallImageUrl,
    this.title,
    this.developerName,
    required this.onBack,
    required this.onOpenInBrowser,
  });

  @override
  Widget build(BuildContext context) {
    final scrollRange = expandedHeight - collapsedHeight;

    return SliverAppBar(
      expandedHeight: expandedHeight,
      pinned: true,
      stretch: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      automaticallyImplyLeading: false,
      flexibleSpace: ValueListenableBuilder<double>(
        valueListenable: scrollOffset,
        builder: (context, scrollValue, _) {
          const transitionRange = 56.0;
          final collapseThreshold = scrollRange;

          final collapsedOpacity = Curves.easeOut.transform(
            ((scrollValue - collapseThreshold) / transitionRange).clamp(
              0.0,
              1.0,
            ),
          );
          final expandedOpacity = 1.0 - collapsedOpacity;

          return _buildFlexibleHeader(
            context,
            expandedOpacity,
            collapsedOpacity,
          );
        },
      ),
    );
  }

  Widget _buildFlexibleHeader(
    BuildContext context,
    double expandedOpacity,
    double collapsedOpacity,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Expanded hero artwork
        Opacity(opacity: expandedOpacity, child: _buildHeroImage()),

        // Collapsed sticky bar (jank-free translucent popover surface)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: collapsedHeight,
          child: IgnorePointer(
            ignoring: collapsedOpacity < 0.5,
            child: Opacity(
              opacity: collapsedOpacity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.popover.withValues(alpha: 0.96),
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.borderHairline,
                      width: 1,
                    ),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Subtle artwork tint behind collapsed header
                    if (wideImageUrl != null && collapsedOpacity > 0.01)
                      Opacity(
                        opacity: 0.14,
                        child: CachedNetworkImage(
                          imageUrl: ImageUtils.getOptimizedUrl(
                            wideImageUrl!,
                            width: 160,
                            quality: 50,
                          ),
                          fit: BoxFit.cover,
                          placeholder: (context, url) =>
                              const SizedBox.shrink(),
                          errorWidget: (context, url, error) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    // Content row
                    Positioned(
                      top: statusBarHeight,
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Row(
                        children: [
                          Semantics(
                            button: true,
                            label: 'Back',
                            child: IconButton(
                              onPressed: onBack,
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: AppColors.foreground,
                                size: 22,
                              ),
                              tooltip: 'Back',
                            ),
                          ),
                          if (tallImageUrl != null)
                            Container(
                              width: 34,
                              height: 44,
                              margin: const EdgeInsets.only(right: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppColors.radiusSm,
                                ),
                                border: Border.all(
                                  color: AppColors.borderHairline,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: CachedNetworkImage(
                                  imageUrl: ImageUtils.getOptimizedUrl(
                                    tallImageUrl!,
                                    width: 72,
                                    height: 96,
                                  ),
                                  fit: BoxFit.cover,
                                  placeholder: (context, url) =>
                                      Container(color: AppColors.muted),
                                  errorWidget: (context, url, error) =>
                                      Container(color: AppColors.muted),
                                ),
                              ),
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  title ?? '',
                                  style: AppTypography.display(
                                    15,
                                    weight: FontWeight.w700,
                                    color: AppColors.foreground,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (developerName != null &&
                                    developerName!.isNotEmpty)
                                  Text(
                                    developerName!,
                                    style: AppTypography.body(
                                      11.5,
                                      weight: FontWeight.w500,
                                      color: AppColors.mutedForeground,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: 'Open on egdata.app',
                            child: IconButton(
                              onPressed: onOpenInBrowser,
                              icon: const Icon(
                                Icons.open_in_browser_rounded,
                                color: AppColors.foreground,
                                size: 22,
                              ),
                              tooltip: 'Open on egdata.app',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Floating expanded action buttons
        Positioned(
          top: statusBarHeight + 8,
          left: 8,
          child: IgnorePointer(
            ignoring: expandedOpacity < 0.2,
            child: Opacity(
              opacity: expandedOpacity,
              child: _buildFloatingButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onTap: onBack,
              ),
            ),
          ),
        ),
        Positioned(
          top: statusBarHeight + 8,
          right: 8,
          child: IgnorePointer(
            ignoring: expandedOpacity < 0.2,
            child: Opacity(
              opacity: expandedOpacity,
              child: _buildFloatingButton(
                icon: Icons.open_in_browser_rounded,
                tooltip: 'Open on egdata.app',
                onTap: onOpenInBrowser,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeroImage() {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (wideImageUrl != null && wideImageUrl!.isNotEmpty)
          ProgressiveImage(
            imageUrl: wideImageUrl!,
            fit: BoxFit.cover,
            placeholderWidth: 48,
            finalWidth: 900,
          )
        else
          Container(
            color: AppColors.card,
            child: const Center(
              child: Icon(
                Icons.videogame_asset_rounded,
                size: 60,
                color: AppColors.mutedForeground,
              ),
            ),
          ),

        // Top scrim for status bar legibility
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: statusBarHeight + 56,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.background.withValues(alpha: 0.65),
                  AppColors.background.withValues(alpha: 0.2),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        // Bottom scrim melting seamlessly into #13151B canvas
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: expandedHeight * 0.65,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.55, 1.0],
                colors: [
                  Colors.transparent,
                  AppColors.background.withValues(alpha: 0.82),
                  AppColors.background,
                ],
              ),
            ),
          ),
        ),

        // Title and developer overlay (or clean shimmer when loading)
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: title == null
              ? _buildTitleShimmer()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title!,
                      style: AppTypography.display(
                        24,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                        height: 1.15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (developerName != null && developerName!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        developerName!,
                        style: AppTypography.body(
                          13.5,
                          weight: FontWeight.w500,
                          color: AppColors.mutedForeground,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTitleShimmer() {
    return Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SkeletonBox(
            width: 220,
            height: 24,
            borderRadius: BorderRadius.circular(6),
          ),
          const SizedBox(height: 8),
          SkeletonBox(
            width: 130,
            height: 14,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Semantics(
        button: true,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: AppColors.popover.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(AppColors.radiusSmall),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                  border: Border.all(color: AppColors.borderHairline),
                ),
                child: Icon(icon, color: AppColors.foreground, size: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

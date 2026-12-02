import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/api/offer_details.dart';
import '../theme/app_theme.dart';
import '../utils/image_utils.dart';

/// Full-screen screenshot carousel viewer with pinch-to-zoom and download.
class ScreenshotCarousel extends HookWidget {
  final List<MediaImage> images;
  final int initialIndex;

  const ScreenshotCarousel({
    super.key,
    required this.images,
    required this.initialIndex,
  });

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final pageController = useMemoized(
      () => PageController(initialPage: initialIndex),
    );
    final currentIndex = useState(initialIndex);

    useEffect(() {
      return () => pageController.dispose();
    }, []);

    Future<void> downloadCurrentImage() async {
      final url = Uri.parse(images[currentIndex.value].src);
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Main swipeable & zoomable viewer
          PageView.builder(
            controller: pageController,
            onPageChanged: (index) => currentIndex.value = index,
            itemCount: images.length,
            itemBuilder: (context, index) {
              return Center(
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: CachedNetworkImage(
                    imageUrl: ImageUtils.getFullResUrl(images[index].src),
                    fit: BoxFit.contain,
                    placeholder: (context, url) => const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    ),
                    errorWidget: (context, url, error) => const Center(
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: AppColors.mutedForeground,
                        size: 56,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),

          // Top bar actions
          Positioned(
            top: topPadding + 10,
            left: 12,
            child: _OverlayIconButton(
              icon: Icons.download_rounded,
              tooltip: 'Open full image',
              onTap: downloadCurrentImage,
            ),
          ),
          Positioned(
            top: topPadding + 10,
            right: 12,
            child: _OverlayIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Close',
              onTap: () => Navigator.of(context).pop(),
            ),
          ),

          // Bottom counter + thumbnail strip
          Positioned(
            bottom: bottomPadding + 16,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.popover.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(AppColors.radiusPill),
                    border: Border.all(color: AppColors.borderHairline),
                  ),
                  child: Text(
                    '${currentIndex.value + 1} / ${images.length}',
                    style: AppTypography.body(
                      12,
                      weight: FontWeight.w600,
                      color: AppColors.foreground,
                      tabularFigures: true,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 58,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: images.length,
                    itemBuilder: (context, index) {
                      final isActive = index == currentIndex.value;
                      return GestureDetector(
                        onTap: () {
                          pageController.animateToPage(
                            index,
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 84,
                          margin: EdgeInsets.only(
                            right: index < images.length - 1 ? 8 : 0,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              AppColors.radiusSmall,
                            ),
                            border: Border.all(
                              color: isActive
                                  ? AppColors.primary
                                  : AppColors.borderHairline,
                              width: isActive ? 2.5 : 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: CachedNetworkImage(
                              imageUrl: ImageUtils.getThumbnailUrl(
                                images[index].src,
                                size: 168,
                              ),
                              fit: BoxFit.cover,
                              placeholder: (context, url) =>
                                  Container(color: AppColors.muted),
                              errorWidget: (context, url, error) => Container(
                                color: AppColors.muted,
                                child: const Icon(
                                  Icons.broken_image_rounded,
                                  color: AppColors.mutedForeground,
                                  size: 20,
                                ),
                              ),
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
        ],
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.popover.withValues(alpha: 0.85),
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
    );
  }
}

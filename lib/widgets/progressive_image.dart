import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/image_utils.dart';

/// A progressive image loader that first shows a tiny blurred placeholder,
/// then loads the full-resolution image.
///
/// Uses Cloudflare CDN image optimization for size-aware loading.
class ProgressiveImage extends StatelessWidget {
  final String imageUrl;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  /// Width for the placeholder image (tiny, will be blurred).
  final int placeholderWidth;

  /// Width for the final image (0 = original size).
  final int finalWidth;

  const ProgressiveImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholderWidth = 20,
    this.finalWidth = 400,
  });

  @override
  Widget build(BuildContext context) {
    final placeholderUrl = ImageUtils.getPlaceholderUrl(
      imageUrl,
      width: placeholderWidth,
    );
    final finalUrl = finalWidth > 0
        ? ImageUtils.getOptimizedUrl(imageUrl, width: finalWidth)
        : imageUrl;

    Widget result = SizedBox.expand(
      child: CachedNetworkImage(
        imageUrl: finalUrl,
        fit: fit,
        fadeInDuration: const Duration(milliseconds: 250),
        fadeOutDuration: const Duration(milliseconds: 200),
        placeholder: (context, url) =>
            _BlurredPlaceholder(imageUrl: placeholderUrl, fit: fit),
        errorWidget: (context, url, error) => _buildErrorPlaceholder(),
      ),
    );

    if (borderRadius != null) {
      result = ClipRRect(borderRadius: borderRadius!, child: result);
    }

    return result;
  }

  Widget _buildErrorPlaceholder() {
    return Container(
      color: AppColors.muted,
      child: const Center(
        child: Icon(
          Icons.videogame_asset_rounded,
          color: AppColors.mutedForeground,
          size: 32,
        ),
      ),
    );
  }
}

/// Blurred placeholder that loads a tiny version of the image.
class _BlurredPlaceholder extends StatelessWidget {
  final String imageUrl;
  final BoxFit fit;

  const _BlurredPlaceholder({required this.imageUrl, required this.fit});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: AppColors.muted),
        CachedNetworkImage(
          imageUrl: imageUrl,
          fit: fit,
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          placeholder: (context, url) => const SizedBox.shrink(),
          errorWidget: (context, url, error) => const SizedBox.shrink(),
          imageBuilder: (context, imageProvider) => ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Image(image: imageProvider, fit: fit),
          ),
        ),
      ],
    );
  }
}

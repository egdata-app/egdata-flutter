import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/api/offer_assets.dart';
import '../theme/app_theme.dart';

/// Displays build & download size assets (`GET /offers/:id/assets`) for an offer.
///
/// Shows platform badges, download and installed sizes with tabular figures,
/// and `artifactId` in `JetBrainsMono` (tappable to copy).
class OfferAssetsCard extends StatelessWidget {
  final List<OfferAsset> assets;

  const OfferAssetsCard({super.key, required this.assets});

  @override
  Widget build(BuildContext context) {
    if (assets.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                ),
                child: const Icon(
                  Icons.storage_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Build & Download Sizes',
                  style: AppTypography.display(
                    16,
                    weight: FontWeight.w700,
                    color: AppColors.foreground,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.muted,
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                  border: Border.all(color: AppColors.borderHairline),
                ),
                child: Text(
                  '${assets.length} ${assets.length == 1 ? 'build' : 'builds'}',
                  style: AppTypography.body(
                    11,
                    weight: FontWeight.w600,
                    color: AppColors.mutedForeground,
                    tabularFigures: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Asset rows
          ...assets.asMap().entries.map((entry) {
            final isLast = entry.key == assets.length - 1;
            return Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
              child: _AssetTile(asset: entry.value),
            );
          }),
        ],
      ),
    );
  }
}

class _AssetTile extends StatelessWidget {
  final OfferAsset asset;

  const _AssetTile({required this.asset});

  IconData _platformIcon(String platform) {
    final lower = platform.toLowerCase();
    if (lower.contains('win')) return Icons.desktop_windows_rounded;
    if (lower.contains('mac') || lower.contains('osx')) {
      return Icons.laptop_mac_rounded;
    }
    if (lower.contains('android')) return Icons.android_rounded;
    if (lower.contains('ios')) return Icons.phone_iphone_rounded;
    if (lower.contains('linux')) return Icons.terminal_rounded;
    return Icons.devices_rounded;
  }

  String _platformLabel(String platform) {
    switch (platform.toLowerCase()) {
      case 'windows':
      case 'win32':
        return 'Windows';
      case 'mac':
      case 'macos':
        return 'macOS';
      case 'android':
        return 'Android';
      case 'ios':
        return 'iOS';
      case 'linux':
        return 'Linux';
      default:
        return platform.isEmpty ? 'Unknown' : platform;
    }
  }

  Future<void> _copyArtifactId(BuildContext context, String artifactId) async {
    await Clipboard.setData(ClipboardData(text: artifactId));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied artifact ID: $artifactId'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final artifactId = asset.artifactId;
    final hasDownload = asset.downloadSizeBytes > 0;
    final hasInstalled = asset.installedSizeBytes > 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderSubtle, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Platform badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppColors.radiusSm),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _platformIcon(asset.platform),
                      size: 13,
                      color: AppColors.primaryLight,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _platformLabel(asset.platform),
                      style: AppTypography.body(
                        11.5,
                        weight: FontWeight.w700,
                        color: AppColors.primaryLight,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Artifact ID in JetBrainsMono
              if (artifactId != null && artifactId.isNotEmpty)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: () => _copyArtifactId(context, artifactId),
                      borderRadius: BorderRadius.circular(AppColors.radiusXs),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                artifactId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.mono(
                                  11,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.copy_rounded,
                              size: 12,
                              color: AppColors.mutedForeground,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _SizeStat(
                  icon: Icons.download_rounded,
                  label: 'Download',
                  value: hasDownload ? asset.formattedDownloadSize : 'N/A',
                ),
              ),
              Container(
                width: 1,
                height: 28,
                color: AppColors.borderSubtle,
                margin: const EdgeInsets.symmetric(horizontal: 10),
              ),
              Expanded(
                child: _SizeStat(
                  icon: Icons.sd_storage_rounded,
                  label: 'Installed',
                  value: hasInstalled ? asset.formattedInstalledSize : 'N/A',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SizeStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SizeStat({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColors.mutedForeground),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTypography.body(
                  10.5,
                  color: AppColors.mutedForeground,
                ),
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body(
                  13.5,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                  tabularFigures: true,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/currency_utils.dart';

/// Electric cyan discount percentage pill (`-XX%`) matching egdata.app.
class DiscountPill extends StatelessWidget {
  final int discountPercent;
  final bool compact;

  const DiscountPill(this.discountPercent, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (discountPercent <= 0) return const SizedBox.shrink();

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
      ),
      child: Text(
        '-$discountPercent%',
        style: AppTypography.price(
          compact ? 10.5 : 11.5,
          weight: FontWeight.w800,
          color: AppColors.primaryForeground,
        ),
      ),
    );
  }
}

/// Emerald translucent pill for free titles & giveaways matching egdata.app.
class FreePill extends StatelessWidget {
  final String label;
  final bool compact;

  const FreePill({super.key, this.label = 'FREE', this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.emerald.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
        border: Border.all(
          color: AppColors.emerald.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: AppTypography.body(
          compact ? 10.5 : 11.5,
          weight: FontWeight.w700,
          color: AppColors.emeraldLight,
          tabularFigures: true,
        ),
      ),
    );
  }
}

/// Reusable price display with tabular figures, strikethrough original price,
/// and optional [DiscountPill] / [FreePill].
class PriceDisplay extends StatelessWidget {
  final int? currentPrice;
  final int? originalPrice;
  final String currencyCode;
  final int? discountPercent;
  final bool compact;
  final bool showDiscountPill;
  final String freeLabel;
  final MainAxisAlignment alignment;

  const PriceDisplay({
    super.key,
    this.currentPrice,
    this.originalPrice,
    this.currencyCode = 'USD',
    this.discountPercent,
    this.compact = false,
    this.showDiscountPill = true,
    this.freeLabel = 'FREE',
    this.alignment = MainAxisAlignment.start,
  });

  bool get _isFree => currentPrice == 0;

  bool get _isOnSale =>
      originalPrice != null &&
      currentPrice != null &&
      originalPrice! > 0 &&
      currentPrice! < originalPrice!;

  int get _effectiveDiscountPercent {
    if (discountPercent != null && discountPercent! > 0) {
      return discountPercent!;
    }
    if (!_isOnSale) return 0;
    return ((1 - (currentPrice! / originalPrice!)) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    if (currentPrice == null && originalPrice == null) {
      return const SizedBox.shrink();
    }

    final displayPrice = currentPrice ?? originalPrice!;
    final effectiveDiscount = _effectiveDiscountPercent;

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: alignment,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showDiscountPill && effectiveDiscount > 0 && !_isFree) ...[
          DiscountPill(effectiveDiscount, compact: compact),
          SizedBox(width: compact ? 5 : 6),
        ],
        if (_isOnSale) ...[
          Text(
            CurrencyUtils.formatPrice(originalPrice!, currencyCode),
            style: AppTypography.price(
              compact ? 11 : 12,
              weight: FontWeight.w500,
              color: AppColors.mutedForeground,
              decoration: TextDecoration.lineThrough,
            ),
          ),
          SizedBox(width: compact ? 5 : 6),
        ],
        if (_isFree)
          FreePill(label: freeLabel, compact: compact)
        else
          Text(
            CurrencyUtils.formatPrice(displayPrice, currencyCode),
            style: AppTypography.price(
              compact ? 13 : 15,
              weight: FontWeight.w700,
              color: AppColors.foreground,
            ),
          ),
      ],
    );
  }
}

/// Formats Epic Games offer types into clean, human-readable labels.
///
/// Case-insensitive so both `'EDITION'` and `'Edition'` format properly.
String formatOfferType(String? offerType) {
  if (offerType == null || offerType.trim().isEmpty) return '';

  switch (offerType.trim().toUpperCase()) {
    case 'BASE_GAME':
      return 'Base Game';
    case 'DLC':
      return 'DLC';
    case 'ADD_ON':
      return 'Add-On';
    case 'BUNDLE':
      return 'Bundle';
    case 'EDITION':
      return 'Edition';
    case 'DEMO':
      return 'Demo';
    case 'SUBSCRIPTION':
      return 'Subscription';
    case 'SEASON':
      return 'Season Pass';
    case 'PASS':
      return 'Pass';
    case 'DIGITAL_EXTRA':
      return 'Digital Extra';
    case 'VIRTUAL_CURRENCY':
      return 'Currency';
    case 'IN_GAME_PURCHASE':
      return 'In-Game';
    case 'CONSUMABLE':
      return 'Consumable';
    case 'UNLOCKABLE':
      return 'Unlockable';
    case 'EXPERIENCE':
      return 'Experience';
    case 'OTHERS':
      return 'Other';
    default:
      final cleaned = offerType.replaceAll('_', ' ').toLowerCase();
      return cleaned
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1))
          .join(' ');
  }
}

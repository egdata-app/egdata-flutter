import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../utils/currency_utils.dart';
import 'price_badge.dart';

enum _PriceTimeframe {
  sixMonths('6M', 'Last 6 months', 180),
  oneYear('1Y', 'Last 12 months', 365),
  all('All', 'All time', null);

  final String shortLabel;
  final String fullLabel;
  final int? days;

  const _PriceTimeframe(this.shortLabel, this.fullLabel, this.days);
}

/// Interactive price history card for an offer on egdata.app.
///
/// Supports `6M`, `1Y`, and `All` timeframe selection, handles all-free offers
/// gracefully without rendering a blank canvas, and overlays an amber dashed
/// historical-lowest reference line.
class PriceHistoryWidget extends StatefulWidget {
  final String offerId;
  final String country;
  final ApiService? apiService;

  const PriceHistoryWidget({
    super.key,
    required this.offerId,
    required this.country,
    this.apiService,
  });

  @override
  State<PriceHistoryWidget> createState() => _PriceHistoryWidgetState();
}

class _PriceHistoryWidgetState extends State<PriceHistoryWidget>
    with SingleTickerProviderStateMixin {
  late final ApiService _apiService;
  late final bool _ownsApiService;

  _PriceTimeframe _timeframe = _PriceTimeframe.sixMonths;
  bool _isLoading = true;
  String? _error;
  List<PriceHistoryEntry> _priceHistory = [];
  int? _selectedPointIndex;
  int _requestId = 0;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _ownsApiService = widget.apiService == null;
    _apiService = widget.apiService ?? ApiService();

    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1400),
      vsync: this,
    );
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _pulseController.addListener(() {
      if (mounted) setState(() {});
    });

    _loadPriceHistory();
  }

  @override
  void didUpdateWidget(PriceHistoryWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offerId != widget.offerId ||
        oldWidget.country != widget.country) {
      _selectedPointIndex = null;
      _pulseController.stop();
      _pulseController.reset();
      _loadPriceHistory();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    if (_ownsApiService) {
      _apiService.dispose();
    }
    super.dispose();
  }

  void _selectTimeframe(_PriceTimeframe timeframe) {
    if (_timeframe == timeframe) return;
    setState(() {
      _timeframe = timeframe;
      _selectedPointIndex = null;
    });
    _pulseController.stop();
    _pulseController.reset();
    _loadPriceHistory();
  }

  Future<void> _loadPriceHistory() async {
    final currentRequest = ++_requestId;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final since = _timeframe.days != null
          ? DateTime.now().subtract(Duration(days: _timeframe.days!))
          : null;

      final history = await _apiService.getAllOfferPriceHistory(
        widget.offerId,
        country: widget.country,
        since: since,
      );

      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _priceHistory = history;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _handleChartTap(
    TapDownDetails details,
    List<PriceHistoryEntry> sortedHistory,
    double containerWidth,
  ) {
    if (sortedHistory.isEmpty) return;

    const leftPadding = 52.0;
    const rightPadding = 14.0;
    final chartWidth = math.max(
      1.0,
      containerWidth - leftPadding - rightPadding,
    );
    final tapX = details.localPosition.dx;

    int? nearestIndex;
    double nearestDistance = double.infinity;

    final minMs = sortedHistory.first.updatedAt.millisecondsSinceEpoch;
    final maxMs = sortedHistory.last.updatedAt.millisecondsSinceEpoch;
    final timeSpan = maxMs - minMs;

    for (int i = 0; i < sortedHistory.length; i++) {
      final double pointX;
      if (sortedHistory.length == 1) {
        pointX = leftPadding + chartWidth / 2;
      } else if (timeSpan > 0) {
        final ms = sortedHistory[i].updatedAt.millisecondsSinceEpoch;
        pointX = leftPadding + ((ms - minMs) / timeSpan) * chartWidth;
      } else {
        pointX = leftPadding + (i / (sortedHistory.length - 1)) * chartWidth;
      }
      final distance = (tapX - pointX).abs();

      if (distance < nearestDistance && distance < 42) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }

    setState(() {
      if (_selectedPointIndex == nearestIndex || nearestIndex == null) {
        _selectedPointIndex = null;
        _pulseController.stop();
        _pulseController.reset();
      } else {
        _selectedPointIndex = nearestIndex;
        _pulseController.repeat(reverse: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
          _buildHeader(),
          const SizedBox(height: 14),
          if (_isLoading)
            _buildLoadingBody()
          else if (_error != null)
            _buildErrorBody()
          else if (_priceHistory.isEmpty)
            _buildEmptyBody()
          else
            _buildChartBody(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Price History',
                style: AppTypography.display(
                  16,
                  weight: FontWeight.w700,
                  color: AppColors.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _timeframe.fullLabel,
                style: AppTypography.body(
                  11.5,
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
        _buildTimeframeSelector(),
      ],
    );
  }

  Widget _buildTimeframeSelector() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(AppColors.radiusPill),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: _PriceTimeframe.values.map((tf) {
          final isSelected = tf == _timeframe;
          return Semantics(
            button: true,
            selected: isSelected,
            label: tf.fullLabel,
            child: GestureDetector(
              onTap: () => _selectTimeframe(tf),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppColors.radiusPill),
                ),
                child: Text(
                  tf.shortLabel,
                  style: AppTypography.body(
                    11.5,
                    weight: FontWeight.w700,
                    color: isSelected
                        ? AppColors.primaryForeground
                        : AppColors.mutedForeground,
                    tabularFigures: true,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildLoadingBody() {
    return const SizedBox(
      height: 170,
      child: Center(
        child: CircularProgressIndicator(
          color: AppColors.primary,
          strokeWidth: 2.5,
        ),
      ),
    );
  }

  Widget _buildErrorBody() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 28,
              color: AppColors.mutedForeground,
            ),
            const SizedBox(height: 8),
            Text(
              'Failed to load price history',
              style: AppTypography.body(
                13.5,
                weight: FontWeight.w600,
                color: AppColors.foreground,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _loadPriceHistory,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyBody() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.show_chart_rounded,
              size: 30,
              color: AppColors.mutedForeground,
            ),
            const SizedBox(height: 8),
            Text(
              'No price history in this timeframe',
              style: AppTypography.body(13, color: AppColors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlwaysFreeState(int entryCount) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: AppColors.emerald.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FreePill(label: 'ALWAYS FREE'),
          const SizedBox(height: 12),
          // Flat baseline indicator
          SizedBox(
            height: 18,
            width: double.infinity,
            child: CustomPaint(painter: _AlwaysFreeLinePainter()),
          ),
          const SizedBox(height: 10),
          Text(
            'Tracked at \$0.00 across ${_timeframe.fullLabel.toLowerCase()} ($entryCount ${entryCount == 1 ? 'record' : 'records'})',
            textAlign: TextAlign.center,
            style: AppTypography.body(
              12,
              color: AppColors.mutedForeground,
              tabularFigures: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartBody() {
    final sortedHistory = List<PriceHistoryEntry>.from(_priceHistory)
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));

    final allPrices = sortedHistory.expand(
      (entry) => [entry.price.discountPrice, entry.price.originalPrice],
    );
    final maxPrice = allPrices.reduce((a, b) => a > b ? a : b).toDouble();

    // Fix blank chart bug when all recorded prices are 0
    if (maxPrice <= 0) {
      return _buildAlwaysFreeState(sortedHistory.length);
    }

    const minPrice = 0.0;
    final priceRange = maxPrice - minPrice;
    final lowestPrice = sortedHistory
        .map((e) => e.price.discountPrice)
        .reduce((a, b) => a < b ? a : b);

    final currentEntry = sortedHistory.last;
    final currentPrice = currentEntry.price.discountPrice;
    final currencyCode = currentEntry.price.currencyCode.isNotEmpty
        ? currentEntry.price.currencyCode
        : 'USD';
    final isOnSale =
        currentEntry.price.discount > 0 ||
        currentEntry.price.discountPrice < currentEntry.price.originalPrice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Current & Lowest summary row
        Row(
          children: [
            Expanded(
              child: _PriceStatChip(
                label: 'Current',
                value: currentPrice == 0
                    ? 'Free'
                    : CurrencyUtils.formatPrice(currentPrice, currencyCode),
                strikethrough: isOnSale
                    ? CurrencyUtils.formatPrice(
                        currentEntry.price.originalPrice,
                        currencyCode,
                      )
                    : null,
                accentColor: currentPrice == 0
                    ? AppColors.emeraldLight
                    : AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PriceStatChip(
                label: 'Period Low',
                value: lowestPrice == 0
                    ? 'Free'
                    : CurrencyUtils.formatPrice(lowestPrice, currencyCode),
                accentColor: AppColors.amber,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Interactive Chart
        SizedBox(
          height: 184,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                onTapDown: (details) => _handleChartTap(
                  details,
                  sortedHistory,
                  constraints.maxWidth,
                ),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _PriceChartPainter(
                    priceHistory: sortedHistory,
                    minPrice: minPrice,
                    maxPrice: maxPrice,
                    priceRange: priceRange,
                    lowestPrice: lowestPrice.toDouble(),
                    currencyCode: currencyCode,
                    selectedPointIndex: _selectedPointIndex,
                    pulseValue: _pulseAnimation.value,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Selected point details OR legend
        if (_selectedPointIndex != null &&
            _selectedPointIndex! < sortedHistory.length)
          _buildSelectedPointDetails(sortedHistory[_selectedPointIndex!])
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 6,
            children: [
              _buildLegendItem('Price', AppColors.primary, dashed: false),
              _buildLegendItem('Lowest', AppColors.amber, dashed: true),
              _buildLegendItem(
                'Base',
                AppColors.mutedForeground.withValues(alpha: 0.65),
                dashed: false,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildSelectedPointDetails(PriceHistoryEntry entry) {
    final date = entry.updatedAt;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateStr = '${months[date.month - 1]} ${date.day}, ${date.year}';
    final currency = entry.price.currencyCode.isNotEmpty
        ? entry.price.currencyCode
        : 'USD';
    final isOnSale =
        entry.price.discount > 0 ||
        entry.price.discountPrice < entry.price.originalPrice;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                dateStr,
                style: AppTypography.body(
                  12,
                  weight: FontWeight.w600,
                  color: AppColors.mutedForeground,
                  tabularFigures: true,
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() => _selectedPointIndex = null);
                  _pulseController.stop();
                  _pulseController.reset();
                },
                child: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PriceDisplay(
            currentPrice: entry.price.discountPrice,
            originalPrice: isOnSale ? entry.price.originalPrice : null,
            currencyCode: currency,
          ),
          if (isOnSale && entry.appliedRules.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppColors.radiusXs),
              ),
              child: Text(
                entry.appliedRules.first.name,
                style: AppTypography.body(
                  11.5,
                  weight: FontWeight.w600,
                  color: AppColors.primaryLight,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color, {required bool dashed}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dashed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 5, height: 2.5, color: color),
              const SizedBox(width: 2),
              Container(width: 5, height: 2.5, color: color),
            ],
          )
        else
          Container(
            width: 12,
            height: 2.5,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.body(11, color: AppColors.mutedForeground),
        ),
      ],
    );
  }
}

class _PriceStatChip extends StatelessWidget {
  final String label;
  final String value;
  final String? strikethrough;
  final Color accentColor;

  const _PriceStatChip({
    required this.label,
    required this.value,
    required this.accentColor,
    this.strikethrough,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.muted.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTypography.body(
                  11,
                  weight: FontWeight.w500,
                  color: AppColors.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.price(
                    16,
                    weight: FontWeight.w700,
                    color: AppColors.foreground,
                  ),
                ),
              ),
              if (strikethrough != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    strikethrough!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.price(
                      11,
                      weight: FontWeight.w500,
                      color: AppColors.mutedForeground,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _AlwaysFreeLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.emerald.withValues(alpha: 0.65)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    final y = size.height / 2;
    const dashWidth = 6.0;
    const dashSpace = 5.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, size.width), y),
        paint,
      );
      x += dashWidth + dashSpace;
    }

    final dotPaint = Paint()..color = AppColors.emeraldLight;
    canvas.drawCircle(Offset(size.width * 0.5, y), 4, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PriceChartPainter extends CustomPainter {
  final List<PriceHistoryEntry> priceHistory;
  final double minPrice;
  final double maxPrice;
  final double priceRange;
  final double lowestPrice;
  final String currencyCode;
  final int? selectedPointIndex;
  final double pulseValue;

  _PriceChartPainter({
    required this.priceHistory,
    required this.minPrice,
    required this.maxPrice,
    required this.priceRange,
    required this.lowestPrice,
    required this.currencyCode,
    this.selectedPointIndex,
    required this.pulseValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (priceHistory.isEmpty || priceRange <= 0) return;

    const leftPadding = 52.0;
    const rightPadding = 14.0;
    const topPadding = 10.0;
    const bottomPadding = 10.0;
    final chartWidth = math.max(1.0, size.width - leftPadding - rightPadding);
    final chartHeight = math.max(1.0, size.height - topPadding - bottomPadding);

    _drawYAxisLabels(canvas, leftPadding, topPadding, chartHeight);
    _drawGridLines(canvas, leftPadding, topPadding, chartHeight, chartWidth);
    _drawLowestPriceLine(
      canvas,
      leftPadding,
      topPadding,
      chartHeight,
      chartWidth,
    );

    // Original price line (muted)
    _drawPriceLine(
      canvas,
      leftPadding,
      topPadding,
      chartWidth,
      chartHeight,
      isOriginalPrice: true,
      fillArea: false,
    );

    // Discount price line + cyan gradient fill
    _drawPriceLine(
      canvas,
      leftPadding,
      topPadding,
      chartWidth,
      chartHeight,
      isOriginalPrice: false,
      fillArea: true,
    );

    _drawDataPoints(canvas, leftPadding, topPadding, chartWidth, chartHeight);

    if (selectedPointIndex != null &&
        selectedPointIndex! < priceHistory.length) {
      _drawHighlightedPoint(
        canvas,
        leftPadding,
        topPadding,
        chartWidth,
        chartHeight,
      );
    }
  }

  void _drawYAxisLabels(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartHeight,
  ) {
    final textStyle = AppTypography.body(
      10,
      color: AppColors.mutedForeground,
      tabularFigures: true,
    );

    for (int i = 0; i <= 2; i++) {
      final priceValue = maxPrice - (maxPrice * i / 2);
      final y = topPadding + (chartHeight * i / 2);
      final priceText = CurrencyUtils.formatPrice(
        priceValue.round(),
        currencyCode,
      );

      final textPainter = TextPainter(
        text: TextSpan(text: priceText, style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: leftPadding - 6);

      textPainter.paint(canvas, Offset(0, y - textPainter.height / 2));
    }
  }

  void _drawGridLines(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartHeight,
    double chartWidth,
  ) {
    final paint = Paint()
      ..color = AppColors.borderSubtle
      ..strokeWidth = 1;

    for (int i = 0; i <= 2; i++) {
      final y = topPadding + (chartHeight * i / 2);
      canvas.drawLine(
        Offset(leftPadding, y),
        Offset(leftPadding + chartWidth, y),
        paint,
      );
    }
  }

  void _drawLowestPriceLine(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartHeight,
    double chartWidth,
  ) {
    final normalized = (lowestPrice - minPrice) / priceRange;
    final y = topPadding + chartHeight - (normalized * chartHeight);

    final paint = Paint()
      ..color = AppColors.amber.withValues(alpha: 0.78)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    const dashWidth = 5.0;
    const dashSpace = 4.0;
    double x = leftPadding;
    final endX = leftPadding + chartWidth;
    while (x < endX) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, endX), y),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  double _pointX(int index, double leftPadding, double chartWidth) {
    if (priceHistory.length <= 1) {
      return leftPadding + chartWidth / 2;
    }
    final minMs = priceHistory.first.updatedAt.millisecondsSinceEpoch;
    final maxMs = priceHistory.last.updatedAt.millisecondsSinceEpoch;
    final span = maxMs - minMs;
    if (span > 0) {
      final ms = priceHistory[index].updatedAt.millisecondsSinceEpoch;
      return leftPadding + ((ms - minMs) / span) * chartWidth;
    }
    return leftPadding + (index / (priceHistory.length - 1)) * chartWidth;
  }

  void _drawPriceLine(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartWidth,
    double chartHeight, {
    required bool isOriginalPrice,
    required bool fillArea,
  }) {
    final points = <Offset>[];
    for (int i = 0; i < priceHistory.length; i++) {
      final entry = priceHistory[i];
      final price = isOriginalPrice
          ? entry.price.originalPrice.toDouble()
          : entry.price.discountPrice.toDouble();

      final x = _pointX(i, leftPadding, chartWidth);
      final normalizedPrice = (price - minPrice) / priceRange;
      final y = topPadding + chartHeight - (normalizedPrice * chartHeight);
      points.add(Offset(x, y));
    }

    if (points.isEmpty) return;

    // Step-after line matching egdata.app's web Recharts price history chart
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final p1 = points[i];
      final p2 = points[i + 1];
      path.lineTo(p2.dx, p1.dy);
      path.lineTo(p2.dx, p2.dy);
    }

    if (fillArea && points.length >= 2) {
      final baselineY = topPadding + chartHeight;
      final areaPath = Path.from(path)
        ..lineTo(points.last.dx, baselineY)
        ..lineTo(points.first.dx, baselineY)
        ..close();

      final fillPaint = Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.primary.withValues(alpha: 0.24),
                AppColors.primary.withValues(alpha: 0.0),
              ],
            ).createShader(
              Rect.fromLTWH(leftPadding, topPadding, chartWidth, chartHeight),
            );
      canvas.drawPath(areaPath, fillPaint);
    }

    final strokePaint = Paint()
      ..color = isOriginalPrice
          ? AppColors.mutedForeground.withValues(alpha: 0.45)
          : AppColors.primary
      ..strokeWidth = isOriginalPrice ? 1.5 : 2.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawPath(path, strokePaint);
  }

  void _drawDataPoints(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartWidth,
    double chartHeight,
  ) {
    double? lastDrawnX;

    for (int i = 0; i < priceHistory.length; i++) {
      if (i == selectedPointIndex) continue;
      final entry = priceHistory[i];
      final isEdge = i == 0 || i == priceHistory.length - 1;
      final priceChanged =
          i > 0 &&
          entry.price.discountPrice != priceHistory[i - 1].price.discountPrice;
      if (!isEdge && !priceChanged) continue;

      final x = _pointX(i, leftPadding, chartWidth);
      if (!isEdge && lastDrawnX != null && (x - lastDrawnX).abs() < 12) {
        continue;
      }
      lastDrawnX = x;

      final price = entry.price.discountPrice.toDouble();
      final normalizedPrice = (price - minPrice) / priceRange;
      final y = topPadding + chartHeight - (normalizedPrice * chartHeight);

      final isLowest = price <= lowestPrice;
      final dotColor = isLowest ? AppColors.amber : AppColors.primary;

      if (isEdge || isLowest) {
        canvas.drawCircle(
          Offset(x, y),
          6.0,
          Paint()..color = dotColor.withValues(alpha: 0.2),
        );
      }

      canvas.drawCircle(Offset(x, y), 3.4, Paint()..color = dotColor);
      canvas.drawCircle(
        Offset(x, y),
        1.5,
        Paint()..color = AppColors.background,
      );
    }
  }

  void _drawHighlightedPoint(
    Canvas canvas,
    double leftPadding,
    double topPadding,
    double chartWidth,
    double chartHeight,
  ) {
    final entry = priceHistory[selectedPointIndex!];
    final price = entry.price.discountPrice.toDouble();

    final x = _pointX(selectedPointIndex!, leftPadding, chartWidth);
    final normalizedPrice = (price - minPrice) / priceRange;
    final y = topPadding + chartHeight - (normalizedPrice * chartHeight);

    // Vertical guide hairline
    canvas.drawLine(
      Offset(x, topPadding),
      Offset(x, topPadding + chartHeight),
      Paint()
        ..color = AppColors.primary.withValues(alpha: 0.3)
        ..strokeWidth = 1,
    );

    final pulseRadius = 11 + (pulseValue * 5);
    final pulseAlpha = 0.38 - (pulseValue * 0.26);

    canvas.drawCircle(
      Offset(x, y),
      pulseRadius,
      Paint()..color = AppColors.primary.withValues(alpha: pulseAlpha),
    );
    canvas.drawCircle(Offset(x, y), 5.5, Paint()..color = AppColors.primary);
    canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = AppColors.foreground);
  }

  @override
  bool shouldRepaint(_PriceChartPainter oldDelegate) {
    return oldDelegate.priceHistory != priceHistory ||
        oldDelegate.selectedPointIndex != selectedPointIndex ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.lowestPrice != lowestPrice;
  }
}

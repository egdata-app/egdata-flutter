import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluquery/fluquery.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Preview card and cursor-paginated bottom sheet for an offer's changelog.
class OfferChangelogCard extends StatelessWidget {
  final String offerId;
  final List<ChangelogItem> preview;
  final int totalCount;
  final ApiService? apiService;

  const OfferChangelogCard({
    super.key,
    required this.offerId,
    required this.preview,
    required this.totalCount,
    this.apiService,
  });

  @override
  Widget build(BuildContext context) {
    if (preview.isEmpty) return const SizedBox.shrink();

    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showFullChangelog(context),
        splashColor: AppColors.primary.withValues(alpha: 0.12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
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
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      color: AppColors.primary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Changelog',
                      style: AppTypography.display(
                        16,
                        weight: FontWeight.w700,
                        color: AppColors.foreground,
                      ),
                    ),
                  ),
                  if (totalCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.muted,
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusPill,
                        ),
                        border: Border.all(color: AppColors.borderHairline),
                      ),
                      child: Text(
                        '$totalCount',
                        style: AppTypography.body(
                          11,
                          weight: FontWeight.w600,
                          color: AppColors.mutedForeground,
                          tabularFigures: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.mutedForeground,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Preview changes
              ...preview.take(3).map(_buildChangePreview),

              // View all footer
              if (totalCount > 3) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      'View all $totalCount changes',
                      style: AppTypography.body(
                        13,
                        weight: FontWeight.w600,
                        color: AppColors.primary,
                        tabularFigures: true,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChangePreview(ChangelogItem item) {
    final change = item.metadata.changes.isNotEmpty
        ? item.metadata.changes.first
        : null;
    if (change == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ChangeTypeBadge(change: change),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: AppTypography.body(
                      13.5,
                      color: AppColors.mutedForeground,
                      height: 1.35,
                    ),
                    children: [
                      TextSpan(
                        text: '${change.fieldLabel}: ',
                        style: AppTypography.body(
                          13.5,
                          weight: FontWeight.w700,
                          color: AppColors.foreground,
                          height: 1.35,
                        ),
                      ),
                      TextSpan(text: change.changeText),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  item.formattedDate,
                  style: AppTypography.body(
                    11.5,
                    color: AppColors.mutedForeground,
                    tabularFigures: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showFullChangelog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) =>
          _ChangelogBottomSheet(offerId: offerId, apiService: apiService),
    );
  }
}

class _ChangeTypeBadge extends StatelessWidget {
  final Change change;

  const _ChangeTypeBadge({required this.change});

  @override
  Widget build(BuildContext context) {
    final Color fg;
    final Color bg;
    switch (change.changeType) {
      case 'insert':
        fg = AppColors.emeraldLight;
        bg = AppColors.emerald.withValues(alpha: 0.16);
      case 'delete':
        fg = AppColors.destructive;
        bg = AppColors.destructive.withValues(alpha: 0.16);
      default:
        fg = AppColors.primaryLight;
        bg = AppColors.primary.withValues(alpha: 0.16);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppColors.radiusXs),
      ),
      child: Text(
        change.changeTypeLabel,
        style: AppTypography.body(10.5, weight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _ChangelogBottomSheet extends HookWidget {
  final String offerId;
  final ApiService? apiService;

  const _ChangelogBottomSheet({required this.offerId, this.apiService});

  @override
  Widget build(BuildContext context) {
    final ownsClient = apiService == null;
    final client = useMemoized(() => apiService ?? ApiService(), [apiService]);
    useEffect(() {
      return () {
        if (ownsClient) {
          client.dispose();
        }
      };
    }, [client]);

    final scrollController = useScrollController();
    final searchController = useTextEditingController();

    // Cursor stack for Prev / Next cursor pagination (index 0 = null cursor)
    final cursorStack = useState<List<String?>>([null]);
    final pageIndex = useState<int>(0);

    final selectedField = useState<String?>(null);
    final selectedType = useState<String?>(null);
    final searchQuery = useState<String>('');

    final debouncedSearch = useDebounced(
      searchQuery.value,
      const Duration(milliseconds: 400),
    );

    // Reset cursor stack whenever debounced search changes
    useEffect(() {
      cursorStack.value = [null];
      pageIndex.value = 0;
      return null;
    }, [debouncedSearch]);

    final currentCursor = cursorStack.value[pageIndex.value];

    final queryKey = useMemoized(
      () => [
        'changelog',
        offerId,
        currentCursor,
        debouncedSearch,
        selectedField.value,
        selectedType.value,
      ],
      [
        offerId,
        currentCursor,
        debouncedSearch,
        selectedField.value,
        selectedType.value,
      ],
    );

    final changelogQuery = useQuery<ChangelogResponse, Object>(
      queryKey: queryKey,
      queryFn: (_) => client.getOfferChangelog(
        offerId,
        limit: 20,
        cursor: currentCursor,
        field: selectedField.value,
        type: selectedType.value,
        query: (debouncedSearch?.trim().isEmpty ?? true)
            ? null
            : debouncedSearch!.trim(),
      ),
      staleTime: StaleTime(const Duration(minutes: 5)),
    );

    void resetPagination() {
      cursorStack.value = [null];
      pageIndex.value = 0;
      if (scrollController.hasClients) {
        scrollController.jumpTo(0);
      }
    }

    void applyFieldFilter(String? filter) {
      if (selectedField.value == filter) return;
      selectedField.value = filter;
      resetPagination();
    }

    void applyTypeFilter(String? type) {
      if (selectedType.value == type) return;
      selectedType.value = type;
      resetPagination();
    }

    void clearAllFilters() {
      searchController.clear();
      searchQuery.value = '';
      selectedField.value = null;
      selectedType.value = null;
      resetPagination();
    }

    void goNext() {
      final data = changelogQuery.data;
      if (data == null || !data.hasMore || data.nextCursor == null) return;
      final nextIndex = pageIndex.value + 1;
      final updatedStack = List<String?>.from(cursorStack.value);
      if (nextIndex >= updatedStack.length) {
        updatedStack.add(data.nextCursor);
      } else {
        updatedStack[nextIndex] = data.nextCursor;
      }
      cursorStack.value = updatedStack;
      pageIndex.value = nextIndex;
      if (scrollController.hasClients) {
        scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    }

    void goPrevious() {
      if (pageIndex.value <= 0) return;
      pageIndex.value = pageIndex.value - 1;
      if (scrollController.hasClients) {
        scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    }

    final response = changelogQuery.data;
    final items = response?.elements ?? [];
    final hasMore = response?.hasMore ?? false;
    final total = response?.total ?? 0;

    final activeFilterCount =
        (selectedType.value != null ? 1 : 0) +
        (selectedField.value != null ? 1 : 0) +
        (searchQuery.value.trim().isNotEmpty ? 1 : 0);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: AppColors.popover,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppColors.radiusLarge),
        ),
        border: Border(
          top: BorderSide(color: AppColors.borderHairline, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderLight,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Full Changelog',
                          style: AppTypography.display(
                            18,
                            weight: FontWeight.w700,
                            color: AppColors.foreground,
                          ),
                        ),
                        if (total > 0)
                          Text(
                            '$total recorded ${total == 1 ? 'change' : 'changes'}',
                            style: AppTypography.body(
                              12,
                              color: AppColors.mutedForeground,
                              tabularFigures: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (activeFilterCount > 0)
                    TextButton.icon(
                      onPressed: clearAllFilters,
                      icon: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: Text('Reset ($activeFilterCount)'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                    ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    color: AppColors.mutedForeground,
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),

            // Search bar with clear button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: searchController,
                onChanged: (value) => searchQuery.value = value,
                decoration: InputDecoration(
                  hintText: 'Search changes...',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: AppColors.mutedForeground,
                    size: 20,
                  ),
                  suffixIcon: searchQuery.value.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            color: AppColors.mutedForeground,
                            size: 18,
                          ),
                          tooltip: 'Clear search',
                          onPressed: () {
                            searchController.clear();
                            searchQuery.value = '';
                          },
                        )
                      : null,
                ),
                style: AppTypography.body(14, color: AppColors.foreground),
              ),
            ),
            const SizedBox(height: 10),

            // Filter dropdowns
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _buildTypeDropdown(selectedType, applyTypeFilter),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildFieldDropdown(selectedField, applyFieldFilter),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.borderHairline),

            // Changelog list
            Flexible(
              child: items.isEmpty && changelogQuery.isLoading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.history_toggle_off_rounded,
                              size: 40,
                              color: AppColors.mutedForeground,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No changes found',
                              style: AppTypography.body(
                                14,
                                weight: FontWeight.w600,
                                color: AppColors.foreground,
                              ),
                            ),
                            if (activeFilterCount > 0) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: clearAllFilters,
                                child: const Text('Reset filters'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      itemBuilder: (context, index) =>
                          _buildChangelogItem(items[index]),
                    ),
            ),

            // Cursor pagination controls
            if (!changelogQuery.isLoading &&
                items.isNotEmpty &&
                (pageIndex.value > 0 || hasMore)) ...[
              Divider(height: 1, color: AppColors.borderHairline),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    OutlinedButton.icon(
                      onPressed: pageIndex.value > 0 ? goPrevious : null,
                      icon: const Icon(Icons.chevron_left_rounded, size: 18),
                      label: const Text('Prev'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                    Text(
                      'Page ${pageIndex.value + 1}',
                      style: AppTypography.body(
                        13,
                        weight: FontWeight.w600,
                        color: AppColors.mutedForeground,
                        tabularFigures: true,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: (hasMore && response?.nextCursor != null)
                          ? goNext
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded, size: 18),
                      iconAlignment: IconAlignment.end,
                      label: const Text('Next'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTypeDropdown(
    ValueNotifier<String?> selectedType,
    ValueChanged<String?> applyTypeFilter,
  ) {
    final isActive = selectedType.value != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isActive
            ? AppColors.primary.withValues(alpha: 0.12)
            : AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(
          color: isActive
              ? AppColors.primary.withValues(alpha: 0.5)
              : AppColors.borderSubtle,
        ),
      ),
      child: DropdownButton<String?>(
        value: selectedType.value,
        hint: Text(
          'All types',
          style: AppTypography.body(13, color: AppColors.mutedForeground),
        ),
        isExpanded: true,
        underline: const SizedBox.shrink(),
        dropdownColor: AppColors.popover,
        style: AppTypography.body(13, color: AppColors.foreground),
        items: const [
          DropdownMenuItem(value: null, child: Text('All types')),
          DropdownMenuItem(value: 'insert', child: Text('Added')),
          DropdownMenuItem(value: 'update', child: Text('Updated')),
          DropdownMenuItem(value: 'delete', child: Text('Removed')),
        ],
        onChanged: applyTypeFilter,
      ),
    );
  }

  Widget _buildFieldDropdown(
    ValueNotifier<String?> selectedField,
    ValueChanged<String?> applyFieldFilter,
  ) {
    const fields = <String?>[
      null,
      'price',
      'title',
      'description',
      'lastModifiedDate',
      'effectiveDate',
      'keyImages',
      'tags',
      'categories',
      'status',
    ];
    final isActive = selectedField.value != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isActive
            ? AppColors.primary.withValues(alpha: 0.12)
            : AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusSmall),
        border: Border.all(
          color: isActive
              ? AppColors.primary.withValues(alpha: 0.5)
              : AppColors.borderSubtle,
        ),
      ),
      child: DropdownButton<String?>(
        value: selectedField.value,
        hint: Text(
          'All fields',
          style: AppTypography.body(13, color: AppColors.mutedForeground),
        ),
        isExpanded: true,
        underline: const SizedBox.shrink(),
        dropdownColor: AppColors.popover,
        style: AppTypography.body(13, color: AppColors.foreground),
        items: fields.map((field) {
          final displayLabel = field == null
              ? 'All fields'
              : () {
                  final words = field
                      .replaceAllMapped(
                        RegExp(r'([A-Z])'),
                        (m) => ' ${m.group(1)}',
                      )
                      .trim();
                  return words.isEmpty
                      ? field
                      : words[0].toUpperCase() + words.substring(1);
                }();
          return DropdownMenuItem(value: field, child: Text(displayLabel));
        }).toList(),
        onChanged: applyFieldFilter,
      ),
    );
  }

  Widget _buildChangelogItem(ChangelogItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardTranslucent,
        borderRadius: BorderRadius.circular(AppColors.radiusMedium),
        border: Border.all(color: AppColors.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 13,
                color: AppColors.mutedForeground,
              ),
              const SizedBox(width: 6),
              Text(
                item.formattedDate,
                style: AppTypography.body(
                  12,
                  weight: FontWeight.w600,
                  color: AppColors.mutedForeground,
                  tabularFigures: true,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '(${item.relativeTime})',
                style: AppTypography.body(
                  12,
                  color: AppColors.textMuted,
                  tabularFigures: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...item.metadata.changes.asMap().entries.map((entry) {
            final change = entry.value;
            final isLast = entry.key == item.metadata.changes.length - 1;
            return Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ChangeTypeBadge(change: change),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: AppTypography.body(
                          13.5,
                          color: AppColors.mutedForeground,
                          height: 1.4,
                        ),
                        children: [
                          TextSpan(
                            text: '${change.fieldLabel}: ',
                            style: AppTypography.body(
                              13.5,
                              weight: FontWeight.w700,
                              color: AppColors.foreground,
                              height: 1.4,
                            ),
                          ),
                          TextSpan(text: change.changeText),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

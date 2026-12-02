import 'package:flutter/material.dart';

import '../models/notification_topics.dart';
import '../theme/app_theme.dart';

/// Bottom sheet for selecting notification topics for a followed game.
class NotificationTopicSelector extends StatefulWidget {
  final String offerId;
  final List<String> currentTopics;
  final Function(List<String> topics) onTopicsChanged;

  const NotificationTopicSelector({
    super.key,
    required this.offerId,
    required this.currentTopics,
    required this.onTopicsChanged,
  });

  @override
  State<NotificationTopicSelector> createState() =>
      _NotificationTopicSelectorState();
}

class _NotificationTopicSelectorState extends State<NotificationTopicSelector> {
  late Set<String> _selectedTopics;

  @override
  void initState() {
    super.initState();
    _selectedTopics = Set.from(widget.currentTopics);
  }

  void _toggleTopic(OfferNotificationTopic topic) {
    setState(() {
      final topicString = topic.getTopicForOffer(widget.offerId);

      if (topic.key == '*') {
        _selectedTopics.clear();
        _selectedTopics.add(topicString);
      } else {
        final allTopic = OfferNotificationTopic.all.getTopicForOffer(
          widget.offerId,
        );
        _selectedTopics.remove(allTopic);

        if (_selectedTopics.contains(topicString)) {
          _selectedTopics.remove(topicString);
        } else {
          _selectedTopics.add(topicString);
        }
      }
    });
  }

  void _save() {
    widget.onTopicsChanged(_selectedTopics.toList());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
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
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        AppColors.radiusSmall,
                      ),
                    ),
                    child: const Icon(
                      Icons.notifications_active_rounded,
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
                          'Notification Alerts',
                          style: AppTypography.display(
                            17,
                            weight: FontWeight.w700,
                            color: AppColors.foreground,
                          ),
                        ),
                        Text(
                          'Choose which updates trigger push alerts',
                          style: AppTypography.body(
                            12.5,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ],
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
            Divider(height: 1, color: AppColors.borderHairline),
            const SizedBox(height: 8),

            // Topic options
            ...OfferNotificationTopic.allTopics.map((topic) {
              final topicString = topic.getTopicForOffer(widget.offerId);
              final isSelected = _selectedTopics.contains(topicString);

              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Material(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.12)
                      : AppColors.cardTranslucent,
                  borderRadius: BorderRadius.circular(AppColors.radiusMedium),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _toggleTopic(topic),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          AppColors.radiusMedium,
                        ),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary.withValues(alpha: 0.45)
                              : AppColors.borderHairline,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            topic.icon,
                            size: 20,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.mutedForeground,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  topic.label,
                                  style: AppTypography.body(
                                    14,
                                    weight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? AppColors.primaryLight
                                        : AppColors.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  topic.description,
                                  style: AppTypography.body(
                                    12,
                                    color: AppColors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(
                            isSelected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),

            // Save button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 46),
                  ),
                  child: const Text('Save Alerts'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

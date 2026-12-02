import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../database/collections/free_game_entry.dart';
import '../models/followed_game.dart';
import '../models/notification_topics.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../utils/platform_utils.dart';
import 'follow_button.dart';
import 'notification_topic_selector.dart';
import 'price_badge.dart';
import 'progressive_image.dart';

/// Giveaway card redesigned to match `../egdata`'s `GiveawaysCarousel`.
///
/// Features 16:9 artwork, `"FREE NOW"` / `"UPCOMING"` status pill, live
/// countdown timer, direct Epic Games Store `"Claim"` button, and visible
/// Follow + Notification Bell controls.
class FreeGameCard extends StatefulWidget {
  final FreeGameEntry game;
  final FollowService followService;
  final PushService? pushService;
  final bool isActive;
  final VoidCallback? onTap;
  final VoidCallback? onClaim;
  final String? claimUrl;

  const FreeGameCard({
    super.key,
    required this.game,
    required this.followService,
    this.pushService,
    required this.isActive,
    this.onTap,
    this.onClaim,
    this.claimUrl,
  });

  @override
  State<FreeGameCard> createState() => _FreeGameCardState();
}

class _FreeGameCardState extends State<FreeGameCard> {
  bool _isFollowing = false;
  bool _isFollowLoading = false;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _isFollowing = widget.followService.isFollowing(widget.game.offerId);
    _countdownTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(FreeGameCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.offerId != widget.game.offerId) {
      _isFollowing = widget.followService.isFollowing(widget.game.offerId);
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  String _formatTimeRemaining(DateTime endDate) {
    final difference = endDate.difference(DateTime.now());
    if (difference.isNegative) return 'Ended';

    final days = difference.inDays;
    final hours = difference.inHours % 24;
    final minutes = difference.inMinutes % 60;

    if (days > 0) return '${days}d ${hours}h left';
    if (hours > 0) return '${hours}h ${minutes}m left';
    return '${minutes}m left';
  }

  String _formatStartDate(DateTime startDate) {
    final difference = startDate.difference(DateTime.now());
    if (difference.isNegative) return 'Available now';

    final days = difference.inDays;
    final hours = difference.inHours % 24;
    final minutes = difference.inMinutes % 60;

    if (days > 0) return 'In ${days}d ${hours}h';
    if (hours > 0) return 'In ${hours}h ${minutes}m';
    return 'In ${minutes}m';
  }

  String _formatShortDate(DateTime date) {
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
    return '${months[date.month - 1]} ${date.day}';
  }

  Future<void> _openOfferInBrowser() async {
    final url = Uri.parse('https://egdata.app/offers/${widget.game.offerId}');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _claimOnEpicStore() async {
    if (widget.onClaim != null) {
      widget.onClaim!();
      return;
    }
    final target = widget.claimUrl != null && widget.claimUrl!.isNotEmpty
        ? widget.claimUrl!
        : 'https://store.epicgames.com/en-US/free-games';
    final url = Uri.parse(target);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _toggleFollow() async {
    if (_isFollowLoading) return;
    setState(() => _isFollowLoading = true);

    try {
      if (_isFollowing) {
        final topics = await widget.followService.getNotificationTopics(
          widget.game.offerId,
        );
        if (topics.isNotEmpty &&
            widget.pushService != null &&
            PlatformUtils.isMobile) {
          await widget.pushService!.unsubscribeFromTopics(topics: topics);
        }
        await widget.followService.unfollowGame(widget.game.offerId);
      } else {
        final game = FollowedGame(
          offerId: widget.game.offerId,
          title: widget.game.title,
          namespace: widget.game.namespace,
          thumbnailUrl: widget.game.thumbnailUrl,
          followedAt: DateTime.now(),
        );
        await widget.followService.followGame(game);

        if (widget.pushService != null && PlatformUtils.isMobile) {
          final allTopic = OfferNotificationTopic.all.getTopicForOffer(
            widget.game.offerId,
          );
          await _updateTopics([allTopic]);
        }
      }
      if (mounted) {
        setState(() => _isFollowing = !_isFollowing);
      }
    } finally {
      if (mounted) {
        setState(() => _isFollowLoading = false);
      }
    }
  }

  Future<void> _showTopicSelector() async {
    if (!_isFollowing || !PlatformUtils.isMobile) return;

    final currentTopics = await widget.followService.getNotificationTopics(
      widget.game.offerId,
    );
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => NotificationTopicSelector(
        offerId: widget.game.offerId,
        currentTopics: currentTopics,
        onTopicsChanged: _updateTopics,
      ),
    );
  }

  Future<void> _updateTopics(List<String> newTopics) async {
    if (mounted) setState(() => _isFollowLoading = true);

    try {
      final currentTopics = await widget.followService.getNotificationTopics(
        widget.game.offerId,
      );
      final toAdd = newTopics.where((t) => !currentTopics.contains(t)).toList();
      final toRemove = currentTopics
          .where((t) => !newTopics.contains(t))
          .toList();

      if (widget.pushService != null && PlatformUtils.isMobile) {
        if (toAdd.isNotEmpty) {
          await widget.pushService!.subscribeToTopics(topics: toAdd);
        }
        if (toRemove.isNotEmpty) {
          await widget.pushService!.unsubscribeFromTopics(topics: toRemove);
        }
      }

      await widget.followService.updateNotificationTopics(
        widget.game.offerId,
        newTopics,
      );
    } finally {
      if (mounted) {
        setState(() => _isFollowLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final countdownText = widget.isActive
        ? (widget.game.endDate != null
              ? _formatTimeRemaining(widget.game.endDate!)
              : 'Available')
        : (widget.game.startDate != null
              ? _formatStartDate(widget.game.startDate!)
              : 'Coming soon');

    final dateWindow =
        widget.game.startDate != null && widget.game.endDate != null
        ? '${_formatShortDate(widget.game.startDate!)} – ${_formatShortDate(widget.game.endDate!)}'
        : null;

    return Material(
      color: AppColors.cardTranslucent,
      borderRadius: BorderRadius.circular(AppColors.radiusMedium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap ?? _openOfferInBrowser,
        splashColor: AppColors.primary.withValues(alpha: 0.12),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppColors.radiusMedium),
            border: Border.all(
              color: widget.isActive
                  ? AppColors.emerald.withValues(alpha: 0.35)
                  : AppColors.borderHairline,
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 16:9 Artwork header with status & live countdown overlays
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.game.thumbnailUrl != null &&
                        widget.game.thumbnailUrl!.isNotEmpty)
                      ProgressiveImage(
                        imageUrl: widget.game.thumbnailUrl!,
                        fit: BoxFit.cover,
                        placeholderWidth: 24,
                        finalWidth: 640,
                      )
                    else
                      _buildPlaceholder(),

                    // Subtle bottom scrim
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.0, 0.55, 1.0],
                          colors: [
                            Color(0x4013151B),
                            Colors.transparent,
                            Color(0xD91B1D25),
                          ],
                        ),
                      ),
                    ),

                    // Top-left status pill
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: widget.isActive
                              ? AppColors.primary
                              : AppColors.popover.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(
                            AppColors.radiusPill,
                          ),
                          border: widget.isActive
                              ? null
                              : Border.all(
                                  color: AppColors.amber.withValues(alpha: 0.5),
                                ),
                        ),
                        child: Text(
                          widget.isActive ? 'FREE NOW' : 'UPCOMING',
                          style: AppTypography.body(
                            10.5,
                            weight: FontWeight.w800,
                            color: widget.isActive
                                ? AppColors.primaryForeground
                                : AppColors.amber,
                          ),
                        ),
                      ),
                    ),

                    // Top-right countdown pill
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.popover.withValues(alpha: 0.86),
                          borderRadius: BorderRadius.circular(
                            AppColors.radiusPill,
                          ),
                          border: Border.all(color: AppColors.borderHairline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.isActive
                                  ? Icons.timer_outlined
                                  : Icons.schedule_rounded,
                              size: 12.5,
                              color: widget.isActive
                                  ? AppColors.emeraldLight
                                  : AppColors.amber,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              countdownText,
                              style: AppTypography.body(
                                11,
                                weight: FontWeight.w600,
                                color: AppColors.foreground,
                                tabularFigures: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Card body
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            widget.game.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.display(
                              16,
                              weight: FontWeight.w700,
                              color: AppColors.foreground,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (widget.isActive) ...[
                          const SizedBox(width: 10),
                          const FreePill(label: 'FREE'),
                        ],
                      ],
                    ),
                    if (dateWindow != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 12,
                            color: widget.isActive
                                ? AppColors.emeraldLight
                                : AppColors.mutedForeground,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            dateWindow,
                            style: AppTypography.body(
                              12,
                              color: AppColors.mutedForeground,
                              tabularFigures: true,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Action row: Claim button + Follow + Bell
                    Row(
                      children: [
                        Expanded(
                          child: widget.isActive
                              ? FilledButton.icon(
                                  onPressed: _claimOnEpicStore,
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Claim'),
                                )
                              : OutlinedButton.icon(
                                  onPressed:
                                      widget.onTap ?? _openOfferInBrowser,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.info_outline_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('View Details'),
                                ),
                        ),
                        const SizedBox(width: 10),
                        FollowButton(
                          isFollowing: _isFollowing,
                          isLoading: _isFollowLoading,
                          onToggle: _toggleFollow,
                          onTopicsPressed: PlatformUtils.isMobile
                              ? _showTopicSelector
                              : null,
                          compact: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      color: AppColors.muted,
      child: const Center(
        child: Icon(
          Icons.videogame_asset_rounded,
          color: AppColors.mutedForeground,
          size: 36,
        ),
      ),
    );
  }
}

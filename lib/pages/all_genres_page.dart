import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/follow_service.dart';
import '../services/push_service.dart';
import '../theme/app_theme.dart';
import '../widgets/genre_card.dart';
import 'mobile_browse_page.dart';

/// Displays all Epic Games Store genres available on egdata.app.
class AllGenresPage extends StatelessWidget {
  final List<GenreWithOffers> genres;
  final FollowService followService;
  final PushService? pushService;
  final ApiService apiService;

  const AllGenresPage({
    super.key,
    required this.genres,
    required this.followService,
    this.pushService,
    required this.apiService,
  });

  void _openBrowseWithGenre(BuildContext context, GenreInfo genre) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MobileBrowsePage(
          followService: followService,
          pushService: pushService,
          apiService: apiService,
          initialGenreId: genre.id,
          initialGenreName: genre.name,
          showBackButton: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Genres'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: EgdataAmbientCanvas(
        child: SafeArea(
          top: false,
          child: genres.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.category_outlined,
                          size: 48,
                          color: AppColors.mutedForeground.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No genres available',
                          style: AppTypography.display(
                            16,
                            weight: FontWeight.w600,
                            color: AppColors.foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Check back shortly or browse the full catalog.',
                          textAlign: TextAlign.center,
                          style: AppTypography.body(
                            13,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.96,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: genres.length,
                  itemBuilder: (context, index) {
                    final genre = genres[index];
                    return GenreCard(
                      genreWithOffers: genre,
                      onTap: () => _openBrowseWithGenre(context, genre.genre),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

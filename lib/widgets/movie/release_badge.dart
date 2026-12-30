import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/movie/movie.dart';
import '../../services/app_units.dart';
import '../../services/releases/release_alerts.dart';
import '../../services/releases/release_service.dart';
import '../../services/theme/app_colors.dart';

/// What to call [movie] by its release: "Coming soon", with its day when that
/// is still ahead, or "New". Null for anything older.
///
/// One already in cinemas that no addon has is also coming soon, which is what
/// it is to someone looking for something to play.
String? releaseLabel(BuildContext context, Movie movie, Set<String> waiting) {
  final now = DateTime.now();
  final released = movie.released;
  if (ReleaseService.isUpcoming(movie, now)) {
    if (released == null) return context.l10n.newsSoon;
    final day = MaterialLocalizations.of(context).formatShortMonthDay(released);
    return '${context.l10n.newsSoon} · $day';
  }
  if (waiting.contains(movie.id)) return context.l10n.newsSoon;
  if (released != null && now.difference(released).inDays <= 45) {
    return context.l10n.newsNew;
  }
  return null;
}

/// [releaseLabel] as a pill, for over artwork. Nothing when there is none.
class ReleaseBadge extends StatelessWidget {
  final Movie movie;

  const ReleaseBadge({super.key, required this.movie});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return ValueListenableBuilder(
        valueListenable: ReleaseAlerts.waiting,
        builder: (context, waiting, _) {
          final label = releaseLabel(context, movie, waiting);
          if (label == null) return const SizedBox.shrink();
          return Container(
            margin: EdgeInsetsDirectional.only(end: context.rem(AppRem.pillGap)),
            padding: EdgeInsets.symmetric(
              horizontal: context.rem(AppRem.pillGap),
              vertical: context.rem(AppRem.snug),
            ),
            decoration: BoxDecoration(
              color: AppColors.onAccent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(context.rem(AppRem.radiusSm)),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.onAccent,
                fontSize: AppType.small,
                fontWeight: FontWeight.w800,
              ),
            ),
          );
        },
      );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/movie/movie.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/releases/release_alerts.dart';
import '../../services/releases/release_service.dart';
import '../../services/stream/stream_service.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../widgets/common/poster_skeleton.dart';
import '../../widgets/common/setting_choice_chip.dart';
import '../../widgets/movie/release_badge.dart';
import '../../widgets/common/translated_title.dart';
import '../details/details_page.dart';
import '../settings/addons_settings_page.dart';

/// What the bell opens: titles that can now be played, and what is coming.
class NewsPage extends StatefulWidget {
  const NewsPage({super.key});

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  late bool _showsReady = ReleaseAlerts.ready.value.isNotEmpty;
  List<Movie>? _recent;
  List<Movie> _upcoming = const [];

  @override
  void initState() {
    super.initState();
    ReleaseAlerts.markRead();
    _load();
  }

  Future<void> _load() async {
    var recent = const <Movie>[];
    var upcoming = const <Movie>[];
    try {
      final [films, series] = await Future.wait([
        ReleaseService.load('movie'),
        ReleaseService.load('series'),
      ]);
      recent = [...films.latest, ...series.latest];
      upcoming = [...films.upcoming, ...series.upcoming];
    } catch (e) {
      debugPrint('[NewsPage] releases not loaded: $e');
    }
    if (!mounted) return;
    setState(() {
      _recent = recent;
      _upcoming = upcoming;
    });
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    final inset = AppSpacing.pageInset(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: inset,
                vertical: context.rem(AppRem.sm),
              ),
              child: Row(
                children: [
                  const GlassBackButton(),
                  SizedBox(width: context.rem(AppRem.ms)),
                  Expanded(
                    child: Text(
                      l10n.newsTitle,
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: AppType.heading,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Wrap(
                spacing: context.rem(AppRem.sm),
                runSpacing: context.rem(AppRem.sm),
                children: [
                  SettingChoiceChip(
                    label: l10n.newsReady,
                    selected: _showsReady,
                    onSelect: () => setState(() => _showsReady = true),
                  ),
                  SettingChoiceChip(
                    label: l10n.newsSoon,
                    selected: !_showsReady,
                    onSelect: () => setState(() => _showsReady = false),
                  ),
                ],
              ),
            ),
            SizedBox(height: context.rem(AppRem.ms)),
            Expanded(
              child: _showsReady ? _buildReady() : _buildUpcoming(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReady() => ValueListenableBuilder(
        valueListenable: ReleaseAlerts.ready,
        builder: (context, ready, _) {
          if (ready.isEmpty) {
            final hasAddons = StreamService.hasStreamAddons;
            return _Message(
              text: hasAddons
                  ? context.l10n.newsReadyEmpty
                  : context.l10n.newsNeedsAddon,
              action: hasAddons ? null : context.l10n.watchInstallAddons,
              onAction: () => pushPage(context, const AddonsSettingsPage()),
            );
          }
          final dates = MaterialLocalizations.of(context);
          return _TitleList(
            titles: [for (final r in ready) r.movie],
            noteOf: (i) => context.l10n
                .newsReadySince(dates.formatShortMonthDay(ready[i].since)),
          );
        },
      );

  Widget _buildUpcoming() => ValueListenableBuilder(
        valueListenable: ReleaseAlerts.waiting,
        builder: (context, waiting, _) {
          final recent = _recent;
          if (recent == null) {
            return Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            );
          }
          // Already out but not playable comes first: it is the closest.
          final titles = [
            ...recent.where((m) => waiting.contains(m.id)),
            ..._upcoming,
          ];
          if (titles.isEmpty) return _Message(text: context.l10n.newsSoonEmpty);
          return _TitleList(
            titles: titles,
            noteOf: (i) => releaseLabel(context, titles[i], const {}) ==
                    context.l10n.newsNew
                ? context.l10n.newsInCinemas
                : releaseLabel(context, titles[i], waiting) ??
                    context.l10n.newsSoon,
          );
        },
      );
}

class _Message extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onAction;

  const _Message({required this.text, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.rem(AppRem.xl)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.inkMuted,
                fontSize: AppType.bodyLg,
              ),
            ),
            if (action != null) ...[
              SizedBox(height: context.rem(AppRem.md)),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}

class _TitleList extends StatelessWidget {
  final List<Movie> titles;
  final String Function(int index) noteOf;

  const _TitleList({required this.titles, required this.noteOf});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return ListView.builder(
      padding: EdgeInsets.only(bottom: context.rem(AppRem.pageTail)),
      itemCount: titles.length,
      itemBuilder: (context, i) {
        final movie = titles[i];
        final width = context.rem(AppRem.bar);
        return ListTile(
          contentPadding: EdgeInsets.symmetric(
            horizontal: AppSpacing.pageInset(context),
            vertical: context.rem(AppRem.xs),
          ),
          minTileHeight: width * 1.5, // ratio: a film poster
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(context.rem(AppRem.xs)),
            child: SizedBox(
              width: width,
              child: (movie.poster ?? '').isEmpty
                  ? const MissingPoster()
                  : CachedNetworkImage(
                      imageUrl: movie.poster!,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const PosterSkeleton(),
                      errorWidget: (_, __, ___) => const MissingPoster(),
                    ),
            ),
          ),
          title: TranslatedTitle(
            type: movie.type,
            id: movie.id,
            builder: (context, translation) => Text(
            translation?.name ?? movie.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: AppType.bodyLg,
              fontWeight: FontWeight.w700,
            ),
            ),
          ),
          subtitle: Text(
            noteOf(i),
            style: TextStyle(color: AppColors.inkMuted, fontSize: AppType.small),
          ),
          onTap: () => pushPage(context, DetailsPage(movie: movie)),
        );
      },
    );
  }
}

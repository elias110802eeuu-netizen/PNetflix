import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/movie/movie.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/streaming/streaming_catalogs.dart';
import '../../services/theme/app_colors.dart';
import '../../widgets/common/error_view.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../widgets/common/setting_choice_chip.dart';
import '../../widgets/movie/movie_card.dart';

enum _Shelf { movies, series, documentaries }

/// One service's catalog: its films, series and documentaries.
class StreamingServicePage extends StatefulWidget {
  final StreamingService service;

  const StreamingServicePage({super.key, required this.service});

  @override
  State<StreamingServicePage> createState() => _StreamingServicePageState();
}

class _StreamingServicePageState extends State<StreamingServicePage> {
  Map<_Shelf, List<Movie>> _shelves = const {};
  _Shelf _shelf = _Shelf.movies;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static bool _isDocumentary(Movie m) => m.genres.contains('Documentary');

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final found = await StreamingCatalogs.load(widget.service);
      if (!mounted) return;
      setState(() {
        _shelves = {
          _Shelf.movies:
              found.movies.where((m) => !_isDocumentary(m)).toList(),
          _Shelf.series:
              found.series.where((m) => !_isDocumentary(m)).toList(),
          _Shelf.documentaries: [...found.movies, ...found.series]
              .where(_isDocumentary)
              .toList(),
        };
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('[Streaming] ${widget.service.label} not loaded: $e');
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _isLoading = false;
      });
    }
  }

  String _labelOf(_Shelf shelf) => switch (shelf) {
        _Shelf.movies => context.l10n.navMovies,
        _Shelf.series => context.l10n.navSeries,
        _Shelf.documentaries => context.l10n.catalogDocumentaries,
      };

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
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
                      widget.service.label,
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
            if (!_isLoading && _error == null)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Row(
                  children: [
                    for (final MapEntry(key: shelf, value: titles)
                        in _shelves.entries)
                      if (titles.isNotEmpty)
                        Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: context.rem(AppRem.sm),
                          ),
                          child: SettingChoiceChip(
                            label: '${_labelOf(shelf)} (${titles.length})',
                            selected: shelf == _shelf,
                            onSelect: () => setState(() => _shelf = shelf),
                          ),
                        ),
                  ],
                ),
              ),
            SizedBox(height: context.rem(AppRem.ms)),
            Expanded(child: _buildTitles(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildTitles(BuildContext context) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: AppColors.accent));
    }
    if (_error != null) {
      return ErrorView(
        title: context.l10n.catalogCouldNotLoadWhat(widget.service.label),
        error: _error,
        onRetry: _load,
      );
    }
    final titles = _shelves[_shelf] ?? const <Movie>[];
    final inset = AppSpacing.pageInset(context);
    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        // A new shelf starts at its top, not where the last one was left.
        key: ValueKey(_shelf),
        padding: EdgeInsets.fromLTRB(
          inset,
          0,
          inset,
          context.rem(AppRem.pageTail),
        ),
        gridDelegate: posterGridDelegate(
          contentWidth: constraints.maxWidth - inset * 2,
          // As many as fit at the shared card width, never fewer than three.
          crossAxisCount: math.max(
            3,
            (constraints.maxWidth - inset * 2) ~/ context.rem(AppRem.cardMax),
          ),
          crossAxisSpacing: context.rem(AppRem.ms),
          mainAxisSpacing: context.rem(AppRem.ms),
          scale: AppUnits.scaleOf(context),
        ),
        itemCount: titles.length,
        itemBuilder: (context, i) => MovieCard(movie: titles[i]),
      ),
    );
  }
}

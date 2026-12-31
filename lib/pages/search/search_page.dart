import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';

import '../../services/app_spacing.dart';
import '../../models/movie/movie.dart';
import '../../models/movie/movie_section.dart';
import '../../models/stream/stream_model.dart';
import '../../models/anime/anime_media.dart';
import '../../services/addon/addon_manager.dart';
import '../../services/anime/anilist_service.dart';
import '../../services/metadata/metadata_service.dart';
import '../../utils/fullscreen_navigator.dart';
import '../../widgets/common/first_focus_scope.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../utils/search_scope.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../utils/search_result_filters.dart';
import '../../widgets/anime/anime_slider_section.dart';
import '../../widgets/search/search_filter_bar.dart';
import '../../widgets/movie/movie_slider_section.dart';
import '../anime/anime_details_page.dart';
import '../../widgets/search/magnet_files_view.dart';
import '../player/player_screen.dart';
import '../settings/addons_settings_page.dart';
import '../../services/theme/app_colors.dart';
import '../../services/app_units.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  
  Timer? _debounce;
  bool _isLoading = false;
  List<MovieSection> _results = [];
  List<AnimeMedia> _animeResults = [];
  String _lastQuery = '';

  /// Bumped on every search so a slow reply from an earlier one cannot land
  /// on top of a newer result set. Comparing queries is not enough: changing
  /// a chip re-searches the same text with a different filter.
  int _searchSeq = 0;

  /// Which content types to search. Everything, wherever the user came from:
  /// seeding it with the section they were in answered "no results" to the
  /// name of a series typed from Movies. The chips narrow it.
  SearchFilter _typeFilter = SearchFilter.all;

  /// Whether the last search came back empty because a catalog did not answer.
  bool _failed = false;

  /// Whether the results of this search may take the focus. Never while the
  /// query is still being typed: the text field would lose it, and on a phone
  /// that closes the keyboard in the middle of a word.
  bool _resultsTakeFocus = false;

  /// The narrowing filters and the order, the same on every type (see
  /// [SearchFilterBar]). Applied to the results that came back, so changing
  /// one is instant and costs no request.
  int? _decade;
  int? _minRating;
  SearchSort _sort = SearchSort.relevance;

  /// The genre picked, if any. Anime results carry their genres and score; a
  /// film or series result has neither, so both are read from its metadata
  /// into [_details] once a genre or a minimum rating is on, and kept for the
  /// rest of the session.
  String? _genre;
  final Map<String, ({List<String> genres, String? rating})> _details = {};
  bool _detailsLoading = false;

  /// Bumped on every read of details, so one that was overtaken does not
  /// announce the end of the one that replaced it.
  int _detailsRun = 0;

  /// Titles whose details are read per batch, so the list fills in as they
  /// arrive instead of waiting for the slowest one.
  static const int _detailsBatchSize = 8;

  bool _isMagnetMode = false;
  String _magnetQuery = '';

  static bool _isMagnetLink(String text) {
    final trimmed = text.trim();
    if (trimmed.toLowerCase().startsWith('magnet:')) return true;
    if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(trimmed)) return true;
    if (RegExp(r'^[a-zA-Z2-7]{32}$').hasMatch(trimmed)) return true;
    return false;
  }

  static bool _isStreamLink(String text) {
    final trimmed = text.trim();
    final lower = trimmed.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return false;
    }
    return true;
  }

  void _playDirectStream(String url) {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    String title = 'Direct Stream';
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last;
      if (last.isNotEmpty) {
        title = Uri.decodeComponent(last);
      }
    }

    pushFullscreenPage(
      PlayerScreen(
        source: StreamSource(
          name: 'Direct Stream',
          title: title,
          url: trimmed,
          addonName: 'Direct Stream',
        ),
        title: title,
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _results.clear();
        _animeResults.clear();
        _isLoading = false;
        _failed = false;
        _lastQuery = '';
        _isMagnetMode = false;
        _magnetQuery = '';
      });
      return;
    }

    if (_isStreamLink(trimmed)) {
      _playDirectStream(trimmed);
      return;
    }

    if (_isMagnetLink(trimmed)) {
      setState(() {
        _isMagnetMode = true;
        _magnetQuery = trimmed;
        _isLoading = false;
        _results.clear();
        _animeResults.clear();
      });
      return;
    } else if (_isMagnetMode) {
      setState(() {
        _isMagnetMode = false;
        _magnetQuery = '';
      });
    }

    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (trimmed != _lastQuery) {
        _performSearch(trimmed, takeFocus: false);
      }
    });
  }

  /// [takeFocus] moves a remote on to the first result, for a search that was
  /// asked for rather than one that runs while typing.
  void _performSearch(String query, {bool takeFocus = true}) async {
    // Submitting from the keyboard gets here before the typing timer does.
    _debounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    if (_isStreamLink(trimmed)) {
      _playDirectStream(trimmed);
      return;
    }

    if (_isMagnetLink(trimmed)) {
      setState(() {
        _isMagnetMode = true;
        _magnetQuery = trimmed;
        _isLoading = false;
        _results.clear();
        _animeResults.clear();
      });
      return;
    }

    final seq = ++_searchSeq;
    setState(() {
      _isLoading = true;
      _failed = false;
      _lastQuery = trimmed;
      _resultsTakeFocus = takeFocus;
      _isMagnetMode = false;
      _results = [];
      _animeResults = [];
    });

    // Both catalogs are asked at once and each is shown as it answers: they
    // are separate APIs, so a slow or failing AniList must not hold back a
    // film the addons already found.
    var failed = false;
    Future<void> show<T>(Future<List<T>> search, void Function(List<T>) put) async {
      List<T> found;
      try {
        found = await search;
      } catch (e) {
        debugPrint('[Search] "$trimmed": $e');
        failed = true;
        return;
      }
      // A newer query (or a chip change) may have started meanwhile -- its
      // own results are the ones to show.
      if (!mounted || seq != _searchSeq || found.isEmpty) return;
      setState(() {
        put(found);
        _isLoading = false;
      });
    }

    await Future.wait([
      if (_typeFilter.searchesAddons)
        show(
          AddonManager.instance.searchAll(
            trimmed,
            contentType: _typeFilter.addonContentType,
          ),
          (found) => _results = found,
          // Before the page draws, or it would say there is nothing.
        ).then((_) => _loadDetails()),
      if (_typeFilter.searchesAnime)
        show(
          AnilistService.instance.searchAnime(trimmed),
          (found) => _animeResults = found,
        ),
    ]);
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _isLoading = false;
      _failed = failed;
    });
  }

  void _onGenreChanged(String? genre) {
    setState(() => _genre = genre);
    _loadDetails();
  }

  void _onMinRatingChanged(int? rating) {
    setState(() => _minRating = rating);
    _loadDetails();
  }

  static String _detailsKey(Movie movie) =>
      '${movie.addonBaseUrl}|${movie.type}|${movie.id}';

  List<String>? _genresOf(Movie movie) => _details[_detailsKey(movie)]?.genres;

  double? _ratingOf(Movie movie) =>
      movieRatingOf(movie) ??
      double.tryParse(_details[_detailsKey(movie)]?.rating ?? '');

  bool get _needsDetails => _genre != null || _minRating != null;

  /// Reads the details of the titles not looked up yet, a batch at a time.
  /// Stops when no filter needs them, and leaves a title it could not read
  /// unrecorded, so the next pick asks for it again.
  Future<void> _loadDetails() async {
    if (!mounted || !_needsDetails) return;
    final pending = [
      for (final section in _results)
        for (final movie in section.movies)
          if (!_details.containsKey(_detailsKey(movie)) &&
              (_genre != null || movieRatingOf(movie) == null))
            movie,
    ];
    if (pending.isEmpty) return;
    final run = ++_detailsRun;
    final seq = _searchSeq;
    setState(() => _detailsLoading = true);
    try {
      for (var i = 0; i < pending.length; i += _detailsBatchSize) {
        if (!mounted ||
            !_needsDetails ||
            run != _detailsRun ||
            seq != _searchSeq) {
          return;
        }
        final batch = pending.skip(i).take(_detailsBatchSize);
        final found = await Future.wait(batch.map(_fetchDetails));
        if (!mounted) return;
        setState(() => _details.addEntries(found.nonNulls));
      }
    } finally {
      if (mounted && run == _detailsRun) {
        setState(() => _detailsLoading = false);
      }
    }
  }

  Future<MapEntry<String, ({List<String> genres, String? rating})>?>
      _fetchDetails(Movie movie) async {
    try {
      final detail = await MetadataService.fetchMeta(
        baseUrl: movie.addonBaseUrl,
        type: movie.type,
        imdbId: movie.id,
      );
      if (detail == null) return null;
      return MapEntry(
        _detailsKey(movie),
        (genres: detail.genres, rating: detail.imdbRating),
      );
    } catch (e) {
      debugPrint('[Search] details for ${movie.name} not read: $e');
      return null;
    }
  }

  void _onTypeChanged(SearchFilter value) {
    if (value == _typeFilter) return;
    setState(() {
      _typeFilter = value;
      // Results from the old filter would otherwise sit there looking like
      // an answer to the new one until the request came back.
      _results = [];
      _animeResults = [];
    });
    if (_lastQuery.isNotEmpty) {
      _performSearch(_lastQuery, takeFocus: !_focusNode.hasFocus);
    }
  }

  /// Anime rows lead when the Anime chip is active and trail otherwise, so
  /// whichever catalog the user asked for is the one at the top.
  List<Widget> _resultSections() {
    final anime = filterAnime(
      _animeResults,
      decade: _decade,
      minRating: _minRating?.toDouble(),
      genre: _genre,
      sort: _sort,
    );
    final sections = filterSections(
      _results,
      decade: _decade,
      minRating: _minRating?.toDouble(),
      genre: _genre,
      genreOf: _genresOf,
      ratingOf: _ratingOf,
      sort: _sort,
    );
    final animeSection = anime.isEmpty
        ? null
        : AnimeSliderSection(
            title: context.l10n.navAnime,
            subtitle: context.l10n.searchFromAniList,
            animeList: anime,
            onAnimeTap: (anime) =>
                pushPage(context, AnimeDetailsPage(anime: anime)),
          );
    return [
      if (_typeFilter == SearchFilter.anime && animeSection != null) animeSection,
      for (final section in sections)
        MovieSliderSection(section: _titledByType(section)),
      if (_typeFilter != SearchFilter.anime && animeSection != null) animeSection,
    ];
  }

  /// A result row named for what it holds. The catalog's own name says how it
  /// is browsed, and most are called "Popular": films and series came back as
  /// two rows with the same heading.
  MovieSection _titledByType(MovieSection section) {
    final title = switch (section.contentType) {
      'movie' => context.l10n.navMovies,
      'series' => context.l10n.navSeries,
      _ => section.title,
    };
    return MovieSection(
      title: title,
      subtitle: section.subtitle,
      contentType: section.contentType,
      addonBaseUrl: section.addonBaseUrl,
      catalog: section.catalog,
      movies: section.movies,
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight + 10),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              padding: EdgeInsets.only(
                top: AppSpacing.floatingTopInset(context),
                bottom: context.rem(AppRem.sm),
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.canvas.withValues(alpha: 0.90),
                    AppColors.canvas.withValues(alpha: 0.60),
                  ],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: AppColors.inkAlpha(0.06),
                  ),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(width: AppSpacing.pageInset(context)),
                  const GlassBackButton(),
                  SizedBox(width: context.rem(0.625)),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: context.rem(AppRem.md)),
                      child: Container(
                        height: context.rem(2.625),
                        decoration: BoxDecoration(
                          color: AppColors.inkAlpha(0.06),
                          borderRadius: BorderRadius.circular(context.rem(AppRem.radiusMd)),
                          border: Border.all(
                            color: AppColors.inkAlpha(0.1),
                          ),
                        ),
                        child: TextField(
                          controller: _searchController,
                          focusNode: _focusNode,
                          autofocus: true,
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: AppType.bodyLg,
                            fontWeight: FontWeight.w500,
                          ),
                          textInputAction: TextInputAction.search,
                          onChanged: _onSearchChanged,
                          onSubmitted: _performSearch,
                          decoration: InputDecoration(
                            hintText: context.l10n.searchPromptOrPaste(
                              _typeFilter.scopeLabel(context.l10n),
                            ),
                            hintStyle: TextStyle(
                              color: AppColors.inkAlpha(0.35),
                              fontSize: AppType.body,
                            ),
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: context.rem(AppRem.md),
                              vertical: context.rem(AppRem.ms),
                            ),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    tooltip: context.l10n.commonClose,
                                    icon: Icon(Icons.close_rounded, size: context.rem(AppRem.iconSm)),
                                    color: AppColors.inkAlpha(0.60),
                                    onPressed: () {
                                      _searchController.clear();
                                      _onSearchChanged('');
                                    },
                                  )
                                : Icon(
                                    Icons.search_rounded,
                                    size: context.rem(AppRem.icon),
                                    color: AppColors.inkSubtle,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // The blurred bar overlays the body (extendBodyBehindAppBar), so
          // the band is reserved here rather than as scroll padding -- that
          // keeps the chips fixed under it instead of scrolling away with
          // the results.
          SizedBox(height: topPadding + kToolbarHeight + context.rem(0.625)),
          if (!_isMagnetMode)
            SearchFilterBar(
              type: _typeFilter,
              onTypeChanged: _onTypeChanged,
              decade: _decade,
              onDecadeChanged: (v) => setState(() => _decade = v),
              minRating: _minRating,
              onMinRatingChanged: _onMinRatingChanged,
              genre: _genre,
              onGenreChanged: _onGenreChanged,
              sort: _sort,
              onSortChanged: (v) => setState(() => _sort = v),
            ),
          Expanded(
            child: _buildResults(),
          ),
        ],
      ),
    );
  }

  Widget _buildResults() {
    if (_isMagnetMode && _magnetQuery.isNotEmpty) {
      return MagnetFilesView(key: ValueKey(_magnetQuery), magnet: _magnetQuery);
    }
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }

    final sections = _resultSections();
    // Details are being read: until a title's own arrive it is not in the
    // list, so "no results" would be a lie while the reads are in flight.
    if (sections.isEmpty && _detailsLoading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }
    if (sections.isNotEmpty) {
      return FirstFocusScope(
        // Nor when the field was picked again before the answer came.
        ready: _resultsTakeFocus && !_focusNode.hasFocus,
        child: ListView.builder(
          clipBehavior: Clip.none,
          padding: EdgeInsets.only(
            top: context.rem(AppRem.sm),
            bottom: context.rem(2.5) + MediaQuery.paddingOf(context).bottom,
          ),
          physics: const BouncingScrollPhysics(),
          itemCount: sections.length,
          itemBuilder: (context, index) => sections[index],
        ),
      );
    }

    if (_results.isNotEmpty || _animeResults.isNotEmpty) {
      return _buildDeadEnd(
        Icons.filter_alt_off_rounded,
        context.l10n.searchAllFiltered,
        actionIcon: Icons.close_rounded,
        actionLabel: context.l10n.searchClearFilters,
        onAction: _clearFilters,
      );
    }
    if (_failed) {
      return _buildDeadEnd(
        Icons.cloud_off_rounded,
        context.l10n.searchFailed,
        actionIcon: Icons.refresh_rounded,
        actionLabel: context.l10n.commonTryAgain,
        onAction: () => _performSearch(_lastQuery),
      );
    }
    // "No results" would send the viewer looking for another spelling, when
    // nothing was asked in the first place.
    if (_lastQuery.isNotEmpty && _typeFilter.searchesAddons && !_canSearch) {
      return _buildDeadEnd(
        Icons.extension_off_rounded,
        context.l10n.searchNoAddon,
        actionIcon: Icons.extension_rounded,
        actionLabel: context.l10n.searchOpenAddons,
        onAction: _openAddons,
      );
    }
    if (_lastQuery.isNotEmpty) {
      return _buildPlaceholder(
        Icons.search_off_rounded,
        64,
        0.2,
        context.l10n.commonNoResultsFor(_lastQuery),
      );
    }
    return _buildPlaceholder(
      Icons.manage_search_rounded,
      72,
      0.15,
      context.l10n.searchPrompt(_typeFilter.scopeLabel(context.l10n)),
    );
  }

  /// Whether any addon in use has a catalog that takes a search.
  static bool get _canSearch => AddonManager.instance.activeSearchAddons.any(
        (addon) => addon.manifest.catalogs.any((c) => c.supportsSearch),
      );

  void _clearFilters() => setState(() {
        _decade = null;
        _minRating = null;
        _genre = null;
      });

  Future<void> _openAddons() async {
    await pushPage(context, const AddonsSettingsPage());
    if (mounted && _lastQuery.isNotEmpty) _performSearch(_lastQuery);
  }

  /// Nothing to show, why, and the way out of it.
  Widget _buildDeadEnd(
    IconData icon,
    String label, {
    required IconData actionIcon,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(child: _buildPlaceholder(icon, 64, 0.2, label)),
        TextButton.icon(
          icon: Icon(actionIcon),
          label: Text(actionLabel),
          onPressed: onAction,
        ),
      ],
    );
  }

  Widget _buildPlaceholder(
    IconData icon,
    double size,
    double iconAlpha,
    String label,
  ) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.pageInset(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: size, color: AppColors.ink.withValues(alpha: iconAlpha)),
            SizedBox(height: context.rem(AppRem.md)),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.inkAlpha(0.5),
                fontSize: AppType.bodyLg,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

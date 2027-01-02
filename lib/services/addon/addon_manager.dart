import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/addon/addon.dart';
import '../../models/movie/movie.dart';
import '../../models/movie/movie_detail.dart';
import '../../models/movie/movie_section.dart';
import '../../utils/genre_names.dart';
import '../../utils/search/relevance_scorer.dart';
import '../../utils/search/smart_search.dart';
import '../metadata/metadata_service.dart';

/// Manages installed Stremio metadata addons.
///
/// - Persists addon list + enabled state to SharedPreferences.
/// - On first launch, installs Cinemeta as default.
/// - Provides [fetchAllHomeSections] to aggregate catalogs across all active addons.
class AddonManager {
  AddonManager._();
  static final AddonManager instance = AddonManager._();

  static const String _storageKey = 'installed_addons_v4';

  /// The addon a fresh install starts with.
  ///
  /// Overridable only so a test can point the bootstrap at an address that
  /// refuses instantly: CI has a working network, so a test that needs the
  /// *failure* path cannot get one by asking for the real URL.
  @visibleForTesting
  static String defaultAddonUrl = 'https://v3-cinemeta.strem.io';

  /// Films whose copyright has run out, so there is something to press play on
  /// before the user has chosen any addon of their own.
  @visibleForTesting
  static String starterAddonUrl =
      'https://caching.stremio.net/publicdomainmovies.now.sh';

  /// Set once the starter was installed. It is offered once: removing it is an
  /// answer, and it must not come back.
  static const _starterKey = 'starter_addon_v1';

  List<InstalledAddon> _addons = [];
  bool _initialized = false;

  List<InstalledAddon> get addons => List.unmodifiable(_addons);

  List<InstalledAddon> get activeAddons =>
      _addons.where((a) => a.enabled).toList();

  List<InstalledAddon> get activeCatalogAddons =>
      _addons.where((a) => a.isCatalogsActive).toList();

  List<InstalledAddon> get activeSearchAddons =>
      _addons.where((a) => a.isSearchActive).toList();

  /// The catalogs a search asks, of one [contentType] or of all.
  ///
  /// The default catalog is always asked for films and series, installed or
  /// not: many addons only list what is popular or search a small collection,
  /// and with nothing but those a well-known film was not found. What a title
  /// can be played with is another matter, asked on its page.
  List<({String baseUrl, String name, AddonCatalog catalog})> searchCatalogs({
    String? contentType,
  }) {
    final found = [
      for (final addon in activeSearchAddons)
        for (final catalog in addon.manifest.catalogs)
          if (catalog.supportsSearch &&
              (contentType == null || catalog.type == contentType))
            (
              baseUrl: addon.baseUrl,
              name: addon.manifest.name,
              catalog: catalog,
            ),
    ];
    return [
      ...found,
      for (final type in const ['movie', 'series'])
        if ((contentType == null || contentType == type) &&
            !found.any(
              (f) => f.baseUrl == defaultAddonUrl && f.catalog.type == type,
            ))
          (
            baseUrl: defaultAddonUrl,
            name: 'Cinemeta',
            catalog: AddonCatalog(type: type, id: 'top', supportsSearch: true),
          ),
    ];
  }

  List<InstalledAddon> get activeSubtitleAddons =>
      _addons.where((a) => a.isSubtitlesActive).toList();

  List<InstalledAddon> get activeStreamAddons =>
      _addons.where((a) => a.isStreamsActive).toList();

  // ── Initialization ────────────────────────────────────────────────────

  /// Whether the first-launch default install still owes us an attempt.
  ///
  /// Distinct from [_initialized]: a stored empty list is legitimate, because
  /// the user can remove every addon. This is only true when the app has
  /// never successfully written a set.
  bool _defaultsPending = false;
  DateTime? _lastDefaultsAttempt;

  /// The first-launch install while it runs, so a page asks for its result
  /// rather than starting a second one.
  Future<void>? _installing;

  Future<void> initialize() async {
    if (_initialized) return;

    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_storageKey);

    if (stored != null) {
      try {
        final list = jsonDecode(stored) as List<dynamic>;
        _addons = list
            .map((e) => InstalledAddon.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _addons = [];
      }
    }

    // First launch → install Cinemeta, without waiting for it: `main()` awaits
    // this before `runApp`, so a dead network held the app on a blank screen
    // for the whole 15-second timeout. [ensureReady] waits for it instead,
    // where there is a page to show a spinner on.
    if (stored == null) {
      _defaultsPending = true;
      _installing = _tryInstallDefaults();
    }

    _initialized = true;
    // Not for someone who removed everything: an empty set is a choice too.
    if (!(prefs.getBool(_starterKey) ?? false) &&
        (stored == null || _addons.isNotEmpty)) {
      // After the catalog, so that one keeps the first place, and without
      // holding up the pages that wait for it.
      unawaited((_installing ?? Future.value()).then((_) => _installStarter()));
    }
  }

  Future<void> _installStarter() async {
    try {
      // The catalog comes first or not at all this time.
      if (_defaultsPending) return;
      if (!_addons.any((a) => a.baseUrl == starterAddonUrl)) {
        await addAddon(starterAddonUrl);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_starterKey, true);
    } catch (e) {
      // Tried again on the next launch.
      debugPrint('[AddonManager] starter addon not installed: $e');
    }
  }

  Future<void> _tryInstallDefaults() async {
    _lastDefaultsAttempt = DateTime.now();
    try {
      await addAddon(defaultAddonUrl);
      _defaultsPending = false;
    } catch (_) {
      // Stays pending. [ensureReady] retries when a page next asks for a
      // catalog, so this costs a pull to refresh rather than a restart.
    }
  }

  @visibleForTesting
  bool get defaultsPendingForTest => _defaultsPending;

  @visibleForTesting
  DateTime? get lastDefaultsAttemptForTest => _lastDefaultsAttempt;

  /// Return the singleton to its pre-initialize state, so each test starts
  /// from a fresh install rather than from whatever the last one left.
  @visibleForTesting
  void resetForTest() {
    _addons = [];
    _initialized = false;
    _defaultsPending = false;
    _lastDefaultsAttempt = null;
    _installing = null;
  }

  /// Re-attempt what [initialize] could not finish, before reading catalogs.
  ///
  /// The first network call an app makes is the one most likely to fail: DNS
  /// is cold, the connection pool is empty, and on mobile the radio may still
  /// be waking. That one attempt at startup used to be the only one -- it
  /// caught its own exception, marked itself initialized and left the session
  /// with no addons, so every catalog page showed its error card until the
  /// app was restarted. That is what "it fails the first time I open it and
  /// works after a reload" was.
  ///
  /// Returns immediately once the defaults are in place, which is every call
  /// but the first few.
  Future<void> ensureReady() async {
    if (!_initialized) await initialize();
    await _installing;
    if (!_defaultsPending) return;

    // Throttled: a genuinely offline user should reach the page's error card
    // and its retry button, not sit through a fresh timeout on every read.
    final last = _lastDefaultsAttempt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 5)) {
      return;
    }
    await _tryInstallDefaults();
  }

  // ── Add / Remove / Toggle ─────────────────────────────────────────────

  /// Install an addon by its base URL or manifest URL.
  Future<InstalledAddon> addAddon(String url) async {
    String baseUrl = url.trim();

    // Convert stremio:// or stremio: URI scheme to https://
    if (baseUrl.startsWith('stremio://')) {
      baseUrl = 'https://${baseUrl.substring('stremio://'.length)}';
    } else if (baseUrl.startsWith('stremio:')) {
      baseUrl = 'https://${baseUrl.substring('stremio:'.length)}';
    } else if (!baseUrl.startsWith('http://') && !baseUrl.startsWith('https://')) {
      baseUrl = 'https://$baseUrl';
    }

    if (baseUrl.endsWith('/manifest.json')) {
      baseUrl = baseUrl.substring(0, baseUrl.length - '/manifest.json'.length);
    }
    if (baseUrl.endsWith('/')) {
      baseUrl = baseUrl.substring(0, baseUrl.length - 1);
    }

    // Duplicate check by URL
    if (_addons.any((a) => a.baseUrl == baseUrl)) {
      throw Exception('This addon is already installed');
    }

    final manifest = await MetadataService.fetchManifest(baseUrl);

    // Duplicate check by addon ID
    if (_addons.any((a) => a.manifest.id == manifest.id)) {
      throw Exception('An addon with ID "${manifest.id}" is already installed');
    }

    final addon = InstalledAddon(
      baseUrl: baseUrl,
      manifest: manifest,
      enabled: true,
    );

    _addons.add(addon);
    MetadataService.clearCache();
    await _save();
    return addon;
  }

  Future<void> removeAddon(String addonId) async {
    _addons.removeWhere((a) => a.manifest.id == addonId);
    MetadataService.clearCache();
    await _save();
  }

  Future<void> toggleAddon(String addonId, bool enabled) async {
    for (final addon in _addons) {
      if (addon.manifest.id == addonId) {
        addon.enabled = enabled;
        break;
      }
    }
    MetadataService.clearCache();
    await _save();
  }

  Future<void> updateAddonFeature({
    required String addonId,
    bool? enableCatalogs,
    bool? enableSearch,
    bool? enableSubtitles,
    bool? enableStreams,
  }) async {
    for (final addon in _addons) {
      if (addon.manifest.id == addonId) {
        if (enableCatalogs != null) addon.enableCatalogs = enableCatalogs;
        if (enableSearch != null) addon.enableSearch = enableSearch;
        if (enableSubtitles != null) addon.enableSubtitles = enableSubtitles;
        if (enableStreams != null) addon.enableStreams = enableStreams;
        break;
      }
    }
    MetadataService.clearCache();
    await _save();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_addons.map((a) => a.toJson()).toList()),
    );
  }

  // ── Home sections ─────────────────────────────────────────────────────

  /// Fetch all home page sections from every active addon's catalogs.
  /// Each addon's catalogs are fetched concurrently.
  Future<List<MovieSection>> fetchAllHomeSections() async {
    final active = activeCatalogAddons;

    final addonFutures = active.map(_fetchAddonSections);
    final results = await Future.wait(addonFutures);

    final allSections = <MovieSection>[];
    for (final sections in results) {
      allSections.addAll(sections);
    }

    return allSections;
  }

  /// Streams home page sections one by one as they load, so the UI can populate dynamically.
  Stream<MovieSection> streamHomeSections() async* {
    final active = activeCatalogAddons;
    final List<Future<MovieSection?>> sectionFutures = [];

    // 1. Kick off all network requests concurrently
    for (final addon in active) {
      // Only auto-load catalogs where NO extra has isRequired: true
      final catalogsToFetch = addon.manifest.catalogs.where((c) => c.canAutoLoadOnHome).toList();

      for (final catalog in catalogsToFetch) {
        sectionFutures.add(() async {
          try {
            final movies = await MetadataService.fetchCatalog(
              baseUrl: addon.baseUrl,
              type: catalog.type,
              catalogId: catalog.id,
            );

            if (movies.isEmpty) return null;

            return MovieSection(
              title: _catalogDisplayName(catalog),
              subtitle: addon.manifest.name,
              contentType: catalog.type,
              addonBaseUrl: addon.baseUrl,
              catalog: catalog,
              movies: movies,
            );
          } catch (_) {
            return null; // Gracefully handle failure
          }
        }());
      }
    }

    // 2. Yield them in order so the UI stays stable (top addons appear first)
    for (final future in sectionFutures) {
      final section = await future;
      if (section != null) yield section;
    }
  }

  Future<List<MovieSection>> _fetchAddonSections(
    InstalledAddon addon,
  ) async {
    // Only auto-load catalogs where NO extra has isRequired: true
    final catalogsToFetch = addon.manifest.catalogs.where((c) => c.canAutoLoadOnHome).toList();

    final futures = catalogsToFetch.map((catalog) async {
      try {
        final movies = await MetadataService.fetchCatalog(
          baseUrl: addon.baseUrl,
          type: catalog.type,
          catalogId: catalog.id,
        );

        return MovieSection(
          title: _catalogDisplayName(catalog),
          subtitle: addon.manifest.name,
          contentType: catalog.type,
          addonBaseUrl: addon.baseUrl,
          catalog: catalog,
          movies: movies,
        );
      } catch (_) {
        return null;
      }
    }).toList();

    final results = await Future.wait(futures);

    return results
        .where((s) => s != null && s.movies.isNotEmpty)
        .cast<MovieSection>()
        .toList();
  }

  /// Fetch catalogs of a single content type (e.g. 'movie' or 'series') across
  /// all active addons, so a section renders only content of that type.
  ///
  /// This is stricter than [fetchAllHomeSections] + client-side filtering:
  /// it only requests catalogs whose manifest declares the requested type, so
  /// a Series section never receives movie-typed catalogs.
  ///
  /// If every catalog request for [type] fails (as opposed to succeeding
  /// with zero results), rethrows the last error instead of returning an
  /// empty list — otherwise a transient network failure is indistinguishable
  /// from "this type genuinely has no content", and the caller can't offer
  /// a retry for something that was never really empty.
  Future<List<MovieSection>> fetchByType(String type) async {
    await ensureReady();
    final active = activeAddons;
    final futures = <Future<MovieSection?>>[];
    Object? lastError;
    var attempted = 0;

    for (final addon in active) {
      final typeCatalogs = addon.manifest.catalogs
          .where((c) => c.type == type)
          .toList();

      for (final catalog in typeCatalogs) {
        attempted++;
        futures.add(() async {
          try {
            final movies = await MetadataService.fetchCatalog(
              baseUrl: addon.baseUrl,
              type: catalog.type,
              catalogId: catalog.id,
            );
            if (movies.isEmpty) return null;

            // Keep only items whose real type matches the requested type.
            // Items now carry the catalog type as a fallback, so a movie-typed
            // catalog that returns series is filtered out here.
            final typedMovies = movies
                .where((m) => m.type == type)
                .map((m) => Movie(
                      id: m.id,
                      name: m.name,
                      poster: m.poster,
                      year: m.year,
                      type: type,
                      addonBaseUrl: m.addonBaseUrl,
                    ))
                .toList();
            if (typedMovies.isEmpty) return null;

            return MovieSection(
              title: _catalogDisplayName(catalog),
              subtitle: addon.manifest.name,
              contentType: type,
              addonBaseUrl: addon.baseUrl,
              catalog: catalog,
              movies: typedMovies,
            );
          } catch (e) {
            lastError = e;
            return null; // Gracefully handle failure -- see if-check below
          }
        }());
      }
    }

    final results = await Future.wait(futures);
    var sections = results
        .where((s) => s != null && s.movies.isNotEmpty)
        .cast<MovieSection>()
        .toList();

    // One retry for the catalogs that failed. The first network burst an app
    // makes is the one most likely to lose entries: DNS is cold, the
    // connection pool is empty, and a 15s timeout on one slow host would
    // otherwise drop its whole row for the session -- which is what "the
    // list is sometimes short" was. A failed catalog is retried once here,
    // before the page renders, rather than waiting for a pull-to-refresh
    // the user has no way of knowing they need.
    final failedCount = attempted - sections.length;
    if (failedCount > 0 && sections.isNotEmpty) {
      final retryFutures = <Future<MovieSection?>>[];
      for (final addon in active) {
        for (final catalog in addon.manifest.catalogs) {
          if (catalog.type != type) continue;
          if (sections.any((s) =>
              s.addonBaseUrl == addon.baseUrl &&
              s.catalog.id == catalog.id)) {
            continue; // already have it
          }
          retryFutures.add(() async {
            try {
              final movies = await MetadataService.fetchCatalog(
                baseUrl: addon.baseUrl,
                type: catalog.type,
                catalogId: catalog.id,
              );
              if (movies.isEmpty) return null;
              final typedMovies = movies
                  .where((m) => m.type == type)
                  .map((m) => Movie(
                        id: m.id,
                        name: m.name,
                        poster: m.poster,
                        year: m.year,
                        type: type,
                        addonBaseUrl: m.addonBaseUrl,
                      ))
                  .toList();
              if (typedMovies.isEmpty) return null;
              return MovieSection(
                title: _catalogDisplayName(catalog),
                subtitle: addon.manifest.name,
                contentType: type,
                addonBaseUrl: addon.baseUrl,
                catalog: catalog,
                movies: typedMovies,
              );
            } catch (_) {
              return null; // Second failure: really gone, see if-check below
            }
          }());
        }
      }
      final retried = await Future.wait(retryFutures);
      sections = sections +
          retried
              .where((s) => s != null && s.movies.isNotEmpty)
              .cast<MovieSection>()
              .toList();
    }

    if (sections.isEmpty && attempted > 0 && lastError != null) {
      throw lastError!;
    }
    return sections;
  }

  /// Returns all available catalogs from active catalog addons.
  /// Includes selector-only catalogs (e.g. Tag, Performer) for Discover.
  List<({InstalledAddon addon, AddonCatalog catalog})> getAvailableDiscoverCatalogs({
    String? type,
  }) {
    final active = activeCatalogAddons;
    final list = <({InstalledAddon addon, AddonCatalog catalog})>[];
    for (final addon in active) {
      for (final catalog in addon.manifest.catalogs) {
        if (type != null && type.isNotEmpty && catalog.type != type) {
          continue;
        }
        list.add((addon: addon, catalog: catalog));
      }
    }
    return list;
  }

  /// Search across every catalog of [searchCatalogs].
  ///
  /// If [contentType] is provided (e.g. 'movie', 'series', 'anime'), only
  /// catalogs of that type are searched, scoping results to a section.
  ///
  /// Throws when nothing was found and a catalog did not answer, because then
  /// "no results" would be a claim nobody checked.
  Future<List<MovieSection>> searchAll(String query, {String? contentType}) async {
    await ensureReady();
    Object? lastError;

    Future<MovieSection?> searchCatalog(
      String baseUrl,
      String addonName,
      AddonCatalog catalog,
    ) async {
      Future<List<Movie>> ask(String text) => MetadataService.search(
            baseUrl: baseUrl,
            type: catalog.type,
            catalogId: catalog.id,
            query: text,
          );
      try {
        final movies = await SmartSearch.run(
          query,
          // One retry: a dropped request must not hide a whole catalog.
          (text) => ask(text).catchError((Object _) => ask(text)),
        );
        if (movies.isEmpty) return null;
        return MovieSection(
          title: _catalogDisplayName(catalog),
          subtitle: addonName,
          contentType: catalog.type,
          addonBaseUrl: baseUrl,
          catalog: catalog,
          movies: movies,
        );
      } catch (e) {
        debugPrint('[AddonManager] $addonName search failed: $e');
        lastError = e;
        return null;
      }
    }

    final results = await Future.wait([
      for (final (:baseUrl, :name, :catalog)
          in searchCatalogs(contentType: contentType))
        searchCatalog(baseUrl, name, catalog),
    ]);
    final sections = _withoutRepeats(results.nonNulls.toList());
    if (sections.isEmpty && lastError != null) throw lastError!;

    // Films or series lead by which of the two was more likely meant, and
    // within each, the catalog whose best answer is closest to the query. Ties
    // keep the addons' order, which `List.sort` alone does not promise.
    final leadType = await _likelierType(sections, query);
    int rowOf(MovieSection s) => s.contentType == leadType ? 0 : 1;
    final scored = [
      for (final (index, section) in sections.indexed)
        (
          index: index,
          section: section,
          score: RelevanceScorer.score(
            title: section.movies.first.name,
            query: query,
          ),
        ),
    ]..sort((a, b) {
        final byType = rowOf(a.section).compareTo(rowOf(b.section));
        if (byType != 0) return byType;
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.index.compareTo(b.index);
      });
    return [for (final entry in scored) entry.section];
  }

  /// Leaves out of the default catalog's rows what an addon of the viewer's
  /// already found, unless they installed that catalog too.
  List<MovieSection> _withoutRepeats(List<MovieSection> sections) {
    if (activeSearchAddons.any((a) => a.baseUrl == defaultAddonUrl)) {
      return sections;
    }
    final own = {
      for (final section in sections)
        if (section.addonBaseUrl != defaultAddonUrl)
          for (final movie in section.movies) (section.contentType, movie.id),
    };
    if (own.isEmpty) return sections;
    final kept = <MovieSection>[];
    for (final section in sections) {
      final movies = section.addonBaseUrl == defaultAddonUrl
          ? [
              for (final movie in section.movies)
                if (!own.contains((section.contentType, movie.id))) movie,
            ]
          : section.movies;
      if (movies.isEmpty) continue;
      kept.add(MovieSection(
        title: section.title,
        subtitle: section.subtitle,
        contentType: section.contentType,
        addonBaseUrl: section.addonBaseUrl,
        catalog: section.catalog,
        movies: movies,
      ));
    }
    return kept;
  }

  /// Whether a search meant a film or a series, judged by the best answer of
  /// each. Their titles cannot tell: "solo en casa 2" looks nothing like *Home
  /// Alone 2*, and the row that shared a word with it used to go first.
  static Future<String> _likelierType(
    List<MovieSection> sections,
    String query,
  ) async {
    Future<MovieDetail?> leadOf(String type) async {
      final lead =
          sections.where((s) => s.contentType == type).firstOrNull?.movies.first;
      if (lead == null) return null;
      return MetadataService.fetchMeta(
        // The default catalog knows every IMDb id, and an addon may list titles
        // without having pages for them.
        baseUrl: lead.id.startsWith('tt') ? defaultAddonUrl : lead.addonBaseUrl,
        type: type,
        imdbId: lead.id,
      ).timeout(_leadWait).catchError((Object _) => null);
    }

    final [film, series] =
        await Future.wait([leadOf('movie'), leadOf('series')]);
    if (!sections.any((s) => s.contentType == 'movie')) return 'series';
    return SmartSearch.meansSeries(query, film: film, series: series)
        ? 'series'
        : 'movie';
  }

  /// The order of two rows is not worth holding the results for longer.
  static const _leadWait = Duration(seconds: 2);

  /// Fetch catalogs filtered by a specific genre across all active addons.
  Future<List<MovieSection>> fetchByGenre(String genre) async {
    await ensureReady();
    final active = activeCatalogAddons;
    final futures = <Future<MovieSection?>>[];

    for (final addon in active) {
      // Find catalogs that explicitly support filtering by genre via their 'extra' properties.
      final genreCatalogs = addon.manifest.catalogs.map((c) {
        final isCinemetaTop = addon.manifest.id == 'com.linvo.cinemeta' && c.id == 'top';
        // A list whose options are years or languages has no such genre, and
        // would answer with the same titles whatever it was asked.
        final option = c.genres.isEmpty
            ? (isCinemetaTop ? genre : null)
            : GenreNames.find(genre, c.genres);
        return option == null ? null : (catalog: c, option: option);
      }).nonNulls;

      for (final (:catalog, :option) in genreCatalogs) {
        futures.add(() async {
          try {
            final movies = await MetadataService.fetchCatalog(
              baseUrl: addon.baseUrl,
              type: catalog.type,
              catalogId: catalog.id,
              genre: option,
            );

            if (movies.isEmpty) return null;

            return MovieSection(
              title: '${_catalogDisplayName(catalog)} - $genre',
              subtitle: addon.manifest.name,
              contentType: catalog.type,
              addonBaseUrl: addon.baseUrl,
              catalog: catalog,
              movies: movies,
            );
          } catch (_) {
            return null;
          }
        }());
      }
    }

    final results = await Future.wait(futures);
    return results
        .where((s) => s != null && s.movies.isNotEmpty)
        .cast<MovieSection>()
        .toList();
  }

  /// Generate a human-readable name for a catalog.
  String _catalogDisplayName(AddonCatalog catalog) => catalogDisplayName(catalog);

  String catalogDisplayName(AddonCatalog catalog) {
    if (catalog.name != null && catalog.name!.isNotEmpty) {
      return catalog.name!;
    }

    final typeLabel = catalog.type == 'series'
        ? 'Series'
        : (catalog.type == 'anime'
            ? 'Anime'
            : (catalog.type == 'collections' || catalog.type == 'collection'
                ? 'Collections'
                : (catalog.type == 'movie' ? 'Movies' : catalog.type)));

    switch (catalog.id) {
      case 'top':
        return 'Popular $typeLabel';
      case 'year':
        return 'New $typeLabel';
      case 'imdbRating':
        return 'Top Rated $typeLabel';
      default:
        final id = catalog.id;
        final capitalized =
            id.isEmpty ? id : '${id[0].toUpperCase()}${id.substring(1)}';
        return '$capitalized $typeLabel';
    }
  }
}

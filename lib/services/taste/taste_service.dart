import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/movie/movie.dart';
import '../../models/movie/movie_detail.dart';
import '../../models/movie/movie_section.dart';
import '../addon/addon_manager.dart';
import '../continue_watching/continue_watching_service.dart';
import '../locale/system_language.dart';
import '../metadata/metadata_service.dart';
import '../my_list/my_list_service.dart';
import 'familiar_origin.dart';
import 'famous_titles.dart';

/// What the viewer said they like, and what to suggest because of it.
///
/// Everything stays on the device: the picks are ids in preferences, and the
/// only requests are to the installed addons and the default catalog.
abstract final class TasteService {
  static const _picksKey = 'taste_picks_v1';
  static const _askedKey = 'taste_asked_v1';

  /// How many of the viewer's strongest genres are asked for. More only adds
  /// requests: the tail weighs too little to change the order.
  static const _genresAsked = 5;

  /// How many watched or liked titles are read besides the picks.
  static const _recentSeeds = 10;

  /// As many titles of a type as a row has room for, and some to spare.
  static const _shown = 24;

  /// How many titles are asked where they are from, when their catalog does
  /// not say: each one is a request.
  static const _originsAsked = 48;

  /// Ids of the chosen titles. Pages listen to rebuild their suggestions.
  static final ValueNotifier<Set<String>> picks = ValueNotifier(const {});

  /// Whether the picker was already shown, answered or skipped.
  static bool asked = false;

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    picks.value = (prefs.getStringList(_picksKey) ?? const []).toSet();
    asked = prefs.getBool(_askedKey) ?? false;
  }

  static Future<void> save(Set<String> ids) async {
    asked = true;
    picks.value = Set.unmodifiable(ids);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_picksKey, ids.toList()..sort());
    await prefs.setBool(_askedKey, true);
  }

  /// Marks the picker as seen without touching the picks.
  static Future<void> skip() async {
    asked = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_askedKey, true);
  }

  /// Titles of [type] (`movie` or `series`) for this viewer, best first.
  /// Empty when nothing was picked, or when no addon has genre catalogs.
  static Future<List<Movie>> suggestions(String type) async {
    if (picks.value.isEmpty) return const [];

    final picked =
        famousTitles.where((t) => picks.value.contains(t.id)).toList();
    final recent = await _recentDetails();
    final weights = genreWeights([
      // Picks count double: they were chosen on purpose.
      for (final title in picked) ...[title.genres, title.genres],
      for (final detail in recent)
        if (detail.genres.isNotEmpty) detail.genres,
    ]);
    final top = (weights.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .take(_genresAsked)
        .toList();

    final catalogs = await Future.wait([
      for (final genre in top)
        AddonManager.instance.fetchByGenre(genre.key).catchError((Object e) {
          debugPrint('[Taste] ${genre.key} not read: $e');
          return const <MovieSection>[];
        }),
    ]);
    // A catalog that gives the same titles for two genres did not look at the
    // genre, and says nothing of them the second time.
    final answers = <String>{};
    final ranked = rank(
      [
        for (final (i, sections) in catalogs.indexed)
          for (final section in sections)
            if (section.contentType == type &&
                answers.add([
                  section.addonBaseUrl,
                  section.catalog.id,
                  for (final movie in section.movies) movie.id,
                ].join('|')))
              (
                genre: top[i].key,
                weight: top[i].value,
                titles: section.movies,
              ),
      ],
      exclude: {
        ...picks.value,
        ..._seenIds(),
        for (final title in picked)
          for (final name in {title.name, title.spanishName, title.latinName})
            ?titleKey(name, '${title.year}'),
        ..._seenTitles(),
      },
    );
    return keepFamiliar(
      ranked,
      FamiliarOrigin(SystemLanguage.code, seen: [
        for (final title in picked) ?famousOrigins[title.id],
        for (final detail in recent) ?detail.country,
      ]),
      _originOf,
    );
  }

  /// The first [_shown] of [ranked] that come from somewhere the viewer knows.
  ///
  /// Many catalogs do not say where a title is from, and its own page does:
  /// [originOf] reads it, a few at a time and only as far as is needed.
  @visibleForTesting
  static Future<List<Movie>> keepFamiliar(
    List<Movie> ranked,
    FamiliarOrigin familiar,
    Future<String?> Function(Movie movie) originOf,
  ) async {
    final kept = <Movie>[];
    var asked = 0;
    for (var at = 0; at < ranked.length && kept.length < _shown;) {
      final some = ranked.skip(at).take(_shown).toList();
      at += some.length;
      final origins = await Future.wait([
        for (final movie in some)
          if (movie.country != null || asked++ >= _originsAsked)
            Future.value(movie.country)
          else
            originOf(movie),
      ]);
      for (final (i, movie) in some.indexed) {
        if (familiar.has(origins[i], movie.name)) kept.add(movie);
      }
    }
    return kept;
  }

  static Future<String?> _originOf(Movie movie) => MetadataService.fetchMeta(
        baseUrl: movie.addonBaseUrl,
        type: movie.type,
        imdbId: movie.id,
      )
          .timeout(const Duration(seconds: 6))
          .then<String?>((detail) => detail?.country)
          .catchError((Object _) => null);

  /// How much each genre says about the viewer.
  ///
  /// A title shares one vote among its genres, and a genre is worth less the
  /// more common it is in the picker: nearly half of it is Drama, so without
  /// that correction every viewer would come out a Drama fan.
  @visibleForTesting
  static Map<String, double> genreWeights(Iterable<List<String>> titles) {
    final weights = <String, double>{};
    for (final genres in titles) {
      for (final genre in genres) {
        weights[genre] =
            (weights[genre] ?? 0) + _rarity(genre) / genres.length;
      }
    }
    return weights;
  }

  static double _rarity(String genre) {
    final count = famousTitles.where((t) => t.genres.contains(genre)).length;
    return 1 + math.log(famousTitles.length / (count + 1));
  }

  /// Orders the titles of several genre [catalogs]. One found under more of
  /// the viewer's genres adds up their weights; the place it holds in each
  /// catalog, which is by popularity, settles the rest.
  ///
  /// A genre counts once for each title, by the best place it has there: being
  /// in many catalogs says what addons are installed, not what is liked. And a
  /// title that two addons file under different ids is still one.
  @visibleForTesting
  static List<Movie> rank(
    List<({String genre, double weight, List<Movie> titles})> catalogs, {
    Set<String> exclude = const {},
  }) {
    final scores = <String, Map<String, double>>{};
    final byId = <String, Movie>{};
    final idsOfName = <String, List<({int? year, String id})>>{};
    for (final (:genre, :weight, :titles) in catalogs) {
      for (final (position, movie) in titles.indexed) {
        final key = titleKey(movie.name, movie.year);
        if (exclude.contains(movie.id) || exclude.contains(key)) continue;
        final id = _sameTitle(idsOfName, movie);
        // Where a title is from is not in every catalog.
        if (byId[id]?.country == null &&
            (movie.country != null || byId[id] == null)) {
          byId[id] = movie;
        }
        final score = weight * (1 - 0.5 * position / titles.length);
        scores
            .putIfAbsent(id, () => {})
            .update(genre, (s) => math.max(s, score), ifAbsent: () => score);
      }
    }
    final totals = {
      for (final MapEntry(:key, :value) in scores.entries)
        key: value.values.fold(0.0, (sum, score) => sum + score),
    };
    final ids = totals.keys.toList()
      ..sort((a, b) {
        final byScore = totals[b]!.compareTo(totals[a]!);
        return byScore != 0 ? byScore : a.compareTo(b);
      });
    return [for (final id in ids) byId[id]!];
  }

  /// The id under which [movie] was first seen, by any addon. They disagree on
  /// the year by one, or leave it out of what has just come out.
  static String _sameTitle(
    Map<String, List<({int? year, String id})>> idsOfName,
    Movie movie,
  ) {
    final name = _plainName(movie.name);
    if (name.isEmpty) return movie.id;
    final year = _yearIn(movie.year);
    final others = idsOfName.putIfAbsent(name, () => []);
    for (final other in others) {
      if (other.id == movie.id ||
          year == null ||
          other.year == null ||
          (other.year! - year).abs() <= 1) {
        return other.id;
      }
    }
    others.add((year: year, id: movie.id));
    return movie.id;
  }

  static int? _yearIn(String? text) =>
      int.tryParse(RegExp(r'\d{4}').firstMatch(text ?? '')?.group(0) ?? '');

  static String _plainName(String? name) => (name ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

  /// Tells a title by its name and year, for addons that number their own way.
  /// Null without a year, when it could be another of the same name.
  @visibleForTesting
  static String? titleKey(String? name, String? year) {
    final start = _yearIn(year);
    final plain = _plainName(name);
    return start == null || plain.isEmpty ? null : '$plain $start';
  }

  static Set<String> _seenIds() => {
        for (final item in ContinueWatchingService.historyItems.value) item.id,
        for (final item in ContinueWatchingService.activeItems.value) item.id,
        for (final item in MyListService.items.value)
          if (item.isWatched && item.imdbId != null) item.imdbId!,
      };

  static Set<String> _seenTitles() => {
        for (final item in ContinueWatchingService.historyItems.value)
          ?titleKey(item.title, item.year),
        for (final item in ContinueWatchingService.activeItems.value)
          ?titleKey(item.title, item.year),
        for (final item in MyListService.items.value)
          if (item.isWatched) ?titleKey(item.title, '${item.year}'),
      };

  /// The pages of what was lately watched or liked, so the suggestions follow
  /// the viewer instead of staying where the first screen left them.
  static Future<List<MovieDetail>> _recentDetails() async {
    final seeds = <(String, String)>{
      for (final item in MyListService.items.value)
        if (item.isLiked && item.imdbId != null)
          (item.type == 'movie' ? 'movie' : 'series', item.imdbId!),
      for (final item in ContinueWatchingService.activeItems.value)
        if (item.id.startsWith('tt'))
          (item.type == 'movie' ? 'movie' : 'series', item.id),
    };
    final found = await Future.wait([
      for (final (type, id) in seeds.take(_recentSeeds))
        MetadataService.fetchMeta(baseUrl: '', type: type, imdbId: id)
            .catchError((Object _) => null),
    ]);
    return found.nonNulls.toList();
  }
}

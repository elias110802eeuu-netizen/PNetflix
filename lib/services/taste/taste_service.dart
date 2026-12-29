import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/movie/movie.dart';
import '../../models/movie/movie_section.dart';
import '../addon/addon_manager.dart';
import '../continue_watching/continue_watching_service.dart';
import '../metadata/metadata_service.dart';
import '../my_list/my_list_service.dart';
import 'famous_titles.dart';

/// What the viewer said they like, and what to suggest because of it.
///
/// Everything stays on the device: the picks are ids in preferences, and the
/// only requests are the genre catalogs of the installed addons.
abstract final class TasteService {
  static const _picksKey = 'taste_picks_v1';
  static const _askedKey = 'taste_asked_v1';

  /// How many of the viewer's strongest genres are asked for. More only adds
  /// requests: the tail weighs too little to change the order.
  static const _genresAsked = 5;

  /// How many watched or liked titles are read besides the picks.
  static const _recentSeeds = 10;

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

    final picked = famousTitles.where((t) => picks.value.contains(t.id));
    final recent = await _recentGenres();
    final weights = genreWeights([
      // Picks count double: they were chosen on purpose.
      for (final title in picked) ...[title.genres, title.genres],
      ...recent,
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
    return rank(
      [
        for (final (i, sections) in catalogs.indexed)
          for (final section in sections)
            if (section.contentType == type)
              (weight: top[i].value, titles: section.movies),
      ],
      exclude: {...picks.value, ..._seenIds()},
    );
  }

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
  @visibleForTesting
  static List<Movie> rank(
    List<({double weight, List<Movie> titles})> catalogs, {
    Set<String> exclude = const {},
  }) {
    final scores = <String, double>{};
    final byId = <String, Movie>{};
    for (final (:weight, :titles) in catalogs) {
      for (final (position, movie) in titles.indexed) {
        if (exclude.contains(movie.id)) continue;
        byId.putIfAbsent(movie.id, () => movie);
        final place = 1 - 0.5 * position / titles.length;
        scores[movie.id] = (scores[movie.id] ?? 0) + weight * place;
      }
    }
    final ids = scores.keys.toList()
      ..sort((a, b) {
        final byScore = scores[b]!.compareTo(scores[a]!);
        return byScore != 0 ? byScore : a.compareTo(b);
      });
    return [for (final id in ids) byId[id]!];
  }

  static Set<String> _seenIds() => {
        for (final item in ContinueWatchingService.historyItems.value) item.id,
        for (final item in ContinueWatchingService.activeItems.value) item.id,
        for (final item in MyListService.items.value)
          if (item.isWatched && item.imdbId != null) item.imdbId!,
      };

  /// Genres of what was lately watched or liked, so the suggestions follow
  /// the viewer instead of staying where the first screen left them.
  static Future<List<List<String>>> _recentGenres() async {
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
            .then((detail) => detail?.genres ?? const <String>[])
            .catchError((Object _) => const <String>[]),
    ]);
    return found.where((genres) => genres.isNotEmpty).toList();
  }
}

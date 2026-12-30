import 'package:flutter/foundation.dart';

import '../../models/movie/movie.dart';
import '../../models/movie/movie_year.dart';
import '../metadata/metadata_service.dart';

/// Titles by the day they came out in the real world, not by when an addon
/// added them.
abstract final class ReleaseService {
  static const _catalogUrl = 'https://v3-cinemeta.strem.io';

  /// Below this the catalog's yearly list is mostly titles nobody looks for,
  /// and a cinema premiere would sit among them.
  static const _minPopularity = 1.0;

  /// What came out lately in [type] (`movie` or `series`), newest first, and
  /// what is still to come, soonest first. Throws when nothing could be read,
  /// which is not the same as there being no releases.
  static Future<({List<Movie> latest, List<Movie> upcoming})> load(
    String type,
  ) async {
    final now = DateTime.now();
    Future<List<Movie>> page(String catalog, int skip, [int? year]) =>
        MetadataService.fetchCatalog(
          baseUrl: _catalogUrl,
          type: type,
          catalogId: catalog,
          genre: year?.toString(),
          skip: skip,
        ).catchError((Object e) {
          debugPrint('[Releases] $catalog $year not read: $e');
          return const <Movie>[];
        });
    final pages = await Future.wait([
      for (final skip in const [0, 50, 100]) page('year', skip, now.year),
      // In January the year's own list is nearly empty.
      page('year', 0, now.year - 1),
      for (final skip in const [0, 50, 100]) page('top', skip),
    ]);
    final titles = [for (final p in pages) ...p];
    if (titles.isEmpty) throw StateError('no release catalog answered');
    return sort(titles, now);
  }

  @visibleForTesting
  static ({List<Movie> latest, List<Movie> upcoming}) sort(
    List<Movie> titles,
    DateTime now,
  ) {
    final latest = <Movie>[];
    final upcoming = <Movie>[];
    final seen = <String>{};
    for (final m in titles) {
      if (!seen.add(m.id)) continue;
      if (isUpcoming(m, now)) {
        upcoming.add(m);
      } else if (m.released != null && m.popularity >= _minPopularity) {
        latest.add(m);
      }
    }
    return (latest: byRelease(latest), upcoming: byDue(upcoming));
  }

  /// Dated titles, newest first.
  static List<Movie> byRelease(Iterable<Movie> titles) => titles.toList()
    ..sort((a, b) {
      final byDay = b.released!.compareTo(a.released!);
      return byDay != 0 ? byDay : b.popularity.compareTo(a.popularity);
    });

  /// Titles still to come, soonest first.
  static List<Movie> byDue(Iterable<Movie> titles) =>
      titles.toList()..sort((a, b) => _dueOf(a).compareTo(_dueOf(b)));

  /// Whether [m] has not come out yet. Without a day, its year decides.
  static bool isUpcoming(Movie m, DateTime now) =>
      m.released?.isAfter(now) ?? (startYearOf(m.year) ?? 0) > now.year;

  /// A title with only a year goes after those dated within it.
  static DateTime _dueOf(Movie m) =>
      m.released ?? DateTime(startYearOf(m.year)!, 12, 31);
}

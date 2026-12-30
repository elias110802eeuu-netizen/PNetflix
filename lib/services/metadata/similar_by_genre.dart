import 'package:flutter/foundation.dart';

import '../../models/movie/movie.dart';
import 'metadata_service.dart';

/// Titles like another one, going by their genres. For new releases, about
/// which the places that compare films know nothing yet, and for anything
/// they do not have.
abstract final class SimilarByGenre {
  static const _catalogUrl = 'https://v3-cinemeta.strem.io';
  static const _count = 20;

  /// Whether a title from [year] is too new to have been compared by anyone.
  static bool isTooNew(int? year, DateTime now) =>
      year != null && year >= now.year - 1;

  static Future<List<Movie>> load({
    required String type,
    required String id,
    required List<String> genres,
  }) async {
    final wanted = genres.take(3).toList();
    final found = await Future.wait([
      for (final genre in wanted)
        MetadataService.fetchCatalog(
          baseUrl: _catalogUrl,
          type: type,
          catalogId: 'top',
          genre: genre,
        ).catchError((Object e) {
          debugPrint('[SimilarByGenre] $genre not read: $e');
          return const <Movie>[];
        }),
    ]);
    return rank([for (final f in found) ...f], id: id, genres: wanted);
  }

  /// Those sharing the most of [genres] first, and among equals as the
  /// catalog had them, which is by how much they are watched.
  @visibleForTesting
  static List<Movie> rank(
    List<Movie> found, {
    required String id,
    required List<String> genres,
  }) {
    final seen = {id};
    final titles = [
      for (final m in found)
        if (seen.add(m.id) && (m.poster ?? '').isNotEmpty) m,
    ];
    int shared(Movie m) => m.genres.where(genres.contains).length;
    final order = titles.indexed.toList()
      ..sort((a, b) {
        final byShared = shared(b.$2).compareTo(shared(a.$2));
        return byShared != 0 ? byShared : a.$1.compareTo(b.$1);
      });
    return [for (final (_, m) in order.take(_count)) m];
  }
}

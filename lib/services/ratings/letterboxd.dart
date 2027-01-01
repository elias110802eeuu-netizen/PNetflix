import '../../models/movie/movie_detail.dart';
import '../../models/movie/video.dart';

/// A film's page on Letterboxd, where people rate what they watch.
///
/// The site is only ever opened, never read: it turns programs away, and its
/// addresses take the ids the addons already give.
abstract final class Letterboxd {
  static final _imdbId = RegExp(r'^(?:imdb:)?(tt\d+)');
  static final _tmdbId = RegExp(r'^(?:tmdb:)?(?:movie:)?(\d+)$');

  /// Where to rate what is playing: [detail], or the [part] of a collection
  /// that was chosen. Null for anything that is not a film.
  static Uri? pageFor(MovieDetail? detail, {Video? part}) {
    if (detail == null) return null;
    if (detail.isCollection) {
      return part == null ? null : _page(part.id, null, part.title);
    }
    // Some addons list the film itself as its only video.
    if (detail.type != 'movie' || detail.videos.length > 1) return null;
    if (part != null && part.id != detail.id) return null;
    return _page(detail.id, detail.tmdbId, detail.name);
  }

  static Uri? _page(String id, String? tmdbId, String title) {
    final imdb = _imdbId.firstMatch(id)?.group(1);
    if (imdb != null) return _uri(['imdb', imdb]);
    final tmdb = _tmdbId.firstMatch(tmdbId ?? '')?.group(1) ??
        (id.startsWith('tmdb:') ? _tmdbId.firstMatch(id)?.group(1) : null);
    if (tmdb != null) return _uri(['search', 'tmdb:$tmdb']);
    if (title.trim().isEmpty) return null;
    return _uri(['search', 'films', title.trim()]);
  }

  static Uri _uri(List<String> path) => Uri(
        scheme: 'https',
        host: 'letterboxd.com',
        pathSegments: [...path, ''],
      );
}

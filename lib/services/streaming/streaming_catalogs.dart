import '../../models/movie/movie.dart';
import '../metadata/metadata_service.dart';

/// A subscription service whose titles can be browsed on their own.
enum StreamingService {
  netflix('nfx', 'Netflix'),
  prime('amp', 'Prime Video'),
  disney('dnp', 'Disney+'),
  hboMax('hbm', 'HBO Max'),
  appleTv('atp', 'Apple TV+'),
  paramount('pmp', 'Paramount+');

  /// The catalog id the addon files the service under.
  final String catalogId;

  /// A brand name, so never translated.
  final String label;

  const StreamingService(this.catalogId, this.label);
}

/// What each service carries, from the public "Streaming Catalogs" Stremio
/// addon. It lists titles only: playing one still takes the user's addons.
abstract final class StreamingCatalogs {
  static const _addonUrl =
      'https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club';

  /// The addon has no title pages of its own. Its ids are IMDb's, so the
  /// default catalog answers for them.
  static const _metadataUrl = 'https://v3-cinemeta.strem.io';

  static Future<({List<Movie> movies, List<Movie> series})> load(
    StreamingService service,
  ) async {
    final [movies, series] = await Future.wait([
      _fetch(service, 'movie'),
      _fetch(service, 'series'),
    ]);
    return (movies: movies, series: series);
  }

  static Future<List<Movie>> _fetch(
    StreamingService service,
    String type,
  ) async {
    Future<List<Movie>> ask() => MetadataService.fetchCatalog(
          baseUrl: _addonUrl,
          type: type,
          catalogId: service.catalogId,
        );
    // One retry: the first request after a quiet spell is the likeliest to fail.
    final found = await ask().catchError((Object _) => ask());
    return [
      for (final m in found)
        Movie(
          id: m.id,
          name: m.name,
          poster: m.poster,
          background: m.background,
          year: m.year,
          type: type,
          addonBaseUrl: _metadataUrl,
          imdbRating: m.imdbRating,
          genres: m.genres,
        ),
    ];
  }
}

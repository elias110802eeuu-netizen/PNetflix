import '../../models/movie/movie.dart';
import '../../utils/search/relevance_scorer.dart';
import '../../utils/search/smart_search.dart';
import '../metadata/metadata_service.dart';
import '../titles/title_translations.dart';

/// A subscription service whose titles can be browsed on their own.
enum StreamingService {
  netflix('nfx', 'Netflix'),
  prime('amp', 'Prime Video'),
  disney('dnp', 'Disney+'),
  hboMax('hbm', 'HBO Max'),
  appleTv('atp', 'Apple TV+'),
  hulu('hlu', 'Hulu'),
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

  /// Those of [titles] that [query] means. By their names, in English and in
  /// the viewer's language where it is known; and by asking the general
  /// catalog, that understands other languages and misspellings, which titles
  /// it means and keeping the ones the service has.
  static Future<List<Movie>> search(
    List<Movie> titles,
    String query, {
    Future<List<Movie>> Function(String type, String query)? ask,
  }) async {
    final wanted = RelevanceScorer.normalize(query);
    if (wanted.isEmpty) return const [];
    final source = ask ??
        (type, query) => MetadataService.search(
              baseUrl: _metadataUrl,
              type: type,
              catalogId: 'top',
              query: query,
            );
    final answers = await Future.wait([
      for (final type in const ['movie', 'series'])
        // The one behind the main search, that brings whole sagas.
        SmartSearch.run(query, (q) => source(type, q))
            .catchError((Object _) => const <Movie>[]),
    ]);
    // By name as well: the service's list has the odd wrong id.
    final meant = {
      for (final m in answers.expand((a) => a)) ...[
        m.id,
        RelevanceScorer.normalize(m.name),
      ],
    };
    bool isMeant(Movie m) =>
        meant.contains(m.id) ||
        meant.contains(RelevanceScorer.normalize(m.name));
    bool isNamed(Movie m) => [m.name, TitleTranslations.known(m.id)?.name ?? '']
        .any((name) => RelevanceScorer.normalize(name).contains(wanted));
    final named = titles.where(isNamed).toList();
    return [
      ...named,
      ...titles.where((m) => isMeant(m) && !named.contains(m)),
    ];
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

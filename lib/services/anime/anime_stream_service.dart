import '../../models/anime/anime_media.dart';
import '../../models/movie/movie_detail.dart';
import '../../models/movie/video.dart';
import '../../models/stream/stream_model.dart';
import '../stream/stream_service.dart';
import '../titles/title_display.dart';
import 'kitsu_service.dart';

/// Finds anime streams through the installed Stremio addons.
///
/// The catalog is keyed by AniList id and addons are keyed by Kitsu id, so
/// every request goes through Kitsu's own mapping between the two.
class AnimeStreamService {
  AnimeStreamService._();
  static final AnimeStreamService instance = AnimeStreamService._();

  static const _types = ['series', 'anime', 'movie'];

  Stream<StreamSource> streamsFor({
    required AnimeMedia anime,
    required int episodeNumber,
  }) =>
      _streams(
        anime.id,
        episodeNumber,
        isMovie: anime.format.toUpperCase() == 'MOVIE',
      );

  /// The same search from a stored `anilist:<id>[:<episode>]` id, which is all
  /// the player and Continue Watching keep.
  Stream<StreamSource> streamsForId({
    required String id,
    required int episodeNumber,
  }) {
    final animeId = parseAnimeId(id);
    if (animeId == null) return const Stream.empty();
    return _streams(animeId, episodeNumber);
  }

  /// The numeric id inside `anilist:<id>[:<episode>]`; negative for a title
  /// that came from Kitsu. Null for any other scheme.
  static int? parseAnimeId(String id) {
    final parts = id.split(':');
    if (parts.length < 2 || parts.first != 'anilist') return null;
    return int.tryParse(parts[1]);
  }

  /// The id addons expect: a film has no episode part.
  static String addonId(int kitsuId, int episode, {bool isMovie = false}) =>
      isMovie ? 'kitsu:$kitsuId' : 'kitsu:$kitsuId:$episode';

  Stream<StreamSource> _streams(
    int animeId,
    int episode, {
    bool isMovie = false,
  }) async* {
    // Nothing to ask: skip the mapping request too.
    if (!StreamService.hasStreamAddons) return;
    final kitsuId = KitsuService.isKitsuId(animeId)
        ? KitsuService.kitsuIdOf(animeId)
        : await KitsuService.instance.kitsuIdForAnilist(animeId);
    if (kitsuId == null) return;
    yield* StreamService.fetchStreamsForTypes(
      types: isMovie ? _types.reversed.toList() : _types,
      id: addonId(kitsuId, episode, isMovie: isMovie),
    );
  }

  /// Converts AnimeMedia and Episode to MovieDetail and Video for the PlayerScreen
  static MovieDetail toMovieDetail(
    AnimeMedia anime, {
    int? customEpisodeCount,
  }) {
    final totalCount = (customEpisodeCount != null && customEpisodeCount > 0)
            ? customEpisodeCount
            : (anime.totalEpisodes > 0)
                ? anime.totalEpisodes
                : (anime.nextAiring != null && anime.nextAiring!.episode > 1)
                    ? anime.nextAiring!.episode - 1
                    : (anime.format.toUpperCase() == 'MOVIE'
                        ? 1
                        : (anime.status.toUpperCase() == 'RELEASING' ? 1200 : 24));

    final videos = List.generate(
      totalCount,
      (i) => Video(
        id: 'anilist:${anime.id}:${i + 1}',
        season: 1,
        episode: i + 1,
        title: 'Episode ${i + 1}',
        thumbnail: anime.backdropUrl,
      ),
    );

    return MovieDetail(
      id: 'anilist:${anime.id}',
      type: 'anime',
      name: animeDisplayTitle(anime),
      poster: anime.coverUrl,
      background: anime.backdropUrl,
      description: anime.description,
      year: anime.seasonYear > 0 ? '${anime.seasonYear}' : null,
      imdbRating: anime.averageScore > 0 ? anime.formattedScore : null,
      genres: anime.genres,
      videos: videos,
    );
  }

  static Video toVideo(AnimeMedia anime, int episodeNumber, {String? title, String? thumbnail}) {
    return Video(
      id: 'anilist:${anime.id}:$episodeNumber',
      season: 1,
      episode: episodeNumber,
      title: (title != null && title.isNotEmpty) ? title : 'Episode $episodeNumber',
      thumbnail: (thumbnail != null && thumbnail.isNotEmpty) ? thumbnail : anime.backdropUrl,
    );
  }
}

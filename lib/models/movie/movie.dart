class Movie {
  final String id;
  final String name;
  final String? poster;
  final String? background;
  final String? year;
  final String type;
  final String addonBaseUrl;
  final String? imdbRating;

  /// Genres, where the catalog sends them. Empty means unknown, not none.
  final List<String> genres;

  /// The day it came out in the real world, where the catalog knows it.
  final DateTime? released;

  /// The catalog's own measure of interest. Zero when it sends none.
  final double popularity;

  /// Where it was made, as the catalog writes it: one country or several with
  /// commas between. Null when it does not say.
  final String? country;

  Movie({
    required this.id,
    required this.name,
    this.poster,
    this.background,
    this.year,
    required this.type,
    required this.addonBaseUrl,
    this.imdbRating,
    this.genres = const [],
    this.released,
    this.popularity = 0,
    this.country,
  });

  /// Whether this movie represents a collection or franchise item.
  bool get isCollection =>
      type == 'collections' ||
      type == 'collection' ||
      id.startsWith('ctmdb.');

  factory Movie.fromJson(
    Map<String, dynamic> json,
    String addonBaseUrl, {
    String? fallbackType,
  }) {
    // Prefer the addon-provided type; fall back to the catalog type when the
    // addon omits it (many Stremio addons don't set per-item type).
    final type = json['type']?.toString() ?? fallbackType ?? 'movie';

    String? ratingStr;
    if (json['imdbRating'] != null) {
      ratingStr = json['imdbRating'].toString();
    } else if (json['rating'] != null) {
      ratingStr = json['rating'].toString();
    } else if (json['imdb_rating'] != null) {
      ratingStr = json['imdb_rating'].toString();
    } else if (json['vote_average'] != null) {
      ratingStr = json['vote_average'].toString();
    }

    return Movie(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unknown',
      poster: json['poster']?.toString(),
      background: json['background']?.toString(),
      year: json['releaseInfo']?.toString() ?? json['year']?.toString(),
      type: type,
      addonBaseUrl: addonBaseUrl,
      imdbRating: ratingStr,
      genres: switch (json['genres'] ?? json['genre']) {
        final List<dynamic> list => [for (final g in list) g.toString()],
        final String single when single.isNotEmpty => [single],
        _ => const [],
      },
      released: DateTime.tryParse(json['released']?.toString() ?? ''),
      popularity: (json['popularity'] as num?)?.toDouble() ?? 0,
      country: countryIn(json),
    );
  }

  /// The country of a title's [json], which may be a text or a list.
  static String? countryIn(Map<String, dynamic> json) {
    final text = switch (json['country']) {
      final String one => one.trim(),
      final List<dynamic> list => list.join(', '),
      _ => '',
    };
    return text.isEmpty ? null : text;
  }
}

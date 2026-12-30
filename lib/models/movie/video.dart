import '../stream/stream_model.dart';

class Video {
  final String id;
  final String title;
  final int? season;
  final int? episode;
  final String? released;
  final String? thumbnail;
  final String? overview;
  final List<StreamSource> streams;

  Video({
    required this.id,
    required this.title,
    this.season,
    this.episode,
    this.released,
    this.thumbnail,
    this.overview,
    this.streams = const [],
  });

  /// The same episode with other words for its name and description, where
  /// there are any.
  Video withTexts({String? title, String? overview}) => Video(
        id: id,
        title: (title ?? '').isEmpty ? this.title : title!,
        season: season,
        episode: episode,
        released: released,
        thumbnail: thumbnail,
        overview: (overview ?? '').isEmpty ? this.overview : overview,
        streams: streams,
      );

  factory Video.fromJson(Map<String, dynamic> json) {
    int? parseNum(dynamic val) {
      if (val == null) return null;
      if (val is int) return val;
      return int.tryParse(val.toString());
    }

    final rawStreams = json['streams'] as List<dynamic>?;
    final parsedStreams = rawStreams != null
        ? rawStreams
            .whereType<Map>()
            .map((s) => StreamSource.fromJson(Map<String, dynamic>.from(s), 'TorBox'))
            .toList()
        : const <StreamSource>[];

    return Video(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? json['name']?.toString() ?? 'Episode',
      season: parseNum(json['season']),
      episode: parseNum(json['episode'] ?? json['number']),
      released: json['released']?.toString(),
      thumbnail: json['thumbnail']?.toString(),
      overview: json['overview']?.toString() ?? json['description']?.toString(),
      streams: parsedStreams,
    );
  }
}

import 'dart:math';

import '../subtitles/subtitle_parser.dart';

/// Subtitles given to a screen beside the film.
class CastSubtitles {
  final List<SubCue> cues;

  /// At the top of the picture and not at the bottom.
  final bool isOnTop;

  const CastSubtitles(this.cues, {this.isOnTop = false});

  CastSubtitles onTop(bool value) => CastSubtitles(cues, isOnTop: value);

  static const _seconds = 60;

  /// The pieces a film of [duration] seconds has, in an HLS playlist.
  String playlist(double duration) {
    final count = max(1, (duration / _seconds).ceil());
    return [
      '#EXTM3U',
      '#EXT-X-VERSION:7',
      '#EXT-X-TARGETDURATION:$_seconds',
      '#EXT-X-PLAYLIST-TYPE:VOD',
      for (var i = 0; i < count; i++) ...[
        '#EXTINF:${max(0.1, min(_seconds, duration - i * _seconds)).toStringAsFixed(3)},',
        'subs$i.vtt',
      ],
      '#EXT-X-ENDLIST',
      '',
    ].join('\n');
  }

  /// Piece [index]. A line that goes on into the next one is in both.
  String piece(int index) {
    final from = index * _seconds;
    final text = StringBuffer(
      'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:00:00:00.000,MPEGTS:0\n\n',
    );
    for (final cue in cues) {
      if (cue.end <= from || cue.start >= from + _seconds) continue;
      // An empty line would end it.
      final lines = cue.text
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;')
          .split('\n')
          .where((line) => line.trim().isNotEmpty);
      if (lines.isEmpty || cue.end <= cue.start) continue;
      text
        ..write('${_clock(cue.start)} --> ${_clock(cue.end)}')
        ..writeln(isOnTop ? ' line:8%' : '')
        ..writeAll(lines, '\n')
        ..write('\n\n');
    }
    return '$text';
  }

  static String _clock(double seconds) {
    final ms = (max(0.0, seconds) * 1000).round();
    String pad(int n, [int width = 2]) => n.toString().padLeft(width, '0');
    return '${pad(ms ~/ 3600000)}:${pad(ms ~/ 60000 % 60)}:'
        '${pad(ms ~/ 1000 % 60)}.${pad(ms % 1000, 3)}';
  }

  /// A playlist that puts these beside the film at [film].
  ///
  /// Apple's players only turn on by themselves the subtitles called forced,
  /// and only when they are in the language of the sound: so both are said to
  /// be in the same one, whatever they are in.
  static String master(String film, String subtitles) => [
        '#EXTM3U',
        '#EXT-X-VERSION:7',
        '#EXT-X-INDEPENDENT-SEGMENTS',
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Audio",LANGUAGE="es",'
            'DEFAULT=YES,AUTOSELECT=YES',
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="PNetflix",'
            'LANGUAGE="es",DEFAULT=YES,AUTOSELECT=YES,FORCED=YES,'
            'URI="$subtitles"',
        '#EXT-X-STREAM-INF:BANDWIDTH=20000000,AUDIO="a",SUBTITLES="s"',
        film,
        '',
      ].join('\n');
}

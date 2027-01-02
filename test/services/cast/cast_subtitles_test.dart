import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/cast_subtitles.dart';
import 'package:playtorriomov/services/subtitles/subtitle_parser.dart';

void main() {
  const subtitles = CastSubtitles([
    SubCue(start: 1, end: 2.5, text: 'Hola <tú> & yo\n\nadiós'),
    SubCue(start: 58, end: 63, text: 'entre dos'),
    SubCue(start: 3700.25, end: 3701, text: 'tarde'),
  ]);

  test('each piece has its lines, and what goes on is in both', () {
    final first = subtitles.piece(0);
    expect(first, startsWith('WEBVTT\n'));
    expect(
        first,
        contains('00:00:01.000 --> 00:00:02.500\n'
            'Hola &lt;tú&gt; &amp; yo\nadiós\n\n'));
    expect(first, contains('entre dos'));
    expect(subtitles.piece(1), contains('00:00:58.000 --> 00:01:03.000'));
    expect(subtitles.piece(1), isNot(contains('Hola')));
    expect(subtitles.piece(61), contains('01:01:40.250 --> 01:01:41.000'));
  });

  test('they go to the top when asked', () {
    expect(subtitles.piece(0), isNot(contains('line:')));
    expect(subtitles.onTop(true).piece(0), contains('00:00:02.500 line:8%\n'));
  });

  test('the playlist is as long as the film', () {
    final list = subtitles.playlist(150);
    expect(RegExp('EXTINF').allMatches(list).length, 3);
    expect(list, contains('#EXTINF:30.000,\nsubs2.vtt\n#EXT-X-ENDLIST'));
    expect(subtitles.playlist(0), contains('subs0.vtt'));
  });
}

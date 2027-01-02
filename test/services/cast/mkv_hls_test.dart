import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/mkv_hls.dart';

/// `two_dubs.mkv`: 20 seconds at 12 pictures each, English in Opus, which
/// Apple does not take from here, and Spanish in AAC.
void main() {
  final bytes = File('test/fixtures/two_dubs.mkv').readAsBytesSync();
  Future<Uint8List> read(int start, int end) async => bytes.sublist(
      start.clamp(0, bytes.length), end.clamp(0, bytes.length));

  /// The boxes called [name] anywhere under [data].
  List<ByteData> boxes(Uint8List data, String name) {
    const holders = {'moof', 'traf', 'moov', 'trak', 'mdia', 'minf', 'stbl'};
    final found = <ByteData>[];
    var at = 0;
    while (at + 8 <= data.length) {
      final size = ByteData.sublistView(data).getUint32(at);
      final type = String.fromCharCodes(data, at + 4, at + 8);
      final body = Uint8List.sublistView(data, at + 8, at + size);
      if (type == name) found.add(ByteData.sublistView(body));
      if (holders.contains(type)) found.addAll(boxes(body, name));
      at += size;
    }
    expect(at, data.length, reason: 'sizes add up');
    return found;
  }

  test('no picture is lost or repeated between segments', () async {
    final film = await MkvHls.open(read, audioTrack: 1);
    final count = RegExp('EXTINF').allMatches(film.playlist).length;
    expect(count, greaterThan(1));
    var pictures = 0;
    var clock = 0;
    for (var i = 0; i < count; i++) {
      final segment = await film.segment(i);
      final times = boxes(segment, 'tfdt');
      final runs = boxes(segment, 'trun');
      expect(runs, hasLength(2), reason: 'the picture and the Spanish dub');
      final starts = times.first.getUint64(4);
      if (i > 0) expect(starts, closeTo(clock, 2));
      final n = runs.first.getUint32(4);
      pictures += n;
      clock = starts;
      for (var p = 0; p < n; p++) {
        clock += runs.first.getUint32(12 + p * 16);
      }
    }
    expect(pictures, 240);
    expect(clock, closeTo(20000, 200));
    expect(boxes(film.initSegment, 'hdlr'), hasLength(2));
  });

  test('segments can be asked for in any order', () async {
    final film = await MkvHls.open(read);
    final last = await film.segment(1);
    await film.segment(0);
    expect(await film.segment(1), last);
  });

  test('a segment far away is a few requests, not one for every block',
      () async {
    final asked = <(int, int)>[];
    final film = await MkvHls.open((start, end) {
      asked.add((start, end));
      return read(start, end);
    });
    asked.clear();
    // Both at once: neither takes the other's bytes away.
    final both = await Future.wait([film.segment(0), film.segment(1)]);
    expect(asked.length, lessThanOrEqualTo(4));
    asked.clear();
    // Asked for again after giving up on it, it is still there.
    expect(await film.segment(0), same(both.first));
    expect(asked, isEmpty);
  });

  test('the next segment waits to be asked for when there is no room', () async {
    Future<int> requests(int keptBytes) async {
      var count = 0;
      final film = await MkvHls.open((start, end) {
        count++;
        return read(start, end);
      }, keptBytes: keptBytes);
      count = 0;
      await film.segment(0);
      await pumpEventQueue();
      final ahead = count;
      // Whatever is kept, what is given is the same.
      expect(await film.segment(1), isNotEmpty);
      return ahead;
    }

    expect(await requests(1), lessThan(await requests(96 << 20)));
  });

  test('the sound is moved, and the picture is not', () async {
    Future<(List<int>, int)> starts(Duration delay) async {
      final film = await MkvHls.open(read, audioTrack: 2, audioDelay: delay);
      final first = await film.segment(0);
      final second = await film.segment(1);
      return (
        [
          for (final segment in [first, second])
            for (final time in boxes(segment, 'tfdt')) time.getUint64(4),
        ],
        boxes(first, 'trun').last.getUint32(4),
      );
    }

    final (still, count) = await starts(Duration.zero);
    final (later, sameCount) = await starts(const Duration(milliseconds: 960));
    // At 22,050 samples a second.
    expect([later[0], later[2]], [still[0], still[2]]);
    expect(later[1] - still[1], 21168);
    expect(later[3] - still[3], 21168);
    expect(sameCount, count);

    // What would be heard before the film starts is left out.
    final (sooner, fewer) = await starts(const Duration(milliseconds: -960));
    expect(sooner[1], inInclusiveRange(0, 1024));
    expect(sooner[3] - still[3], -21168);
    expect(count - fewer, closeTo(21, 3));
  });

  test('it says which sound can be given and which is', () async {
    final film = await MkvHls.open(read, audioTrack: 1);
    expect(film.playableAudio, [2]);
    expect(film.chosenAudio, 2);
  });

  test('a segment that failed is read again', () async {
    var isBroken = false;
    final film = await MkvHls.open((start, end) {
      if (isBroken) throw const HttpException('busy');
      return read(start, end);
    });
    isBroken = true;
    await expectLater(film.segment(0), throwsA(isA<HttpException>()));
    isBroken = false;
    expect(await film.segment(0), isNotEmpty);
  });

  test('something else is refused, not mangled', () async {
    await expectLater(
      MkvHls.open((start, end) async =>
          Uint8List.fromList(List.filled(end - start, 0x81))),
      throwsA(isA<CastUnsupported>()),
    );
  });
}

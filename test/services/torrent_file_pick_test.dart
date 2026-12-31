import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/stream/torrent_stream_service.dart';
import 'package:torrserver_flutter/torrserver_flutter.dart';

/// A torrent's files as the engine lists them: by path, numbered from 1.
List<TorrentFileStat> _files(Map<String, int> sizes) => [
  for (final (i, MapEntry(key: path, value: length)) in sizes.entries.indexed)
    TorrentFileStat(id: i + 1, path: path, length: length),
];

void main() {
  final pack = _files({
    'Show/Show.S01E01.mkv': 900,
    'Show/Show.S01E02.mkv': 700,
    'Show/Show.S01E03.mkv': 800,
    'Show/readme.txt': 1,
  });

  test('an addon counts from 0 and the engine from 1', () {
    expect(TorrentStreamService.pickFile(pack, fileIdx: 0), 1);
    expect(TorrentStreamService.pickFile(pack, fileIdx: 2), 3);
  });

  test('without a number, the episode is found by its name', () {
    expect(TorrentStreamService.pickFile(pack, season: 1, episode: 2), 2);
  });

  test('the episode wins over a number that points at another one', () {
    // The torrent lists them in another order than the engine does.
    expect(
      TorrentStreamService.pickFile(pack, season: 1, episode: 3, fileIdx: 0),
      3,
    );
  });

  test('the name the addon gives wins over everything', () {
    expect(
      TorrentStreamService.pickFile(
        pack,
        season: 1,
        episode: 1,
        fileIdx: 0,
        filename: 'Show.S01E02.mkv',
      ),
      2,
    );
  });

  test('two files of the same name are told apart by the number', () {
    final twins = _files({'A/01.mkv': 500, 'B/01.mkv': 400});
    expect(
      TorrentStreamService.pickFile(twins, fileIdx: 1, filename: '01.mkv'),
      2,
    );
    expect(TorrentStreamService.pickFile(twins, filename: 'B/01.mkv'), 2);
  });

  test('a number that points at a text file gives way to the film', () {
    expect(TorrentStreamService.pickFile(pack, fileIdx: 3), 1);
    expect(TorrentStreamService.pickFile(pack, fileIdx: 40), 1);
  });

  test('an empty torrent has nothing to pick', () {
    expect(TorrentStreamService.pickFile(const [], fileIdx: 0), isNull);
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/cast_relay.dart';
import 'package:playtorriomov/services/cast/mp4_names.dart';

Uint8List _box(String name, List<List<int>> inside) {
  final body = [for (final part in inside) ...part];
  final size = ByteData(4)..setUint32(0, body.length + 8);
  return Uint8List.fromList(
      [...size.buffer.asUint8List(), ...ascii.encode(name), ...body]);
}

/// A film with its index after the pictures, which say "hev1" themselves.
Uint8List _film(String codec) {
  List<int> track(String codec) => _box('trak', [
        _box('tkhd', [List.filled(84, 0)]),
        _box('mdia', [
          _box('minf', [
            _box('stbl', [
              _box('stsd', [
                [0, 0, 0, 0, 0, 0, 0, 1],
                _box(codec, [List.filled(70, 7)]),
              ]),
              _box('stsz', [List.filled(400, 1)]),
            ]),
          ]),
        ]),
      ]);
  return Uint8List.fromList([
    ..._box('ftyp', [ascii.encode('isom0000')]),
    ..._box('mdat', [
      ascii.encode('hev1'),
      List.filled(300000, 5),
    ]),
    ..._box('moov', [track('mp4a'), track(codec)]),
  ]);
}

void main() {
  Future<Map<int, int>> changes(Uint8List film, [List<int>? asked]) =>
      Mp4Names.changes((start, end) async {
        asked?.add(start);
        return film.sublist(
            start.clamp(0, film.length), end.clamp(0, film.length));
      });

  test('the name Apple refuses is changed in the index and nowhere else',
      () async {
    final film = _film('hev1');
    final asked = <int>[];
    final found = await changes(film, asked);
    final changed = Mp4Names.apply(film, 0, found);
    expect(changed, _film('hvc1'));
    expect(asked.length, lessThanOrEqualTo(3));

    final dolby = await changes(_film('dvhe'));
    expect(Mp4Names.apply(_film('dvhe'), 0, dolby), _film('dvh1'));
  });

  test('what Apple takes, or is damaged, is left alone', () async {
    expect(await changes(_film('hvc1')), isEmpty);
    expect(await changes(_film('avc1')), isEmpty);
    expect(await changes(Uint8List.fromList(List.filled(64, 0))), isEmpty);
    expect(await changes(Uint8List(0)), isEmpty);
    expect(await changes(Uint8List.sublistView(_film('hev1'), 0, 300100)),
        isEmpty);
  });

  test('an address is given as it is only when it says what it leads to', () {
    bool says(String url, String type) =>
        CastRelay.saysItsType(Uri.parse(url), type);
    expect(says('https://a.test/film.MP4?k=1', 'video/mp4'), isTrue);
    expect(says('https://a.test/play/123', 'video/mp4'), isFalse);
    expect(says('https://a.test/play?f=film.mp4', 'video/mp4'), isFalse);
    expect(says('https://a.test/live.m3u8', 'application/x-mpegurl'), isTrue);
  });

  test('the receiver gets the film changed, whatever part it asks for',
      () async {
    HttpOverrides.global = null;
    final film = _film('hev1');
    final wanted = _film('hvc1');
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((r) async {
      final range = CastRelay.parseRange(r.headers.value('range'), film.length);
      final part = film.sublist(range?.start ?? 0, range?.end);
      if (range != null) {
        r.response
          ..statusCode = 206
          ..headers.set('content-range',
              'bytes ${range.start}-${range.end - 1}/${film.length}');
      }
      r.response
        ..headers.set('content-type', 'application/octet-stream')
        ..contentLength = part.length
        ..add(part);
      await r.response.close();
    });
    final relay = CastRelay.instance;
    final url = await relay.shareForApple(
      CastMedia(url: 'http://127.0.0.1:${origin.port}/play/1', title: 't'),
      'video/mp4',
      localAddress: InternetAddress.loopbackIPv4,
    );
    expect(url, endsWith('.mp4'));
    final client = HttpClient();
    Future<List<int>> get([String? range]) async {
      final request = await client.getUrl(Uri.parse(url));
      if (range != null) request.headers.set('range', range);
      final response = await request.close();
      expect(response.headers.value('content-type'), 'video/mp4');
      return [await for (final chunk in response) ...chunk];
    }

    expect(await get(), wanted);
    final at = (await changes(film)).keys.first;
    expect(await get('bytes=$at-${at + 9}'), wanted.sublist(at, at + 10));
    expect(await get('bytes=${at + 1}-'), wanted.sublist(at + 1));
    client.close();
    await relay.close();
    await origin.close(force: true);
  });
}

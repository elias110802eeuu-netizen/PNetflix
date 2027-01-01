import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/cast_relay.dart';
import 'package:playtorriomov/services/cast/media_type.dart';

void main() {
  final relay = CastRelay.instance;
  final here = InternetAddress.loopbackIPv4;
  late HttpServer origin;
  late List<HttpHeaders> asked;

  setUp(() async {
    HttpOverrides.global = null;
    asked = [];
    origin = await HttpServer.bind(here, 0);
    origin.listen((r) async {
      asked.add(r.headers);
      if (r.headers.value('referer') != 'https://site.test/') {
        r.response.statusCode = 403;
      } else if (r.uri.path.endsWith('.m3u8')) {
        r.response.write('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.bin"\n'
            '#EXTINF:4,\nseg1.ts\n');
      } else if (r.headers.value('range') == 'bytes=2-4') {
        r.response
          ..statusCode = 206
          ..headers.set('content-range', 'bytes 2-4/10')
          ..write('234');
      } else {
        r.response
          ..contentLength = 10
          ..write('0123456789');
      }
      await r.response.close();
    });
  });
  tearDown(() async {
    await relay.close();
    await origin.close(force: true);
  });

  Future<(int, String, HttpHeaders)> get(Uri uri,
      {String? range, String method = 'GET'}) async {
    final client = HttpClient();
    final request = await client.openUrl(method, uri);
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    client.close();
    return (response.statusCode, body, response.headers);
  }

  CastMedia media(String path) => CastMedia(
        url: 'http://127.0.0.1:${origin.port}/$path',
        headers: const {'Referer': 'https://site.test/', 'Host': 'no'},
        title: 't',
      );

  test('a source gets its headers, and the receiver the part it asked for',
      () async {
    final uri = await relay.share(media('a.mp4'), 'video/mp4', localAddress: here);
    final (status, body, headers) = await get(uri, range: 'bytes=2-4');
    expect((status, body), (206, '234'));
    expect(headers.value('content-range'), 'bytes 2-4/10');
    expect(headers.contentType!.mimeType, 'video/mp4');
    final (_, empty, sizes) = await get(uri, method: 'HEAD');
    expect((empty, sizes.contentLength), ('', 10));
  });

  test('a converted film is given in parts too, and what was given is known',
      () async {
    final uri = await relay.shareAsHls(
      const CastMedia(url: 'test/fixtures/two_dubs.mkv', title: 't'),
      localAddress: here,
    );
    expect(relay.wasAskedWithin(const Duration(seconds: 5)), isFalse);
    final (_, whole, _) = await get(uri);
    final (status, body, headers) = await get(uri, range: 'bytes=0-1');
    expect((status, body), (206, whole.substring(0, 2)));
    expect(headers.value('content-range'), 'bytes 0-1/${whole.length}');
    expect(relay.wasAskedWithin(const Duration(seconds: 5)), isTrue);
    expect(relay.report, contains('index.m3u8 206'));
    expect(relay.report, isNot(contains('http')));
  });

  test('every address inside a playlist comes back through here', () async {
    final uri = await relay.share(media('live/a.m3u8'),
        'application/x-mpegurl', localAddress: here);
    final (_, playlist, _) = await get(uri);
    expect(playlist, isNot(contains('seg1.ts')));
    final segment = playlist.trim().split('\n').last;
    expect((await get(uri.resolve(segment))).$2, '0123456789');
    final key = RegExp('URI="(.*?)"').firstMatch(playlist)![1]!;
    expect((await get(uri.resolve(key))).$2, '0123456789');
  });

  test('a part of a playlist is a part of the one given, not of the original',
      () async {
    final uri = await relay.share(media('live/a.m3u8'),
        'application/x-mpegurl', localAddress: here);
    final (_, whole, _) = await get(uri);
    asked.clear();
    final (status, body, headers) = await get(uri, range: 'bytes=0-1');
    expect((status, body), (206, '#E'));
    expect(headers.value('content-range'), 'bytes 0-1/${whole.length}');
    expect(asked.single.value('range'), isNull);
  });

  test('nothing is served without the key, nor once it is over', () async {
    final uri = await relay.share(media('a.mp4'), 'video/mp4', localAddress: here);
    final wrong = uri.replace(pathSegments: ['x', uri.pathSegments.last]);
    expect((await get(wrong)).$1, 404);
    expect((await get(uri, method: 'POST')).$1, 405);
    await relay.close();
    await expectLater(get(uri), throwsA(isA<SocketException>()));
  });

  test('only what a receiver cannot open goes through here', () {
    CastMedia at(String url, [Map<String, String> headers = const {}]) =>
        CastMedia(url: url, headers: headers, title: 't');
    expect(CastRelay.isNeeded(at('https://x.test/a.mp4')), isFalse);
    expect(CastRelay.isNeeded(at('https://x.test/a.mp4'), allowHttps: false),
        isTrue);
    expect(CastRelay.isNeeded(at('https://x.test/a', {'User-Agent': 'a'})),
        isFalse);
    expect(CastRelay.isNeeded(at('https://x.test/a', {'Referer': 'a'})), isTrue);
    expect(CastRelay.isNeeded(at('http://127.0.0.1:1/a')), isTrue);
    expect(CastRelay.isNeeded(at('/downloads/a.mp4')), isTrue);
  });

  test('ranges as receivers write them', () {
    expect(CastRelay.parseRange('bytes=0-', 10), (start: 0, end: 10));
    expect(CastRelay.parseRange('bytes=2-4', 10), (start: 2, end: 5));
    expect(CastRelay.parseRange('bytes=-3', 10), (start: 7, end: 10));
    expect(CastRelay.parseRange('bytes=5-99', 10), (start: 5, end: 10));
    expect(CastRelay.parseRange('bytes=10-', 10), isNull);
    expect(CastRelay.parseRange(null, 10), isNull);
  });

  test('the address given is the home network one', () {
    expect(
      CastRelay.pickLan([
        (name: 'pdp_ip0', address: '10.20.1.4'),
        (name: 'utun3', address: '10.8.0.2'),
        (name: 'en0', address: '192.168.1.30'),
      ]),
      '192.168.1.30',
    );
    expect(CastRelay.pickLan([(name: 'pdp_ip0', address: '10.20.1.4')]), isNull);
  });

  test('a video is known by how it starts', () {
    expect(mediaTypeOf([0x1a, 0x45, 0xdf, 0xa3, 0x42]), 'video/x-matroska');
    expect(mediaTypeOf([0, 0, 0, 32, ...'ftypisom'.codeUnits]), 'video/mp4');
    expect(mediaTypeOf('#EXTM3U\n'.codeUnits), 'application/x-mpegurl');
    expect(mediaTypeOf('<html>'.codeUnits), isNull);
  });
}

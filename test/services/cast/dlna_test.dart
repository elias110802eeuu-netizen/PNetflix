import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/cast_discovery.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/cast_relay.dart';
import 'package:playtorriomov/services/cast/dlna.dart';

const _mp4 = [0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6f, 0x6d];

/// A television reduced to its network side. It fetches what it is given, as
/// a real one would, and says how it went.
class _Television {
  late final HttpServer server;
  final List<String> orders = [];
  String state = 'NO_MEDIA_PRESENT';
  int position = 0;
  int volume = 20;
  String? address;
  List<int> seen = const [];
  bool takesDescription = true;
  bool plays = true;

  Uri get location => Uri.parse('http://127.0.0.1:${server.port}/dev/d.xml');

  static const description = '''
<?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0"><device>
<deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
<friendlyName>Tele &amp; salón</friendlyName><UDN>uuid:tv</UDN><serviceList>
<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
<controlURL>/rc</controlURL></service>
<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
<controlURL>av</controlURL></service></serviceList></device></root>''';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      if (r.method == 'GET') {
        r.response.write('');
        return r.response.close();
      }
      final body = await utf8.decodeStream(r);
      final action =
          r.headers.value('soapaction')!.split('#').last.replaceAll('"', '');
      String arg(String name) =>
          RegExp('<$name>(.*?)</$name>', dotAll: true).firstMatch(body)![1]!;
      if (!action.startsWith('Get')) orders.add(action);
      var answer = '';
      switch (action) {
        case 'SetAVTransportURI':
          if (!takesDescription && arg('CurrentURIMetaData').isNotEmpty) {
            r.response.statusCode = 500;
          } else {
            address = arg('CurrentURI').replaceAll('&amp;', '&');
          }
        case 'Play':
          state = 'TRANSITIONING';
          unawaited(_load());
        case 'Pause':
          state = 'PAUSED_PLAYBACK';
        case 'Stop':
          state = 'STOPPED';
        case 'Seek':
          expect(arg('Unit'), 'REL_TIME');
          position = DlnaTime.seconds(arg('Target'));
        case 'SetVolume':
          volume = int.parse(arg('DesiredVolume'));
        case 'GetVolume':
          answer = '<CurrentVolume>$volume</CurrentVolume>';
        case 'GetTransportInfo':
          answer = '<CurrentTransportState>$state</CurrentTransportState>';
        case 'GetPositionInfo':
          answer = '<TrackDuration>1:30:00.000</TrackDuration>'
              '<RelTime>0:${(position ~/ 60).toString().padLeft(2, '0')}:'
              '${(position % 60).toString().padLeft(2, '0')}</RelTime>';
      }
      r.response.write('<s:Envelope><s:Body>$answer</s:Body></s:Envelope>');
      await r.response.close();
    });
  }

  Future<void> _load() async {
    final client = HttpClient();
    final request = await client.getUrl(Uri.parse(address!));
    request.headers.set('range', 'bytes=0-');
    seen = await (await request.close()).expand((b) => b).toList();
    client.close();
    state = plays && seen.isNotEmpty ? 'PLAYING' : 'STOPPED';
  }
}

abstract final class DlnaTime {
  static int seconds(String t) =>
      t.split(':').map(int.parse).reduce((a, b) => a * 60 + b);
}

class _Named implements CastReceiver {
  @override
  final String name;
  @override
  final CastKind kind;
  final bool works;
  int tries = 0;
  _Named(this.name, this.kind, {this.works = true});
  @override
  String get id => '${kind.name}-$name';
  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    tries++;
    if (!works) throw const CastUnsupported('x');
    return _Quiet(id);
  }
}

class _Quiet extends CastSession {
  @override
  final String receiverName;
  _Quiet(this.receiverName);
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late _Television tv;
  late File film;

  setUp(() async {
    HttpOverrides.global = null;
    tv = _Television();
    await tv.start();
    film = File('${(await Directory.systemTemp.createTemp()).path}/f')
      ..writeAsBytesSync([..._mp4, ...List.filled(500, 7)]);
  });
  tearDown(() async {
    await CastRelay.instance.close();
    await tv.server.close(force: true);
    await film.parent.delete(recursive: true);
  });

  DlnaReceiver find() =>
      DlnaReceiver.parse(_Television.description, tv.location)!;

  test('one row for each television, and rows stay where they are', () {
    final sala = _Named('Sala', CastKind.dlna);
    var shown = CastDiscovery.merge(const [], [
      [sala],
    ]);
    final salaGoogle = _Named('SALA', CastKind.googleCast);
    final cocina = _Named('Cocina', CastKind.googleCast);
    shown = CastDiscovery.merge(shown, [
      [cocina, salaGoogle],
      [sala],
    ]);
    expect(shown.map((r) => r.name), ['SALA', 'Cocina']);
    expect(shown.first, isA<CombinedReceiver>());
  });

  test('what one way does not manage, the other tries', () async {
    final google = _Named('tv', CastKind.googleCast, works: false);
    final dlna = _Named('tv', CastKind.dlna);
    final session = await CombinedReceiver([google, dlna])
        .play(CastMedia(url: film.path, title: 't'));
    expect((google.tries, session.receiverName), (1, 'dlna-tv'));
  });

  test('a television is read from its description', () {
    final found = find();
    expect(found.name, 'Tele & salón');
    expect(found.transport.path, '/dev/av');
    expect(found.volume!.path, '/rc');
  });

  test('what shows no video, or sends elsewhere, is not a television', () {
    expect(DlnaReceiver.parse('<root><device/></root>', tv.location), isNull);
    expect(
      DlnaReceiver.parse(
        _Television.description.replaceAll('>av<', '>http://192.0.2.9/x<'),
        tv.location,
      ),
      isNull,
    );
  });

  test('a file on this device plays there, from where it was', () async {
    final session = await find().play(CastMedia(
      url: film.path,
      title: 'Tom & Jerry <1>',
      start: const Duration(minutes: 12, seconds: 5),
    ));
    expect(tv.seen, film.readAsBytesSync());
    expect(tv.address, endsWith('.mp4'));
    expect(tv.orders, ['Stop', 'SetAVTransportURI', 'Play', 'Seek']);
    expect(session.progress.value.position,
        const Duration(minutes: 12, seconds: 5));
    expect(session.progress.value.duration, const Duration(minutes: 90));

    await session.changeVolume(0.05);
    expect(tv.volume, 25);
    await session.pause();
    expect(tv.state, 'PAUSED_PLAYBACK');
    await session.stop();
    expect(tv.state, 'STOPPED');
  });

  test('a television that chokes on the description still gets the film',
      () async {
    tv.takesDescription = false;
    final session = await find().play(CastMedia(url: film.path, title: 't'));
    expect(tv.state, 'PLAYING');
    await session.stop();
  });

  test('a format it cannot play is told apart from silence', () async {
    tv.plays = false;
    await expectLater(
      find().play(CastMedia(url: film.path, title: 't')),
      throwsA(isA<CastUnsupported>()),
    );
  });

  test('stopping it with its own remote is noticed', () async {
    final session = await find().play(CastMedia(url: film.path, title: 't'));
    tv.state = 'STOPPED';
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(session.isEnded.value, isTrue);
  });
}

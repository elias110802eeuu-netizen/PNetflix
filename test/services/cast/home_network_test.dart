import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/airplay/mdns.dart';
import 'package:playtorriomov/services/cast/airplay/network_air_play.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/cast_relay.dart';
import 'package:playtorriomov/services/cast/home_network.dart';

/// What an Apple TV answers to "who does AirPlay?", names shortened with
/// pointers as they do.
Uint8List _answer({String features = '0x4A7FDFD5,0x3C177FDE'}) {
  final out = BytesBuilder();
  void short(int v) => out.add([v >> 8 & 255, v & 255]);
  void label(String s) {
    final bytes = utf8.encode(s);
    out
      ..addByte(bytes.length)
      ..add(bytes);
  }

  for (final v in [0, 0x8400, 0, 1, 0, 2]) {
    short(v);
  }
  final service = out.length;
  label('_airplay');
  label('_tcp');
  label('local');
  out.addByte(0);
  void head(int type, int length) {
    short(type);
    short(0x8001);
    out.add([0, 0, 0, 120]);
    short(length);
  }

  const name = 'Salón';
  head(12, utf8.encode(name).length + 3);
  final instance = out.length;
  label(name);
  out.add([0xc0, service]);
  out.add([0xc0, instance]);
  head(33, 9);
  for (final v in [0, 0, 7001]) {
    short(v);
  }
  out.add([1, 0x61, 0]);
  final text = BytesBuilder();
  for (final entry in [
    'deviceid=AA:BB:CC:DD:EE:FF',
    'features=$features',
    'model=AppleTV14,1',
  ]) {
    text
      ..addByte(entry.length)
      ..add(ascii.encode(entry));
  }
  out.add([0xc0, instance]);
  head(16, text.length);
  out.add(text.toBytes());
  return out.toBytes();
}

void main() {
  test('the address given out is this side\'s, and not the television\'s', () {
    const vpn = '10.5.0.2', tail = '100.127.1.4', home = '192.168.4.22';
    expect(
      HomeNetwork.pickTowards('192.168.5.80', const [vpn, tail, home]),
      home,
    );
    expect(HomeNetwork.pickTowards('10.5.9.9', const [vpn, home]), vpn);
    expect(HomeNetwork.pickTowards('172.16.0.4', const [vpn, home]), isNull);
  });

  test('a mesh network is searched whole, the nearest first', () {
    final usual = HomeNetwork.around('192.168.1.20', 24);
    expect(usual, hasLength(253));
    expect(usual, isNot(contains('192.168.1.20')));

    final mesh = HomeNetwork.around('192.168.5.20', 22);
    expect(mesh.first, '192.168.5.1');
    expect(mesh, containsAll(['192.168.4.9', '192.168.6.9', '192.168.7.254']));
    expect(mesh.toSet(), hasLength(4 * 254 - 1));
    // More than that would never end.
    expect(HomeNetwork.around('10.0.0.2', 8), hasLength(4 * 254 - 1));
  });

  test('an Apple TV is known by what it announces', () {
    final service = Mdns.read(_answer(), '_airplay._tcp.local').single;
    expect((service.name, service.port), ('Salón', 7001));

    final search = NetworkAirPlayDiscovery();
    final from = InternetAddress('192.168.5.80');
    search
      ..heard(_answer(), from)
      ..heard(_answer(), from);
    final tv = search.found.value.single;
    expect((tv.name, tv.port, tv.isApple), ('Salón', 7001, true));
    expect((tv.id, tv.address.address), ('AA:BB:CC:DD:EE:FF', '192.168.5.80'));
  });

  test('loudspeakers and nonsense are not televisions', () {
    final search = NetworkAirPlayDiscovery();
    final from = InternetAddress('192.168.5.81');
    search
      ..heard(_answer(features: '0x4A7FCA00,0x3C156BDE'), from)
      ..heard(_answer().sublist(0, 60), from)
      ..heard(Uint8List.fromList(List.filled(40, 0xc0)), from);
    expect(search.found.value, isEmpty);
  });

  test('a long film keeps its first pieces, and its own list', () async {
    HttpOverrides.global = null;
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((r) async {
      r.response.write(r.uri.path.endsWith('.m3u8')
          ? [
              '#EXTM3U',
              for (var i = 0; i < 3000; i++) '#EXTINF:4,\n$i.ts',
            ].join('\n')
          : r.uri.path);
      await r.response.close();
    });
    final relay = CastRelay.instance;
    addTearDown(relay.close);
    addTearDown(() => origin.close(force: true));
    final uri = await relay.share(
      CastMedia(url: 'http://127.0.0.1:${origin.port}/a.m3u8', title: 'a'),
      'application/x-mpegurl',
      localAddress: InternetAddress.loopbackIPv4,
    );
    Future<String> get(Uri at) async {
      final client = HttpClient();
      final answer = await (await client.getUrl(at)).close();
      final text = await utf8.decodeStream(answer);
      client.close();
      return '${answer.statusCode} $text';
    }

    final list = await get(uri);
    final first = list.split('\n').firstWhere((l) => l.contains('.ts'));
    expect(await get(uri.resolve(first)), '200 /0.ts');
    expect(await get(uri), startsWith('200 '));
  });
}

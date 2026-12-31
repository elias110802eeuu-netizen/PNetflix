import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/airplay/bplist.dart';
import 'package:playtorriomov/services/cast/airplay/hap.dart';
import 'package:playtorriomov/services/cast/airplay/network_air_play.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/services/cast/cast_relay.dart';
import 'package:playtorriomov/services/storage/secure_value_store.dart';

final _aead = Chacha20.poly1305Aead();
List<int> _nonce(String s) => [0, 0, 0, 0, ...ascii.encode(s)];

Future<Uint8List> _seal(List<int> key, String nonce, List<int> data) async {
  final box = await _aead.encrypt(data,
      secretKey: SecretKey(key), nonce: _nonce(nonce));
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

/// An Apple TV already paired with, as tvOS 27 behaves: it says it plays only
/// when the film came, asked for in parts, from the address it was given.
class _AppleTv {
  final ServerSocket door, news;
  final SimpleKeyPair keys;
  final Uint8List id = Uint8List.fromList(ascii.encode('the-tv'));
  final List<Map<String, Object?>> orders = [];
  final List<String> asked = [];
  final List<int> firstBytes = [];
  Uint8List? _secret;
  Socket? _newsLine;
  HapCipher? _newsCipher;

  _AppleTv(this.door, this.news, this.keys) {
    door.listen(_serve);
    news.listen((s) async {
      s.listen((_) {}, onError: (Object _) {});
      _newsCipher = HapCipher(
        await hapKey(_secret!, 'Events-Salt', 'Events-Write-Encryption-Key'),
        await hapKey(_secret!, 'Events-Salt', 'Events-Read-Encryption-Key'),
      );
      _newsLine = s;
    });
  }

  static Future<_AppleTv> start() async => _AppleTv(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    await Ed25519().newKeyPairFromSeed(List.filled(32, 7)),
  );

  Future<void> close() async {
    _newsLine?.destroy();
    await door.close();
    await news.close();
  }

  Future<void> say(Map<String, Object> event) async {
    final body = encodeBplist({
      'params': {'data': encodeBplist(event)},
    });
    _newsLine!.add(await _newsCipher!.encrypt(Uint8List.fromList([
      ...ascii.encode('POST /command RTSP/1.0\r\nCSeq: 1\r\n'
          'Content-Length: ${body.length}\r\n\r\n'),
      ...body,
    ])));
  }

  void _serve(Socket socket) {
    HapCipher? cipher;
    var buffer = <int>[];
    late List<int> theirs, ours, key;
    var work = Future<void>.value();
    Future<void> read(Uint8List data) async {
      buffer.addAll(await cipher?.decrypt(data) ?? data);
      while (true) {
        final text = latin1.decode(buffer);
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        final length = int.parse(
          RegExp(r'content-length: (\d+)', caseSensitive: false)
                  .firstMatch(text.substring(0, end))?[1] ??
              '0',
        );
        if (buffer.length < end + 4 + length) return;
        final body = Uint8List.fromList(
          buffer.sublist(end + 4, end + 4 + length),
        );
        buffer = buffer.sublist(end + 4 + length);
        final [method, target, ...] = text.split('\r\n').first.split(' ');
        asked.add('$method $target');
        var answer = <int>[];
        HapCipher? next;
        if (target == '/pair-verify') {
          final said = Tlv.read(body);
          if (said[Tlv.step]!.single == 1) {
            theirs = said[Tlv.key]!;
            final pair = await X25519().newKeyPair();
            ours = (await pair.extractPublicKey()).bytes;
            final secret = await X25519().sharedSecretKey(
              keyPair: pair,
              remotePublicKey:
                  SimplePublicKey(theirs, type: KeyPairType.x25519),
            );
            _secret = Uint8List.fromList(await secret.extractBytes());
            key = await hapKey(_secret!, 'Pair-Verify-Encrypt-Salt',
                'Pair-Verify-Encrypt-Info');
            final signature = await Ed25519()
                .sign([...ours, ...id, ...theirs], keyPair: keys);
            answer = Tlv.write({
              Tlv.step: [2],
              Tlv.key: ours,
              Tlv.data: await _seal(key, 'PV-Msg02',
                  Tlv.write({Tlv.id: id, Tlv.signature: signature.bytes})),
            });
          } else {
            answer = Tlv.write({Tlv.step: [4]});
            next = HapCipher(
              await hapKey(_secret!, 'Control-Salt',
                  'Control-Read-Encryption-Key'),
              await hapKey(_secret!, 'Control-Salt',
                  'Control-Write-Encryption-Key'),
            );
          }
        } else if (method == 'SETUP') {
          final plist = decodeBplist(body)! as Map;
          answer = encodeBplist(plist.containsKey('streams')
              ? {
                  'streams': [
                    {'streamID': 3, 'type': 130},
                  ],
                }
              : {'eventPort': news.port});
        } else if (target == '/command') {
          final params = (decodeBplist(body)! as Map)['params'] as Map;
          final order = decodeBplist(params['data'] as Uint8List)!
              as Map<String, Object?>;
          orders.add(order);
          if (order['type'] == 'setRate' && order['rate'] == 1) {
            unawaited(_play());
          }
        }
        final head = ascii.encode(
            'RTSP/1.0 200 OK\r\nContent-Length: ${answer.length}\r\n\r\n');
        final whole = Uint8List.fromList([...head, ...answer]);
        socket.add(await cipher?.encrypt(whole) ?? whole);
        cipher = next ?? cipher;
      }
    }

    socket.listen(
      (d) => work = work.then((_) => read(d)),
      onError: (Object _) {},
    );
    unawaited(socket.done.catchError((_) {}));
  }

  Future<void> _play() async {
    final item = orders.firstWhere(
        (o) => o['type'] == 'insertPlayQueueItem')['item']! as Map;
    final client = HttpClient();
    try {
      final request =
          await client.getUrl(Uri.parse('${item['Content-Location']}'));
      request.headers.set('Range', 'bytes=0-1');
      final response = await request.close();
      await response.forEach(firstBytes.addAll);
      if (response.statusCode != 206) return;
      await say({
        'type': 'playbackState',
        'name': 'playing',
        'params': {'playbackState': 'playing'},
      });
    } on SocketException {
      // Nothing at that address: the screen stays black.
    } finally {
      client.close();
    }
  }
}

void main() {
  test('a film on this device plays on an Apple TV', () async {
    HttpOverrides.global = null;
    final folder = await Directory.systemTemp.createTemp('airplay');
    final film = File('${folder.path}/a.mp4')
      ..writeAsBytesSync([0, 0, 0, 24, ...ascii.encode('ftypmp42'), 1, 2, 3, 4]);
    final tv = await _AppleTv.start();
    addTearDown(() async {
      await CastRelay.instance.close();
      await tv.close();
      await folder.delete(recursive: true);
    });

    final receiver = NetworkAirPlayReceiver(
      id: 'tv',
      name: 'Salón',
      address: InternetAddress.loopbackIPv4,
      port: tv.door.port,
      isApple: true,
    );
    await SecureValueStore.write(
      'airplay_pairing_tv',
      HapCredentials(
        theirKey: Uint8List.fromList((await tv.keys.extractPublicKey()).bytes),
        theirId: tv.id,
        ourSeed: Uint8List.fromList(List.filled(32, 9)),
        ourId: Uint8List.fromList(ascii.encode('us')),
      ).encode(),
    );

    final session = await receiver.play(CastMedia(
      url: film.path,
      title: 'a',
      start: const Duration(seconds: 90),
    ));
    expect(tv.firstBytes, [0, 0]);
    final item = tv.orders.firstWhere(
        (o) => o['type'] == 'insertPlayQueueItem')['item']! as Map;
    // The one place that current Apple TVs take the start from.
    expect((item['Start-Position'] as Map)['value'], 90000);
    expect(session.progress.value.isPlaying, isTrue);

    await session.pause();
    expect(tv.orders.last, {'type': 'setRate', 'rate': 0.0});
    await tv.say({'type': 'playbackState', 'name': 'stopped'});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(session.isEnded.value, isTrue);
    await session.stop();
  });
}

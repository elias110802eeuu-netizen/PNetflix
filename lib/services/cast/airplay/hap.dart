import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

/// The pairing and the encryption that AirPlay took from HomeKit.
///
/// Once, with the code the television shows, both sides prove they know it and
/// swap keys for good ([PairSetup]). From then on, they recognize each other
/// by those keys on every connection ([PairVerify]).
///
/// Written after pyatv's (MIT license, Pierre Ståhl).

/// What is kept of a pairing.
class HapCredentials {
  /// The receiver's lasting public key and its name for itself.
  final Uint8List theirKey;
  final Uint8List theirId;

  /// This app's own.
  final Uint8List ourSeed;
  final Uint8List ourId;

  const HapCredentials({
    required this.theirKey,
    required this.theirId,
    required this.ourSeed,
    required this.ourId,
  });

  String encode() =>
      [theirKey, theirId, ourSeed, ourId].map(base64.encode).join(' ');

  static HapCredentials? decode(String? text) {
    final parts = text?.split(' ');
    if (parts == null || parts.length != 4) return null;
    final [a, b, c, d] = parts.map(base64.decode).toList();
    return HapCredentials(theirKey: a, theirId: b, ourSeed: c, ourId: d);
  }
}

/// The receiver did not accept the code or the keys.
class HapRefused implements Exception {
  final int code;
  const HapRefused(this.code);

  /// Too many wrong codes, or busy with another device.
  bool get isBusy => code >= 3 && code != 4;
}

// ── Messages ────────────────────────────────────────────────────────────

abstract final class Tlv {
  static const method = 0, id = 1, salt = 2, key = 3, proof = 4, data = 5;
  static const step = 6, error = 7, signature = 10, name = 17;

  static Uint8List write(Map<int, List<int>> values) {
    final out = BytesBuilder();
    values.forEach((tag, value) {
      var at = 0;
      do {
        final n = min(255, value.length - at);
        out
          ..addByte(tag)
          ..addByte(n)
          ..add(value.sublist(at, at + n));
        at += n;
      } while (at < value.length);
    });
    return out.toBytes();
  }

  /// Throws [HapRefused] when the message is a refusal.
  static Map<int, Uint8List> read(Uint8List b) {
    final values = <int, List<int>>{};
    for (var at = 0; at + 2 <= b.length;) {
      final end = min(b.length, at + 2 + b[at + 1]);
      (values[b[at]] ??= []).addAll(b.sublist(at + 2, end));
      at = end;
    }
    final refusal = values[error];
    if (refusal != null) throw HapRefused(refusal.firstOrNull ?? 1);
    return values.map((k, v) => MapEntry(k, Uint8List.fromList(v)));
  }
}

// ── Cryptography ────────────────────────────────────────────────────────

final _chacha = Chacha20.poly1305Aead();
final _ed25519 = Ed25519();
final _x25519 = X25519();

Future<Uint8List> hapKey(List<int> secret, String salt, String info) async {
  final key = await Hkdf(hmac: Hmac.sha512(), outputLength: 32).deriveKey(
    secretKey: SecretKey(secret),
    nonce: utf8.encode(salt),
    info: utf8.encode(info),
  );
  return Uint8List.fromList(await key.extractBytes());
}

Future<Uint8List> _seal(
  List<int> key,
  List<int> nonce,
  List<int> data, [
  List<int> aad = const [],
]) async {
  final box = await _chacha.encrypt(
    data,
    secretKey: SecretKey(key),
    nonce: nonce,
    aad: aad,
  );
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

Future<Uint8List> _open(
  List<int> key,
  List<int> nonce,
  Uint8List data, [
  List<int> aad = const [],
]) async =>
    Uint8List.fromList(await _chacha.decrypt(
      SecretBox(
        data.sublist(0, data.length - 16),
        nonce: nonce,
        mac: Mac(data.sublist(data.length - 16)),
      ),
      secretKey: SecretKey(key),
      aad: aad,
    ));

List<int> _named(String message) => [0, 0, 0, 0, ...ascii.encode(message)];

Uint8List _random(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
      [for (var i = 0; i < length; i++) random.nextInt(256)]);
}

BigInt _big(List<int> b) =>
    b.fold(BigInt.zero, (v, byte) => v << 8 | BigInt.from(byte));

Uint8List _bytes(BigInt v, [int length = 0]) {
  final out = <int>[];
  for (var rest = v; rest > BigInt.zero; rest >>= 8) {
    out.add((rest & BigInt.from(255)).toInt());
  }
  while (out.length < length) {
    out.add(0);
  }
  return Uint8List.fromList(out.reversed.toList());
}

List<int> _sha(List<int> data) => hash.sha512.convert(data).bytes;

/// Proof of knowing a code without saying it: SRP-6a with SHA-512 over the
/// 3072-bit group of RFC 5054.
class Srp {
  static final n = BigInt.parse(
    'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74'
    '020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437'
    '4FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED'
    'EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF05'
    '98DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB'
    '9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B'
    'E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718'
    '3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33'
    'A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7'
    'ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864'
    'D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E2'
    '08E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF',
    radix: 16,
  );
  static final g = BigInt.from(5);
  static const _size = 384;

  final Uint8List publicKey;
  final Uint8List proof;
  final Uint8List sessionKey;

  const Srp._(this.publicKey, this.proof, this.sessionKey);

  factory Srp(
    String code,
    Uint8List salt,
    Uint8List theirKey, {
    String user = 'Pair-Setup',
    Uint8List? secret,
  }) {
    var a = _big(secret ?? _random(32));
    // Implementations disagree on whether zeros in front count. One without
    // them is the same to all.
    while (secret == null && g.modPow(a, n).bitLength <= (_size - 1) * 8) {
      a = _big(_random(32));
    }
    final b = _big(theirKey);
    if (b % n == BigInt.zero) throw const HapRefused(2);
    final ours = _bytes(g.modPow(a, n), _size);
    final k = _big(_sha([..._bytes(n), ..._bytes(g, _size)]));
    final u = _big(_sha([...ours, ..._bytes(b, _size)]));
    final x = _big(_sha([...salt, ..._sha(utf8.encode('$user:$code'))]));
    final shared = (b - k * g.modPow(x, n)) % n;
    final key = _sha(_bytes(shared.modPow(a + u * x, n)));
    final hn = _sha(_bytes(n));
    final hg = _sha(_bytes(g));
    final proof = _sha([
      for (var i = 0; i < hn.length; i++) hn[i] ^ hg[i],
      ..._sha(utf8.encode(user)),
      ...salt,
      ...ours,
      ...theirKey,
      ...key,
    ]);
    return Srp._(ours, Uint8List.fromList(proof), Uint8List.fromList(key));
  }

  /// Whether [theirs] shows that the other side knows the code too.
  bool isAnsweredBy(List<int>? theirs) {
    final expected = _sha([...publicKey, ...proof, ...sessionKey]);
    return theirs != null &&
        theirs.length == expected.length &&
        Iterable<int>.generate(expected.length)
            .every((i) => theirs[i] == expected[i]);
  }
}

// ── The two conversations ───────────────────────────────────────────────

typedef HapSend = Future<Uint8List> Function(String path, Uint8List body);

abstract final class PairSetup {
  /// Makes the receiver show its code, asks for it with [askCode], and pairs.
  /// Null when nobody gave one.
  static Future<HapCredentials?> run(
    HapSend send,
    Future<String?> Function() askCode, {
    required String deviceName,
  }) async {
    await send('/pair-pin-start', Uint8List(0));
    final first = Tlv.read(await send(
      '/pair-setup',
      Tlv.write({
        Tlv.method: [0],
        Tlv.step: [1],
      }),
    ));
    final code = await askCode();
    if (code == null) return null;
    final srp = Srp(code, first[Tlv.salt]!, first[Tlv.key]!);
    final second = Tlv.read(await send(
      '/pair-setup',
      Tlv.write({
        Tlv.step: [3],
        Tlv.key: srp.publicKey,
        Tlv.proof: srp.proof,
      }),
    ));
    if (!srp.isAnsweredBy(second[Tlv.proof])) throw const HapRefused(2);

    final seed = _random(32);
    final pair = await _ed25519.newKeyPairFromSeed(seed);
    final ourKey = (await pair.extractPublicKey()).bytes;
    final ourId = Uint8List.fromList(ascii.encode(newUuid()));
    final signature = await _ed25519.sign(
      [
        ...await hapKey(srp.sessionKey, 'Pair-Setup-Controller-Sign-Salt',
            'Pair-Setup-Controller-Sign-Info'),
        ...ourId,
        ...ourKey,
      ],
      keyPair: pair,
    );
    final key = await hapKey(
        srp.sessionKey, 'Pair-Setup-Encrypt-Salt', 'Pair-Setup-Encrypt-Info');
    final third = Tlv.read(await send(
      '/pair-setup',
      Tlv.write({
        Tlv.step: [5],
        Tlv.data: await _seal(
          key,
          _named('PS-Msg05'),
          Tlv.write({
            Tlv.id: ourId,
            Tlv.key: ourKey,
            Tlv.signature: signature.bytes,
            Tlv.name: _packedName(deviceName),
          }),
        ),
      }),
    ));
    final theirs = Tlv.read(
      await _open(key, _named('PS-Msg06'), third[Tlv.data]!),
    );
    final isTheirs = await _ed25519.verify(
      [
        ...await hapKey(srp.sessionKey, 'Pair-Setup-Accessory-Sign-Salt',
            'Pair-Setup-Accessory-Sign-Info'),
        ...theirs[Tlv.id]!,
        ...theirs[Tlv.key]!,
      ],
      signature: Signature(
        theirs[Tlv.signature]!,
        publicKey:
            SimplePublicKey(theirs[Tlv.key]!, type: KeyPairType.ed25519),
      ),
    );
    if (!isTheirs) throw const HapRefused(2);
    return HapCredentials(
      theirKey: theirs[Tlv.key]!,
      theirId: theirs[Tlv.id]!,
      ourSeed: seed,
      ourId: ourId,
    );
  }

  /// `{"name": name}` in the packing Apple uses here. Names over 32 bytes
  /// would need a longer form.
  static List<int> _packedName(String name) {
    var text = utf8.encode(name);
    if (text.length > 32) text = utf8.encode('PNetflix');
    return [0xe1, 0x44, ...ascii.encode('name'), 0x40 + text.length, ...text];
  }
}

abstract final class PairVerify {
  /// Returns the secret the connection's keys come from.
  static Future<Uint8List> run(HapSend send, HapCredentials known) async {
    final pair = await _x25519.newKeyPair();
    final ours = (await pair.extractPublicKey()).bytes;
    final first = Tlv.read(await send(
      '/pair-verify',
      Tlv.write({
        Tlv.step: [1],
        Tlv.key: ours,
      }),
    ));
    final theirs = first[Tlv.key]!;
    final secret = await (await _x25519.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
    ))
        .extractBytes();
    final key = await hapKey(
        secret, 'Pair-Verify-Encrypt-Salt', 'Pair-Verify-Encrypt-Info');
    final about =
        Tlv.read(await _open(key, _named('PV-Msg02'), first[Tlv.data]!));
    final isKnown = await _ed25519.verify(
      [...theirs, ...about[Tlv.id]!, ...ours],
      signature: Signature(
        about[Tlv.signature]!,
        publicKey: SimplePublicKey(known.theirKey, type: KeyPairType.ed25519),
      ),
    );
    if (!isKnown) throw const HapRefused(2);
    final signature = await _ed25519.sign(
      [...ours, ...known.ourId, ...theirs],
      keyPair: await _ed25519.newKeyPairFromSeed(known.ourSeed),
    );
    Tlv.read(await send(
      '/pair-verify',
      Tlv.write({
        Tlv.step: [3],
        Tlv.data: await _seal(
          key,
          _named('PV-Msg03'),
          Tlv.write({Tlv.id: known.ourId, Tlv.signature: signature.bytes}),
        ),
      }),
    ));
    return Uint8List.fromList(secret);
  }
}

/// Encrypts one connection, in pieces of up to 1024 bytes with their length
/// in front.
class HapCipher {
  final Uint8List outKey, inKey;
  int _sent = 0, _received = 0;
  Uint8List _pending = Uint8List(0);

  HapCipher(this.outKey, this.inKey);

  static List<int> _counter(int n) => [
        0, 0, 0, 0, //
        ...(ByteData(8)..setUint64(0, n, Endian.little)).buffer.asUint8List(),
      ];

  Future<Uint8List> encrypt(Uint8List data) async {
    final out = BytesBuilder();
    for (var at = 0; at < data.length; at += 1024) {
      final piece = data.sublist(at, min(at + 1024, data.length));
      final length = [piece.length & 255, piece.length >> 8];
      out
        ..add(length)
        ..add(await _seal(outKey, _counter(_sent++), piece, length));
    }
    return out.toBytes();
  }

  /// What can be read so far, keeping the rest for when more arrives.
  Future<Uint8List> decrypt(Uint8List data) async {
    _pending = Uint8List.fromList([..._pending, ...data]);
    final out = BytesBuilder();
    while (_pending.length >= 2) {
      final end = 2 + (_pending[0] | _pending[1] << 8) + 16;
      if (_pending.length < end) break;
      out.add(await _open(
        inKey,
        _counter(_received++),
        _pending.sublist(2, end),
        _pending.sublist(0, 2),
      ));
      _pending = _pending.sublist(end);
    }
    return out.toBytes();
  }
}

String newUuid() {
  final b = _random(16);
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-').toUpperCase();
}

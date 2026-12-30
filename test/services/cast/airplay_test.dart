import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/cast/airplay/bplist.dart';
import 'package:playtorriomov/services/cast/airplay/hap.dart';
import 'package:playtorriomov/services/cast/airplay/network_air_play.dart';

Uint8List _hex(String h) => Uint8List.fromList([
      for (var i = 0; i < h.length; i += 2)
        int.parse(h.substring(i, i + 2), radix: 16),
    ]);

void main() {
  test('a code is proven as another implementation proves it', () {
    // Worked out with srptools, the Python library pyatv pairs with.
    final srp = Srp(
      '1234',
      _hex('beb25379d1a8581eb5a727673a2441ee'),
      _hex(
        '4e4547a9f93ccaea76dd793a6c0ffce0385d8dfe338ace8704689ff238cda958'
        'ef7795e63c38880da7426c5d2678878a6337ce7dd608ce4cbf3534d26d9c43b0'
        '88ee474e96242533a942fde8274fc1f5c6b496fab89a0e51bcc98d7544ed0192'
        'a6d749fc9e16240d7b6523e6b6670e355280e91e67a96b0fef40f5041f6eaec7'
        'de0051bb9b4ea504e915b1c469351ed0f06e5fb3f1fa2dbe57296e8ba77823b9'
        '6cb588f525fa6eb53ace342db250ac4ce8ec9f9ea4a4745f77a36bf25e48f346'
        'a7f099d35b632bb71d7b2c9fe2da640819925677af7272044ba0995da9029823'
        'c5e6562aef6f745047d775c2f48ebcc1755315b7040840f341f898d3797f89d8'
        'a23ea88f73ce211711eefa702a2f8fea8ec9ba8542264a2869bc4e6ef2958067'
        'a817e5c3511baa4d4d57f9582fc3a45d1072244982649b53cde7a618e3bb7df2'
        '7ced66c681a8cc9b12821edd53e099140e69c4f9c1fc7dacae189f96103b9f4e'
        '0a93ceb15b9eb628802c7987f9f47e7161d1f2054abe5e5bd48cb3d0901578f8',
      ),
      secret: _hex(
        '60975527035cf2ad1989806f0407210bc81edc04e2762a56afd529ddda2d4393',
      ),
    );
    expect('${sha256.convert(srp.publicKey)}',
        '71f46d1d2c9ec34bdc2f84272e74d959c24c07326f1e7c5313a525fcac3c2b98');
    expect(
      srp.proof,
      _hex(
        '71eeb1460f9a3947e7a66e87a80e4d7e2ab3a2685f2a789e802475192aec98c5'
        'a0b973b71bb28a5b1d7ee710036c3dd9343968e7dca7a617cb21d02fd8523127',
      ),
    );
    expect(
      srp.isAnsweredBy(_hex(
        '291ef1c9f483c4e9a5a9afcc2dd2c013fad2bab2b21339ed4a77d90c55299b25'
        'a8b9cf83afaa3d19c27217a2cde36efdaa947c20a79c7428571fffb00435de93',
      )),
      isTrue,
    );
    expect(srp.isAnsweredBy(srp.proof), isFalse);
  });

  test('what one side encrypts the other reads, however it is cut', () async {
    final a = Uint8List(32), b = Uint8List(32)..fillRange(0, 32, 1);
    final ours = HapCipher(a, b), theirs = HapCipher(b, a);
    final text = Uint8List.fromList(List.generate(3000, (i) => i & 255));
    final sealed = await ours.encrypt(text);
    final read = <int>[];
    for (var at = 0; at < sealed.length; at += 700) {
      read.addAll(await theirs.decrypt(Uint8List.sublistView(
          sealed, at, at + 700 > sealed.length ? sealed.length : at + 700)));
    }
    expect(read, text);
  });

  test('a long value goes in pieces, and a refusal is told', () {
    final key = List.generate(384, (i) => i & 255);
    expect(Tlv.read(Tlv.write({Tlv.step: [3], Tlv.key: key}))[Tlv.key], key);
    expect(() => Tlv.read(Tlv.write({Tlv.error: [2]})),
        throwsA(isA<HapRefused>()));
  });

  test('property lists survive the trip', () {
    final value = {
      'text': 'Recámara', 'plain': 'x' * 40, 'big': 5000000000, 'small': 7, //
      'negative': -3, 'real': 1.5, 'yes': true, 'no': false,
      'bytes': Uint8List.fromList([1, 2, 3]),
      'list': [for (var i = 0; i < 300; i++) i],
    };
    expect(decodeBplist(encodeBplist(value)), value);
    expect(decodeBplist(Uint8List(60)), isNull);
    expect(decodeBplist(encodeBplist(value).sublist(0, 200)), isNull);
  });

  test('screens are told from loudspeakers', () {
    final at = InternetAddress('192.0.2.1');
    NetworkAirPlayReceiver? find(String model, int features) =>
        NetworkAirPlayReceiver.parse(
          {'deviceID': 'a', 'name': 'x', 'model': model, 'features': features},
          at,
        );
    // As an Apple TV 4K and a Hisense television answered.
    expect(find('AppleTV6,2', 4330034975077294037)!.isApple, isTrue);
    expect(find('SmartTV 4K FFM', 3324124306836176)!.isApple, isFalse);
    expect(find('AudioAccessory5,1', 0x4A7FCA00), isNull);
    expect(NetworkAirPlayReceiver.parse('nonsense', at), isNull);
  });
}

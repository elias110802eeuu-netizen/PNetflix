import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/ratings/phone_handoff.dart';

void main() {
  final page = Uri.parse('https://letterboxd.com/imdb/tt1392170/');
  late PhoneHandoff handoff;
  late HttpClient phone;
  var opened = false;

  setUp(() async {
    opened = false;
    handoff = await PhoneHandoff.start(
      page,
      localAddress: InternetAddress.loopbackIPv4,
    );
    handoff.opened.then((_) => opened = true);
    phone = HttpClient();
  });

  tearDown(() async {
    phone.close(force: true);
    await handoff.close();
  });

  Future<HttpClientResponse> ask(String method, Uri address) async {
    final request = await phone.openUrl(method, address);
    request.followRedirects = false;
    final response = await request.close();
    await response.drain<void>();
    return response;
  }

  test('a phone that scans the code is sent to the page', () async {
    expect(handoff.noticesScan, isTrue);
    final response = await ask('GET', handoff.address);
    expect(response.statusCode, HttpStatus.found);
    expect(response.headers.value('location'), '$page');
    await handoff.opened.timeout(const Duration(seconds: 2));
  });

  test('anything else on the network does not close the code', () async {
    final other = await ask('GET', handoff.address.replace(path: '/'));
    expect(other.statusCode, HttpStatus.notFound);
    await ask('HEAD', handoff.address);
    expect(opened, isFalse);
  });
}

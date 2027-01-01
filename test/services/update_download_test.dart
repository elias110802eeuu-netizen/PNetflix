import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/updater/app_updater_service.dart';
import 'package:playtorriomov/services/updater/update_download.dart';

void main() {
  final body = utf8.encode('the new version');
  final print = '${sha256.convert(body)}';
  late HttpServer server;
  late Directory folder;
  late File target;

  setUp(() async {
    HttpOverrides.global = null;
    folder = await Directory.systemTemp.createTemp('update');
    target = File('${folder.path}/app.exe');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      if (r.uri.path == '/missing') r.response.statusCode = 404;
      if (r.uri.path == '/slow') {
        r.response.bufferOutput = false;
        r.response.contentLength = 1000;
        r.response.add(body);
        return;
      }
      r.response.add(body);
      await r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}/$path');

  test('what was published is kept, whole', () async {
    target.writeAsStringSync('an older one');
    expect(await UpdateDownload().run(at('a'), target, sha256: print), isTrue);
    expect(target.readAsBytesSync(), body);
    expect(folder.listSync(), hasLength(1));
  });

  test('an error page or a changed file is never left as the update', () async {
    await expectLater(
      UpdateDownload().run(at('missing'), target),
      throwsA(isA<HttpException>()),
    );
    await expectLater(
      UpdateDownload().run(at('a'), target, sha256: '0' * 64),
      throwsA(isA<HttpException>()),
    );
    expect(folder.listSync(), isEmpty);
  });

  test('canceled, it ends and leaves nothing', () async {
    final download = UpdateDownload();
    final started = Completer<void>();
    final end = download.run(at('slow'), target, onProgress: (_) {
      if (!started.isCompleted) started.complete();
    });
    await started.future;
    download.cancel();
    expect(await end.timeout(const Duration(seconds: 5)), isFalse);
    expect(folder.listSync(), isEmpty);
  });

  test('the fingerprint is the one of the chosen file', () {
    final assets = [
      {'browser_download_url': 'https://x/a', 'digest': 'sha256:${'A' * 64}'},
      {'browser_download_url': 'https://x/b'},
    ];
    expect(AppUpdaterService.sha256Of(assets, 'https://x/a'), 'a' * 64);
    expect(AppUpdaterService.sha256Of(assets, 'https://x/b'), isNull);
  });

  test('only a version is taken for one', () {
    expect(AppUpdaterService.isVersion('2.0.14'), isTrue);
    expect(AppUpdaterService.isVersion('2.1.0-rc.1'), isTrue);
    for (final bad in ['../../x', '2.0.14/../a', 'latest', '']) {
      expect(AppUpdaterService.isVersion(bad), isFalse, reason: bad);
    }
  });
}

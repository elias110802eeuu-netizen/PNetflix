import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/download/download_task_model.dart';
import 'package:playtorriomov/services/download/hls_download_engine.dart';

void main() {
  late Directory folder;
  late HttpServer server;
  late Map<String, List<int>> pages;
  final asked = <String>[];

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('hls');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    asked.clear();
    server.listen((request) async {
      asked.add(request.uri.path);
      final page = pages[request.uri.path];
      if (page == null) {
        request.response.statusCode = 404;
      } else {
        request.response.add(page);
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  Future<DownloadTask> run() async {
    late DownloadTask last;
    await HlsDownloadEngine.downloadHlsStream(
      task: DownloadTask(
        id: 'a',
        title: 'a',
        mediaId: 'a',
        type: 'movie',
        sourceType: DownloadSourceType.http,
        sourceName: 'a',
        rawUrl: 'http://127.0.0.1:${server.port}/a.m3u8',
        targetFilePath: '${folder.path}/a.mp4',
        createdAt: DateTime(2026),
      ),
      onProgress: (t) => last = t,
      isPausedOrCanceled: () => false,
    );
    return last;
  }

  test('an encrypted stream without its key fails, and saves no noise',
      () async {
    pages = {
      '/a.m3u8': utf8.encode(
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="gone.key"\n'
        '#EXTINF:4,\n0.ts\n#EXT-X-ENDLIST\n',
      ),
      '/0.ts': List.filled(32, 1),
    };
    await expectLater(run(), throwsException);
    expect(File('${folder.path}/a.mp4').existsSync(), isFalse);
  });

  test('going on drops the segment that was cut halfway', () async {
    pages = {
      '/a.m3u8': utf8.encode(
        '#EXTM3U\n#EXTINF:4,\n0.ts\n#EXTINF:4,\n1.ts\n#EXT-X-ENDLIST\n',
      ),
      '/0.ts': [1, 1, 1, 1],
      '/1.ts': [2, 2, 2, 2],
    };
    // The app was closed with half of the second one written.
    File('${folder.path}/a.mp4.part').writeAsBytesSync([1, 1, 1, 1, 2, 2]);
    File('${folder.path}/a.mp4.hls_meta.json').writeAsStringSync(
      jsonEncode({'lastSegmentIndex': 1, 'bytesWritten': 4}),
    );
    expect((await run()).isCompleted, isTrue);
    expect(File('${folder.path}/a.mp4').readAsBytesSync(), [
      1, 1, 1, 1, 2, 2, 2, 2, //
    ]);
    expect(asked, isNot(contains('/0.ts')));
  });
}

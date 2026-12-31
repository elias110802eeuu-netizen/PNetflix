import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:playtorriomov/models/download/download_task_model.dart';
import 'package:playtorriomov/models/stream/stream_model.dart';
import 'package:playtorriomov/services/download/download_service.dart';

class _Paths extends PathProviderPlatform {
  final String path;
  _Paths(this.path);

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

/// A server of one file that can hang up halfway, as poor connections do.
class _Server {
  final ServerSocket socket;
  final Uint8List film;

  /// How many bytes each answer sends before hanging up. Past the list, all.
  final List<int> cuts;

  /// Whether to answer the way [cuts] says for ever.
  final bool isHopeless;

  /// Sends the beginning and then nothing, without hanging up.
  final bool stalls;
  final List<int> asked = [];

  _Server(this.socket, this.film, this.cuts, this.isHopeless, this.stalls) {
    socket.listen((client) {
      final head = StringBuffer();
      client.listen((bytes) async {
        head.write(String.fromCharCodes(bytes));
        if (!'$head'.contains('\r\n\r\n')) return;
        final range = RegExp(
          r'range: bytes=(\d+)-',
          caseSensitive: false,
        ).firstMatch('$head');
        final from = int.parse(range?[1] ?? '0');
        final turn = asked.length;
        asked.add(from);
        final cut = turn < cuts.length
            ? cuts[turn]
            : (isHopeless ? 0 : film.length);
        final end = (from + cut).clamp(0, film.length);
        client.write(
          range == null
              ? 'HTTP/1.1 200 OK\r\n'
              : 'HTTP/1.1 206 Partial Content\r\n'
                    'Content-Range: bytes $from-${film.length - 1}/${film.length}\r\n',
        );
        client.write('Content-Length: ${film.length - from}\r\n\r\n');
        client.add(film.sublist(from, end));
        await client.flush();
        if (!stalls) client.destroy();
      }, onError: (_) {});
      unawaited(client.done.catchError((_) {}));
    });
  }

  static Future<_Server> start(
    int seed, {
    List<int> cuts = const [],
    bool isHopeless = false,
    bool stalls = false,
  }) async => _Server(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    Uint8List.fromList([for (var i = 0; i < 50000; i++) (i * seed) % 251]),
    cuts,
    isHopeless,
    stalls,
  );

  String get url => 'http://127.0.0.1:${socket.port}/film.mp4';
}

void main() {
  final service = DownloadService.instance;
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('descargas');
    PathProviderPlatform.instance = _Paths(folder.path);
    DownloadService.retryUnit = const Duration(milliseconds: 5);
    service.tasksNotifier.value = [];
  });

  tearDown(() async {
    for (final t in service.tasksNotifier.value) {
      await service.deleteDownload(t.id);
    }
    await folder.delete(recursive: true).catchError((_) => folder);
  });

  Future<DownloadTask> download(
    _Server server, {
    String title = 'Film',
    String mediaId = 'tt1',
    String? year,
  }) => service.startDownload(
    title: title,
    mediaId: mediaId,
    type: 'movie',
    year: year,
    source: StreamSource(url: server.url, addonName: 'Test'),
    customDownloadDir: folder.path,
  );

  DownloadTask now(DownloadTask task) =>
      service.tasksNotifier.value.firstWhere((t) => t.id == task.id);

  Future<DownloadTask> until(
    DownloadTask task,
    bool Function(DownloadTask) isIt,
  ) async {
    for (var i = 0; i < 500; i++) {
      if (isIt(now(task))) return now(task);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('still ${now(task).status} (${now(task).error})');
  }

  test('a connection that drops many times still brings the whole film',
      () async {
    final server = await _Server.start(7, cuts: List.filled(8, 5000));
    final task = await download(server);
    final done = await until(task, (t) => t.isCompleted || t.isFailed);
    expect(done.error, isNot(contains('Exception')));
    expect(done.status, DownloadStatus.completed);
    expect(await File(done.targetFilePath).readAsBytes(), server.film);
    expect(server.asked.length, greaterThan(5));
  });

  test('a film that never arrives whole is failed, not finished', () async {
    final server = await _Server.start(7, cuts: [5000], isHopeless: true);
    final task = await download(server);
    final done = await until(task, (t) => t.isCompleted || t.isFailed);
    expect(done.status, DownloadStatus.failed);
    expect(File(done.targetFilePath).existsSync(), isFalse);
  });

  test('another source does not go on from what the first one left', () async {
    final first = await _Server.start(7, cuts: [20000], stalls: true);
    final task = await download(first);
    final part = File('${task.targetFilePath}.part');
    await until(task, (_) => part.existsSync() && part.lengthSync() > 0);
    await service.pauseDownload(task.id);

    final second = await _Server.start(11);
    final other = await download(second);
    final done = await until(other, (t) => t.isCompleted || t.isFailed);
    expect(await File(done.targetFilePath).readAsBytes(), second.film);
    expect(second.asked, [0]);
  });

  test('pausing works on a stalled connection, and resuming goes on', () async {
    final server = await _Server.start(7, cuts: [20000], stalls: true);
    final task = await download(server);
    final part = File('${task.targetFilePath}.part');
    await until(task, (_) => part.existsSync() && part.lengthSync() > 0);
    await service.pauseDownload(task.id).timeout(const Duration(seconds: 3));
    expect(now(task).status, DownloadStatus.paused);

    await service.resumeDownload(task.id);
    final done = await until(task, (t) => t.isCompleted || t.isFailed);
    expect(await File(done.targetFilePath).readAsBytes(), server.film);
    expect(server.asked, [0, 20000]);
  });

  test('canceling leaves nothing behind', () async {
    final server = await _Server.start(7, cuts: [20000], stalls: true);
    final task = await download(server);
    final part = File('${task.targetFilePath}.part');
    await until(task, (_) => part.existsSync() && part.lengthSync() > 0);
    await service.cancelDownload(task.id);
    expect(part.existsSync(), isFalse);
    expect(now(task).status, DownloadStatus.canceled);
  });

  test('two films of the same title get a file each', () async {
    final old = await _Server.start(7);
    final remake = await _Server.start(11);
    final a = await download(old, mediaId: 'tt1', year: '1984');
    final b = await download(remake, mediaId: 'tt2', year: '2021');
    expect(b.targetFilePath, isNot(a.targetFilePath));
    await until(a, (t) => t.isCompleted);
    await until(b, (t) => t.isCompleted);
    expect(await File(a.targetFilePath).readAsBytes(), old.film);
    expect(await File(b.targetFilePath).readAsBytes(), remake.film);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../models/download/download_task_model.dart';
import '../../models/stream/stream_model.dart';
import '../../utils/download/download_path_helper.dart';
import '../../utils/platform/storage_space_helper.dart';
import '../debrid/debrid_service.dart';
import '../playback_coordinator.dart';
import '../stream/torrent_stream_service.dart';
import 'hls_download_engine.dart';

/// Comprehensive Background & In-App Download Manager.
///
/// Features:
/// - Native TorrServer disk downloading with rarest-first piece swarm throughput for P2P.
/// - Resilient Dart HTTP Range downloading for Cloud Debrid and direct HTTP/Addon streams.
/// - Full HLS (.m3u8) multi-chunk parsing, AES-128 decryption, and seamless concatenation.
/// - Task persistence across app launches with seamless pause and resume.
/// - Background Wakelock protection while downloads are active.
class DownloadService {
  // ── Singleton ──────────────────────────────────────────────────────────────
  static final DownloadService instance = DownloadService._internal();
  factory DownloadService() => instance;
  DownloadService._internal();

  // ── State & Notifiers ─────────────────────────────────────────────────────
  final ValueNotifier<List<DownloadTask>> tasksNotifier = ValueNotifier<List<DownloadTask>>([]);
  bool _isInitialized = false;

  // Active HTTP download clients/subscriptions keyed by taskId
  final Map<String, HttpClient> _httpClients = {};
  final Map<String, IOSink> _httpFileSinks = {};

  /// The attempt each task is on. Pausing, canceling and resuming all start a
  /// new number, so an attempt still waiting for an answer finds out it was
  /// left behind, instead of writing to the same file as the next one.
  final Map<String, int> _runs = {};

  int _startRun(String taskId) => _runs[taskId] = (_runs[taskId] ?? 0) + 1;
  bool _isCurrent(String taskId, int run) => _runs[taskId] == run;

  /// How many times in a row a transfer may fail without a single new byte.
  static const _maxAttempts = 5;

  /// The wait before a new try, multiplied by how many have failed.
  @visibleForTesting
  static Duration retryUnit = const Duration(seconds: 2);

  // ── Initialization ────────────────────────────────────────────────────────
  Future<void> initialize() async {
    if (_isInitialized) return;
    await _loadPersistedTasks();
    _isInitialized = true;
  }

  // ── Task Persistence ───────────────────────────────────────────────────────
  static const String _storageFilename = 'playtorrio_download_tasks.json';

  Future<File> _getStorageFile() async {
    final docDir = await getApplicationDocumentsDirectory();
    return File(p.join(docDir.path, _storageFilename));
  }

  Future<void> _loadPersistedTasks() async {
    try {
      final file = await _getStorageFile();
      if (!await file.exists()) return;

      final content = await file.readAsString();
      if (content.isEmpty) return;

      final List<dynamic> jsonList = jsonDecode(content);
      final tasks = <DownloadTask>[];

      for (final item in jsonList) {
        if (item is Map<String, dynamic>) {
          var task = DownloadTask.fromJson(item);
          // If app was terminated while downloading, set state to paused
          if (task.status == DownloadStatus.downloading || task.status == DownloadStatus.queued) {
            task = task.copyWith(status: DownloadStatus.paused);
          }
          // Verify completed file still exists on disk
          if (task.status == DownloadStatus.completed) {
            final f = File(task.targetFilePath);
            if (!f.existsSync()) {
              task = task.copyWith(
                status: DownloadStatus.failed,
                error: 'File was moved or deleted from disk',
              );
            }
          }
          tasks.add(task);
        }
      }

      tasksNotifier.value = tasks;
      _updateWakelockState();
    } catch (e) {
      debugPrint('[DownloadService] Failed to load persisted tasks: $e');
    }
  }

  Future<void> _persistTasks() async {
    try {
      final file = await _getStorageFile();
      final jsonList = tasksNotifier.value.map((t) => t.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList));
    } catch (e) {
      debugPrint('[DownloadService] Failed to persist tasks: $e');
    }
  }

  void _updateTask(DownloadTask updated) {
    final current = List<DownloadTask>.from(tasksNotifier.value);
    final idx = current.indexWhere((t) => t.id == updated.id);
    if (idx != -1) {
      current[idx] = updated;
      tasksNotifier.value = current;
      _persistTasks();
    }
    _updateWakelockState();
  }

  bool _holdsWakelock = false;

  void _updateWakelockState() {
    final hasActive = tasksNotifier.value.any((t) => t.status == DownloadStatus.downloading);
    if (hasActive == _holdsWakelock) return;
    _holdsWakelock = hasActive;
    // The lock is one for the whole app: a download that ends must not turn
    // the screen off on the film being watched.
    if (!hasActive && PlaybackCoordinator.isPlaying) return;
    unawaited(
      WakelockPlus.toggle(enable: hasActive).catchError(
        (Object e) => debugPrint('[DownloadService] wakelock: $e'),
      ),
    );
  }

  // ── Public API: Start Download ─────────────────────────────────────────────

  /// Starts downloading a stream source.
  /// Checks disk space before initiating and manages P2P/Debrid/HTTP routing.
  Future<DownloadTask> startDownload({
    required String title,
    required String mediaId,
    required String type, // 'movie', 'series', 'anime'
    int? season,
    int? episode,
    String? episodeTitle,
    String? posterUrl,
    String? backdropUrl,
    String? year,
    required StreamSource source,
    String? customDownloadDir,
  }) async {
    await initialize();

    final downloadDir = customDownloadDir ?? await DownloadPathHelper.getDownloadsDirectoryPath();
    final now = DateTime.now();
    final taskId = 'dl_${mediaId}_${season ?? 0}_${episode ?? 0}_${now.millisecondsSinceEpoch}';

    final safeTitle = DownloadPathHelper.sanitizeFilename(title);
    final epSuffix = (season != null && episode != null)
        ? '_S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}'
        : '';
    final baseFilename = '$safeTitle$epSuffix';

    final rawUrl = source.url;
    var infoHash = source.infoHash;
    final isMagnetUrl = rawUrl != null && rawUrl.startsWith('magnet:');
    if ((infoHash == null || infoHash.isEmpty) && isMagnetUrl) {
      final match = RegExp(r'[0-9a-fA-F]{40}').firstMatch(rawUrl);
      if (match != null) {
        infoHash = match.group(0);
      }
    }

    String? fullMagnet;
    if (isMagnetUrl) {
      fullMagnet = rawUrl;
    } else if (infoHash != null && infoHash.isNotEmpty) {
      fullMagnet = 'magnet:?xt=urn:btih:$infoHash';
      if (source.sources != null) {
        for (final s in source.sources!) {
          if (s.startsWith('tracker:')) {
            final tr = s.replaceFirst('tracker:', '');
            fullMagnet = '$fullMagnet&tr=${Uri.encodeComponent(tr)}';
          }
        }
      }
    }

    final isTorrent = (infoHash != null && infoHash.isNotEmpty) || isMagnetUrl;
    final useDebrid = isTorrent && await DebridService().isDebridActiveForStreams();

    DownloadSourceType sourceType;
    String targetExt = '.mp4';

    if (isTorrent && !useDebrid) {
      sourceType = DownloadSourceType.p2p;
      targetExt = '.mkv'; // Standard container for torrent video
    } else if (useDebrid) {
      sourceType = DownloadSourceType.debrid;
    } else {
      sourceType = DownloadSourceType.http;
      if (rawUrl != null && rawUrl.toLowerCase().contains('.mkv')) {
        targetExt = '.mkv';
      }
    }

    final existing = tasksNotifier.value
        .where((t) =>
            t.mediaId == mediaId && t.season == season && t.episode == episode)
        .firstOrNull;
    if (existing != null &&
        (existing.isDownloading ||
            existing.isCompleted ||
            existing.status == DownloadStatus.queued)) {
      return existing;
    }

    final targetPath = _freePath(
      [
        p.join(downloadDir, '$baseFilename$targetExt'),
        if (year != null && year.isNotEmpty)
          p.join(
            downloadDir,
            '$baseFilename (${DownloadPathHelper.sanitizeFilename(year)})$targetExt',
          ),
        for (var n = 2; n < 100; n++)
          p.join(downloadDir, '$baseFilename ($n)$targetExt'),
      ],
      except: existing,
    );

    final task = DownloadTask(
      id: taskId,
      title: (season != null && episode != null)
          ? '$title - S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}'
          : title,
      mediaId: mediaId,
      type: type,
      season: season,
      episode: episode,
      episodeTitle: episodeTitle,
      posterUrl: posterUrl,
      backdropUrl: backdropUrl,
      year: year,
      sourceType: sourceType,
      sourceName: source.name ?? source.addonName,
      // Resolved through the roster now, so the row reads the site
      // ("HindMoviez") rather than the delivery label most scrapers stamp
      // ("PlayTorrioHTTP"). Read once here: the source object is gone by
      // the time the row is drawn.
      addonName: source.addonName,
      rawUrl: source.url,
      magnet: fullMagnet,
      infoHash: infoHash,
      fileIdx: source.fileIdx,
      filename: source.filename,
      headers: source.headers,
      // Read off the source now, because the source object is gone by the
      // time the Downloads row is drawn -- and these are the two things a
      // viewer wants to know about a file they already have: how good it is
      // and what language it is in.
      quality: source.quality,
      audioLanguages: source
          .getAudioLanguages(mediaTitle: title)
          .toList(growable: false),
      targetFilePath: targetPath,
      status: DownloadStatus.queued,
      createdAt: now,
    );

    // It takes the place of a stopped one, and goes on from what that one had
    // only when both are the same file: the end of one release after the
    // start of another is a film that breaks halfway.
    if (existing != null) {
      _startRun(existing.id);
      await _cleanupHttpTask(existing.id);
    }
    if (existing == null || !_isSameFile(existing, task)) {
      if (existing != null) await _deletePartials(existing.targetFilePath);
      await _deletePartials(targetPath);
    }

    tasksNotifier.value = [
      task,
      for (final t in tasksNotifier.value)
        if (t.id != existing?.id) t,
    ];
    await _persistTasks();

    // Begin download in background without blocking caller/player
    _executeDownload(task);
    return task;
  }

  /// The first of [paths] no other download writes to: two films may share a
  /// title.
  String _freePath(List<String> paths, {DownloadTask? except}) {
    final taken = {
      for (final t in tasksNotifier.value)
        if (t.id != except?.id && t.status != DownloadStatus.canceled)
          t.targetFilePath,
    };
    return paths.firstWhere(
      (path) => !taken.contains(path),
      orElse: () => paths.last,
    );
  }

  static bool _isSameFile(DownloadTask a, DownloadTask b) {
    if (a.sourceType != b.sourceType || a.targetFilePath != b.targetFilePath) {
      return false;
    }
    final hash = a.infoHash?.toLowerCase();
    return hash == null
        ? a.rawUrl == b.rawUrl
        : hash == b.infoHash?.toLowerCase() &&
            a.fileIdx == b.fileIdx &&
            a.filename == b.filename;
  }

  static Future<void> _deletePartials(String targetPath) async {
    for (final ending in const ['.part', '.hls_meta.json']) {
      final file = File('$targetPath$ending');
      try {
        if (await file.exists()) await file.delete();
      } catch (e) {
        debugPrint('[DownloadService] leftover not deleted: $e');
      }
    }
  }

  Future<void> _executeDownload(DownloadTask task) async {
    final run = _startRun(task.id);
    _updateTask(task.copyWith(status: DownloadStatus.downloading, error: null));

    switch (task.sourceType) {
      case DownloadSourceType.p2p:
        await _executeP2PDownload(task, run);
        break;
      case DownloadSourceType.debrid:
        await _executeDebridDownload(task, run);
        break;
      case DownloadSourceType.http:
        if (HlsDownloadEngine.isHlsUrl(task.rawUrl)) {
          await _executeHlsDownload(task, run);
        } else {
          await _executeHttpDownload(task, run);
        }
        break;
    }
  }

  // ── Engine 1: TorrServer P2P Swarm Download ───────────────────────────────

  Future<void> _executeP2PDownload(DownloadTask task, int run) async {
    try {
      final tss = TorrentStreamService();
      if (!tss.controller.isRunning || tss.state != EngineState.ready) {
        final started = await tss.start();
        if (!started) {
          throw Exception('Failed to initialize TorrServer background engine');
        }
      }

      final magnet = task.magnet ?? (task.infoHash != null ? 'magnet:?xt=urn:btih:${task.infoHash}' : '');
      if (magnet.isEmpty) throw Exception('No valid magnet link for torrent download');

      // Resolve stream URL from TorrentStreamService
      final streamUrl = await tss.streamTorrent(
        magnet,
        season: task.season,
        episode: task.episode,
        fileIdx: task.fileIdx,
        filename: task.filename,
      );
      // Finding the file can take most of a minute: time to change one's mind.
      if (!_isCurrent(task.id, run)) return;

      if (streamUrl == null || streamUrl.isEmpty) {
        throw Exception('TorrServer could not resolve media stream URL');
      }

      final match = RegExp(r'[0-9a-fA-F]{40}').firstMatch(streamUrl);
      final hash = match?.group(0) ?? task.infoHash;

      // Stream torrent from TorrServer over loopback directly to destination file
      final p2pTask = task.copyWith(rawUrl: streamUrl, infoHash: hash);
      _updateTask(p2pTask);
      await _executeHttpDownload(p2pTask, run);
    } catch (e) {
      if (_isCurrent(task.id, run)) {
        _updateTask(task.copyWith(
          status: DownloadStatus.failed,
          error: e.toString(),
        ));
      }
    }
  }

  // ── Engine 2: Cloud Debrid Resolve + Dart HTTP Download ────────────────────

  Future<void> _executeDebridDownload(DownloadTask task, int run) async {
    try {
      final debrid = DebridService();
      final magnet = task.magnet ?? (task.infoHash != null ? 'magnet:?xt=urn:btih:${task.infoHash}' : '');

      final debridFiles = await debrid.resolveMagnet(
        magnet: magnet,
        fileIndex: task.fileIdx,
        filename: task.filename ?? task.title,
        season: task.season,
        episode: task.episode,
      );
      if (!_isCurrent(task.id, run)) return;

      if (debridFiles.isEmpty || debridFiles.first.downloadUrl.isEmpty) {
        throw Exception('Debrid cloud returned no direct download links');
      }

      final directDownloadUrl = debridFiles.first.downloadUrl;
      final debridTask = task.copyWith(rawUrl: directDownloadUrl);
      if (HlsDownloadEngine.isHlsUrl(directDownloadUrl)) {
        await _executeHlsDownload(debridTask, run);
      } else {
        await _executeHttpDownload(debridTask, run);
      }
    } catch (e) {
      if (!_isCurrent(task.id, run)) return;
      _updateTask(task.copyWith(
        status: DownloadStatus.failed,
        error: e.toString(),
      ));
    }
  }

  // ── Engine 3: Full HLS Multi-Segment Downloader ────────────────────────────

  Future<void> _executeHlsDownload(DownloadTask task, int run) async {
    try {
      await HlsDownloadEngine.downloadHlsStream(
        task: task,
        onProgress: (updated) {
          if (_isCurrent(task.id, run)) _updateTask(updated);
        },
        isPausedOrCanceled: () => !_isCurrent(task.id, run),
      );
    } catch (e) {
      if (_isCurrent(task.id, run)) {
        _updateTask(task.copyWith(
          status: DownloadStatus.failed,
          error: e.toString(),
        ));
      }
    }
  }

  // ── Engine 4: Dart HTTP Client with Range-based Resumption ─────────────────

  /// [attempt] counts the tries in a row that brought nothing new: a long
  /// download over a poor connection may drop many more times than that.
  Future<void> _executeHttpDownload(
    DownloadTask task,
    int run, {
    int attempt = 1,
  }) async {
    final urlStr = task.rawUrl;
    if (urlStr == null || urlStr.isEmpty) {
      _updateTask(task.copyWith(status: DownloadStatus.failed, error: 'Empty download URL'));
      return;
    }

    final partFile = File('${task.targetFilePath}.part');
    var hadBytes = 0;
    var received = 0;
    var total = task.totalBytes;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25);
    _httpClients[task.id] = client;

    try {
      if (!await partFile.parent.exists()) {
        await partFile.parent.create(recursive: true);
      }
      if (await partFile.exists()) hadBytes = await partFile.length();
      received = hadBytes;

      // Whole already, only not finalized yet.
      if (total > 0 && hadBytes == total) {
        if (_isCurrent(task.id, run)) await _finalizeDownloadedFile(task, partFile);
        return;
      }

      final request = await client.getUrl(Uri.parse(urlStr));
      if (!_isCurrent(task.id, run)) return;

      task.headers?.forEach((k, v) => request.headers.set(k, v));
      if (task.headers == null || !task.headers!.containsKey('User-Agent')) {
        request.headers.set(
          'User-Agent',
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        );
      }
      if (hadBytes > 0) request.headers.set('Range', 'bytes=$hadBytes-');

      final response = await request.close();
      final isPartial = response.statusCode == HttpStatus.partialContent;
      final range = RegExp(r'^bytes (?:(\d+)-\d+|\*)/(\d+)$').firstMatch(
        response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
      );
      final from = int.tryParse(range?[1] ?? '');
      final whole = int.tryParse(range?[2] ?? '');

      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          hadBytes > 0) {
        if (whole == hadBytes) {
          if (_isCurrent(task.id, run)) await _finalizeDownloadedFile(task, partFile);
          return;
        }
        await _startOver(partFile);
        throw const HttpException('what was downloaded is of another file');
      }
      if (!isPartial && response.statusCode != HttpStatus.ok) {
        throw Exception('Server returned HTTP ${response.statusCode}: ${response.reasonPhrase}');
      }
      // A link that now leads to a file of another size, or to another place
      // in it, must not be added to what is there.
      if (isPartial &&
          hadBytes > 0 &&
          ((from != null && from != hadBytes) ||
              (whole != null && task.totalBytes > 0 && whole != task.totalBytes))) {
        await _startOver(partFile);
        throw const HttpException('the file is not the same any more');
      }

      final length = max(0, response.contentLength);
      if (isPartial) {
        total = whole ?? (length > 0 ? hadBytes + length : 0);
      } else {
        received = 0; // No ranges here: from the beginning.
        total = length;
      }

      final hasSpace = await StorageSpaceHelper.hasEnoughSpace(
        partFile.parent.path,
        total > 0 ? total - received : 1024 * 1024 * 500,
      );
      if (!hasSpace) {
        throw Exception('Insufficient free disk space on target partition');
      }
      if (!_isCurrent(task.id, run)) return;

      final sink = partFile.openWrite(
        mode: isPartial ? FileMode.append : FileMode.write,
      );
      _httpFileSinks[task.id] = sink;
      try {
        await _receive(response, sink, task, run, received, total,
            (bytes) => received = bytes);
        await sink.close();
      } catch (_) {
        // Closing it again may fail too, and would hide what went wrong.
        await sink.close().catchError((Object _) {});
        rethrow;
      } finally {
        if (_httpFileSinks[task.id] == sink) _httpFileSinks.remove(task.id);
      }
      if (!_isCurrent(task.id, run)) return;
      if (total > 0 && received != total) {
        throw HttpException('closed at $received of $total bytes');
      }
      await _finalizeDownloadedFile(
        task.copyWith(receivedBytes: received, totalBytes: received),
        partFile,
      );
    } catch (e) {
      if (!_isCurrent(task.id, run)) return;
      // What is on disk, not what came: on a full one they are not the same.
      received = await partFile.exists() ? await partFile.length() : 0;
      if (!_isCurrent(task.id, run)) return;
      final failed = received > hadBytes ? 1 : attempt;
      // Never finalized from here: what is missing would only show halfway
      // through the film.
      if (failed >= _maxAttempts) {
        _updateTask(task.copyWith(
          status: DownloadStatus.failed,
          receivedBytes: received,
          totalBytes: total,
          error: e.toString(),
          speedBytesPerSec: 0.0,
        ));
        return;
      }
      debugPrint('[DownloadService] ${e.runtimeType}, trying again ($failed)');
      final next = task.copyWith(
        status: DownloadStatus.downloading,
        receivedBytes: received,
        totalBytes: total,
        error: 'Reconnecting (attempt $failed)...',
        speedBytesPerSec: 0.0,
      );
      _updateTask(next);
      await Future<void>.delayed(retryUnit * failed);
      if (!_isCurrent(task.id, run)) return;
      await _executeHttpDownload(next, run, attempt: failed + 1);
    } finally {
      if (_httpClients[task.id] == client) _httpClients.remove(task.id);
      client.close(force: true);
    }
  }

  static Future<void> _startOver(File partFile) async {
    if (await partFile.exists()) await partFile.delete();
  }

  /// Writes [response] to [sink] until it ends, fails or is paused.
  Future<void> _receive(
    HttpClientResponse response,
    IOSink sink,
    DownloadTask task,
    int run,
    int already,
    int total,
    void Function(int bytes) onReceived,
  ) async {
    var received = already;
    var sinceLast = 0;
    var last = DateTime.now();
    await sink.addStream(response.takeWhile((_) => _isCurrent(task.id, run)).map((chunk) {
      received += chunk.length;
      sinceLast += chunk.length;
      onReceived(received);

      final now = DateTime.now();
      final elapsed = now.difference(last).inMilliseconds;
      if (elapsed >= 1000) {
        final speed = sinceLast / (elapsed / 1000.0);
        sinceLast = 0;
        last = now;
        _updateTask(task.copyWith(
          status: DownloadStatus.downloading,
          receivedBytes: received,
          totalBytes: total > 0 ? total : received,
          speedBytesPerSec: speed,
          etaSeconds: speed > 0 && total > received
              ? ((total - received) / speed).ceil()
              : null,
        ));
      }
      return chunk;
    }));
  }

  Future<void> _finalizeDownloadedFile(DownloadTask task, File partFile) async {
    final run = _runs[task.id];
    try {
      // Small delay on Windows to ensure OS releases any file handles
      await Future.delayed(const Duration(milliseconds: 200));
      // Canceled or paused meanwhile.
      if (_runs[task.id] != run) return;

      final finalFile = File(task.targetFilePath);
      if (await finalFile.exists()) {
        try {
          await finalFile.delete();
        } catch (_) {
          // A stale target that will not delete is about to be overwritten by
          // the rename below, which reports its own failure.
        }
      }

      // Try atomic rename first, fallback to copy + delete if locked or cross-device
      try {
        await partFile.rename(task.targetFilePath);
      } catch (e) {
        debugPrint('[DownloadService] Rename failed, using fallback copy: $e');
        await partFile.copy(task.targetFilePath);
        try {
          await partFile.delete();
        } catch (_) {
          // The copy above already succeeded, so the .part file is a leftover
          // rather than data.
        }
      }

      final completedBytes = await File(task.targetFilePath).length();

      _updateTask(task.copyWith(
        status: DownloadStatus.completed,
        receivedBytes: completedBytes,
        totalBytes: completedBytes,
        speedBytesPerSec: 0.0,
        etaSeconds: 0,
        completedAt: DateTime.now(),
        error: null,
      ));
    } catch (e) {
      debugPrint('[DownloadService] Error finalizing downloaded file: $e');
      _updateTask(task.copyWith(
        status: DownloadStatus.failed,
        error: 'Failed to save final file: $e',
      ));
    }
  }

  /// Ends the transfer of [taskId], and waits until its file is let go.
  Future<void> _cleanupHttpTask(String taskId) async {
    // The whole connection: one that has stalled would not notice a pause.
    _httpClients.remove(taskId)?.close(force: true);
    try {
      await _httpFileSinks.remove(taskId)?.done;
    } catch (_) {
      // Cut short on purpose.
    }
  }

  // ── Public API: Pause, Resume, Cancel, Delete ──────────────────────────────

  /// Pauses an active download.
  Future<void> pauseDownload(String taskId) async {
    _startRun(taskId);
    final task = tasksNotifier.value.where((t) => t.id == taskId).firstOrNull;
    if (task == null) return;

    await _cleanupHttpTask(taskId);

    _updateTask(task.copyWith(
      status: DownloadStatus.paused,
      speedBytesPerSec: 0.0,
      etaSeconds: null,
    ));
  }

  /// Resumes or retries a paused/failed download.
  Future<void> resumeDownload(String taskId) async {
    final task = tasksNotifier.value.where((t) => t.id == taskId).firstOrNull;
    if (task == null) return;

    _updateTask(task.copyWith(
      status: DownloadStatus.queued,
      error: null,
    ));
    _executeDownload(task);
  }

  /// Cancels an active download and cleans up temporary .part files.
  Future<void> cancelDownload(String taskId) async {
    final task = tasksNotifier.value.where((t) => t.id == taskId).firstOrNull;
    if (task == null) return;

    await pauseDownload(taskId);

    if (task.sourceType == DownloadSourceType.p2p && task.infoHash != null) {
      try {
        await TorrentStreamService().removeTorrent(task.infoHash!);
      } catch (_) {
        // The torrent may already be gone from the engine; the task is being
        // removed either way.
      }
    }
    await _deletePartials(task.targetFilePath);

    _updateTask(task.copyWith(status: DownloadStatus.canceled));
  }

  /// Deletes a download task and its associated local file from disk.
  Future<void> deleteDownload(String taskId) async {
    final task = tasksNotifier.value.where((t) => t.id == taskId).firstOrNull;
    if (task == null) return;

    await cancelDownload(taskId);

    final targetFile = File(task.targetFilePath);
    if (await targetFile.exists()) {
      try {
        await targetFile.delete();
      } catch (_) {
        // The user asked to delete this download. A file locked by another
        // process stays, and the task is removed from the list regardless.
      }
    }

    final current = List<DownloadTask>.from(tasksNotifier.value)..removeWhere((t) => t.id == taskId);
    tasksNotifier.value = current;
    await _persistTasks();
    _updateWakelockState();
  }
}

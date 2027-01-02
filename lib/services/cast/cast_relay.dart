import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'cast_models.dart';
import 'cast_service.dart';
import 'cast_subtitles.dart';
import 'media_type.dart';
import 'mkv_hls.dart';
import 'mp4_names.dart';

/// Serves what is playing to other devices of the home network.
///
/// A receiver opens the video by itself, and there is much it cannot open: a
/// torrent or a download lives on this device, some sources want headers it
/// has no way to send, and many televisions do not do HTTPS. Here it finds
/// all of them at a plain address of this device.
///
/// Every address starts with a random key that only the receiver is told, and
/// only what was shared is served. It runs while something is being cast.
class CastRelay {
  CastRelay._();
  static final CastRelay instance = CastRelay._();

  /// A live playlist names new pieces for as long as it plays, so the ones
  /// asked for longest ago are let go. A long film has some thousands.
  static const _maxSources = 20000;

  HttpServer? _server;
  String _key = '';
  int _nextId = 0;
  final LinkedHashMap<String, _Source> _sources = LinkedHashMap();
  final Map<Object, String> _ids = {};
  final Map<String, MkvHls> _converted = {};

  /// Subtitles of what is being converted, by the same key.
  final Map<String, CastSubtitles> _subtitles = {};

  /// What is being converted, which is the only kind whose sound and subtitles
  /// can be changed: anything else is given as it is.
  MkvHls? get converted => _converted.values.lastOrNull;
  HttpClient? _http;

  /// When the receiver last asked for something, and what it got: the only
  /// way to tell a slow source from a screen that never came for the film.
  DateTime? _lastAsked;
  final List<String> _given = [];

  /// Whether the receiver has asked for something within [time].
  bool wasAskedWithin(Duration time) =>
      _lastAsked != null && DateTime.now().difference(_lastAsked!) < time;

  /// The last things given out, for whoever is asked why a film did not
  /// start. Without any address.
  String get report => _given.isEmpty ? 'nothing asked' : _given.join(', ');

  void _note(String what, int status, Stopwatch time, [int? bytes]) {
    final size = bytes == null || bytes < 0
        ? ''
        : bytes < 1 << 20
            ? ' ${bytes >> 10}KB'
            : ' ${bytes >> 20}MB';
    _given.add(
        '$what $status$size ${(time.elapsedMilliseconds / 1000).toStringAsFixed(1)}s');
    if (_given.length > 6) _given.removeAt(0);
    debugPrint('[CastRelay] ${_given.last}');
  }

  /// Whether a receiver depends on this device to go on.
  bool get isServing => _server != null;

  HttpClient get _client => _http ??= HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 20);

  /// Whether a receiver could not open [media] by itself.
  static bool isNeeded(CastMedia media, {bool allowHttps = true}) {
    if (!CastService.canCastUrl(media.url)) return true;
    if (!allowHttps && media.url.startsWith('https')) return true;
    // Sent by habit, and nobody insists on them.
    const optional = {'user-agent', 'accept', 'connection', 'accept-encoding'};
    return media.headers.keys.any((k) => !optional.contains(k.toLowerCase()));
  }

  /// The type of [media], looking inside it before trusting its name.
  Future<String> typeOf(CastMedia media) async {
    try {
      final head = await _read(_Source.of(media), 0, 512)
          .timeout(const Duration(seconds: 20));
      final type = mediaTypeOf(head);
      if (type != null) return type;
    } catch (e) {
      debugPrint('[CastRelay] type not read (${e.runtimeType})');
    }
    return CastService.contentTypeFor(media.url);
  }

  /// An address for [media] that a receiver can open. [localAddress] is this
  /// device's, as the receiver sees it; without one the Wi-Fi's is used.
  Future<Uri> share(
    CastMedia media,
    String type, {
    InternetAddress? localAddress,
  }) async {
    final source = _Source.of(media, type: type);
    return _uri(await _host(localAddress), _add(source));
  }

  /// Whether Apple's players take [type], some of them after a conversion.
  static bool isForApple(String type) => const {
        'video/x-matroska',
        'video/mp4',
        'application/x-mpegurl',
      }.contains(type);

  /// An address for [media] that Apple's players can open.
  Future<String> shareForApple(
    CastMedia media,
    String type, {
    InternetAddress? localAddress,
  }) async {
    if (type == 'video/x-matroska') {
      return '${await shareAsHls(media, localAddress: localAddress)}';
    }
    final changes = type == 'video/mp4'
        ? await _changesForApple(media)
        : const <int, int>{};
    if (!isNeeded(media) &&
        changes.isEmpty &&
        saysItsType(Uri.parse(media.url), type)) {
      return media.url;
    }
    final source = _Source.of(media, type: type, changes: changes);
    return '${_uri(await _host(localAddress), _add(source))}';
  }

  /// Whether an address ends the way a file of [type] does. Apple's players go
  /// by that or by what the server calls it, and do not look inside: storage
  /// services call everything a download, and then it is refused.
  @visibleForTesting
  static bool saysItsType(Uri address, String type) {
    final path = address.path.toLowerCase();
    return switch (type) {
      'video/mp4' => const ['.mp4', '.m4v', '.mov'],
      'application/x-mpegurl' => const ['.m3u8'],
      _ => const <String>[],
    }
        .any(path.endsWith);
  }

  Future<Map<int, int>> _changesForApple(CastMedia media) async {
    final source = _Source.of(media);
    try {
      return await Mp4Names.changes((start, end) => _read(source, start, end))
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      // It may play as it is.
      debugPrint('[CastRelay] index not read (${e.runtimeType})');
      return const {};
    }
  }

  /// An address where a Matroska [media] is an HLS stream, which is the way
  /// Apple's players take it. Throws [CastUnsupported] when what is inside is
  /// not for them either.
  Future<Uri> shareAsHls(
    CastMedia media, {
    InternetAddress? localAddress,
  }) async {
    final source = _Source.of(media);
    final converted = await MkvHls.open(
      (start, end) => _read(source, start, end),
      audioTrack: media.audioTrack,
      audioDelay: media.audioDelay,
    );
    final host = await _host(localAddress);
    // Only one is watched at a time.
    _dropConverted();
    final id = 'c${_nextId++}';
    _converted[id] = converted;
    final subtitles = media.subtitles;
    if (subtitles == null) return _uri(host, '$id/index.m3u8');
    _subtitles[id] = subtitles;
    return _uri(host, '$id/master.m3u8');
  }

  void _dropConverted() {
    for (final converted in _converted.values) {
      converted.close();
    }
    _converted.clear();
    _subtitles.clear();
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    _sources.clear();
    _ids.clear();
    _dropConverted();
    _lastAsked = null;
    _given.clear();
    _http?.close(force: true);
    _http = null;
    await server?.close(force: true);
  }

  // ── Addresses ─────────────────────────────────────────────────────────

  Future<String> _host(InternetAddress? local) async {
    if (_server == null) {
      final random = Random.secure();
      _key = [
        for (var i = 0; i < 16; i++)
          random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join();
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server = server;
      server.listen((request) => unawaited(_answer(request)));
    }
    return (local ?? await lanAddress()).address;
  }

  Uri _uri(String host, String path) =>
      Uri.parse('http://$host:${_server!.port}/$_key/$path');

  /// This device's address on the home network.
  static Future<InternetAddress> lanAddress() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final found = [
      for (final i in interfaces)
        for (final a in i.addresses) (name: i.name, address: a),
    ];
    final best = pickLan([
      for (final f in found) (name: f.name, address: f.address.address),
    ]);
    if (best == null) throw const SocketException('not on a home network');
    return found.firstWhere((f) => f.address.address == best).address;
  }

  /// The home network's among [addresses]: Wi-Fi or cable, never the mobile
  /// connection or a VPN.
  @visibleForTesting
  static String? pickLan(List<({String name, String address})> addresses) {
    bool isPrivate(String a) =>
        a.startsWith('192.168.') ||
        a.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(a);
    final home = addresses.where((a) => isPrivate(a.address)).toList();
    final usual = RegExp(r'^(en|wl|eth|wi-?fi|ethernet)', caseSensitive: false);
    return (home.where((a) => usual.hasMatch(a.name)).firstOrNull ??
            home
                .where((a) => !RegExp(r'^(utun|tun|ppp|ipsec|pdp|rmnet)')
                    .hasMatch(a.name))
                .firstOrNull)
        ?.address;
  }

  String _add(_Source source) {
    final known = _ids[source.identity];
    if (known != null) {
      _touch(known);
      return known;
    }
    final id = '${_nextId++}${_extensions[source.type] ?? ''}';
    _sources[id] = source;
    _ids[source.identity] = id;
    if (_sources.length > _maxSources) {
      _ids.remove(_sources.remove(_sources.keys.first)!.identity);
    }
    return id;
  }

  /// Marks [id] as in use, and gives what it stands for.
  _Source? _touch(String id) {
    final source = _sources.remove(id);
    if (source != null) _sources[id] = source;
    return source;
  }

  /// Some televisions go by the name and not by the type.
  static const _extensions = {
    'video/mp4': '.mp4',
    'video/x-matroska': '.mkv',
    'video/webm': '.webm',
    'video/x-msvideo': '.avi',
    'video/mp2t': '.ts',
    'application/x-mpegurl': '.m3u8',
    'application/dash+xml': '.mpd',
  };

  // ── Answering ─────────────────────────────────────────────────────────

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers
        ..set('Access-Control-Allow-Origin', '*')
        ..set('Access-Control-Allow-Headers', 'Range, Content-Type')
        ..set('Access-Control-Expose-Headers',
            'Content-Length, Content-Range, Accept-Ranges');
      final path = request.uri.pathSegments;
      final source = path.length == 2 && path[0] == _key
          ? _touch(path[1])
          : null;
      final converted =
          path.length == 3 && path[0] == _key ? _converted[path[1]] : null;
      if (source != null || converted != null) _lastAsked = DateTime.now();
      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
      } else if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
      } else if (converted != null) {
        await _answerConverted(
            request, converted, path[2], _subtitles[path[1]]);
      } else if (source == null) {
        response.statusCode = HttpStatus.notFound;
      } else if (source.file != null) {
        await _answerFile(request, source);
      } else {
        await _answerRemote(request, source);
      }
    } catch (e) {
      // Usually the receiver hanging up to ask for another part.
      debugPrint('[CastRelay] ${e.runtimeType} while answering');
      try {
        response.statusCode = HttpStatus.badGateway;
      } catch (_) {
        // The answer had already started.
      }
    }
    try {
      await response.close();
    } catch (_) {
      // Nobody is there any more.
    }
  }

  static void _describe(HttpResponse response, String type) {
    response.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set('transferMode.dlna.org', 'Streaming')
      ..set('contentFeatures.dlna.org', dlnaFeatures);
  }

  /// "Can be sought in, and is streamed", as DLNA writes it.
  static const dlnaFeatures = 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;'
      'DLNA.ORG_FLAGS=01700000000000000000000000000000';

  Future<void> _answerFile(HttpRequest request, _Source source) async {
    final response = request.response;
    final size = await source.file!.length();
    _describe(response, source.type);
    final range = parseRange(
      request.headers.value(HttpHeaders.rangeHeader),
      size,
    );
    if (range != null) {
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${range.start}-${range.end - 1}/$size',
        );
    }
    final start = range?.start ?? 0;
    final end = range?.end ?? size;
    response.contentLength = end - start;
    if (request.method == 'GET') {
      await response.addStream(
        _changed(source.file!.openRead(start, end), start, source.changes),
      );
    }
  }

  /// The part of [size] bytes a Range header asks for, or null for all of it.
  @visibleForTesting
  static ({int start, int end})? parseRange(String? header, int size) {
    final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header ?? '');
    if (match == null) return null;
    final from = int.tryParse(match[1]!);
    final to = int.tryParse(match[2]!);
    if (from == null && to == null) return null;
    // "-500" is the last 500 bytes.
    final start = from ?? max(0, size - to!);
    final end = from == null || to == null ? size : min(size, to + 1);
    return start < end ? (start: start, end: end) : null;
  }

  Future<HttpClientResponse> _open(_Source source, {String? range}) async {
    final request = await _client.getUrl(source.uri!);
    const own = {'host', 'connection', 'range', 'accept-encoding'};
    source.headers.forEach((name, value) {
      if (!own.contains(name.toLowerCase())) request.headers.set(name, value);
    });
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    return request.close();
  }

  Future<void> _answerRemote(HttpRequest request, _Source source) async {
    final response = request.response;
    final time = Stopwatch()..start();
    // A playlist is always read whole: its addresses are changed, and a part of
    // the original is no part of what comes out.
    final isList = source.type == 'application/x-mpegurl';
    final remote = await _open(
      source,
      range: isList ? null : request.headers.value(HttpHeaders.rangeHeader),
    );
    _describe(response, source.type);
    if (isList && remote.statusCode == 200) {
      final text = utf8.decode(await _collect(remote), allowMalformed: true);
      // Each hop may be relative to the one before it.
      final base = remote.redirects.fold(
        source.uri!,
        (from, hop) => from.resolveUri(hop.location),
      );
      final body = utf8.encode(_rewrite(text, base, source.headers));
      _giveBytes(request, body);
      _note('list', response.statusCode, time, body.length);
      return;
    }
    _note('video', remote.statusCode, time, remote.contentLength);
    response
      ..statusCode = remote.statusCode
      ..contentLength = remote.contentLength;
    final range = remote.headers.value(HttpHeaders.contentRangeHeader);
    if (range != null) {
      response.headers.set(HttpHeaders.contentRangeHeader, range);
    }
    if (request.method == 'GET') {
      // Without a range in the answer, it is the whole from the beginning.
      final start = int.tryParse(
            RegExp(r'^bytes (\d+)-').firstMatch(range ?? '')?.group(1) ?? '',
          ) ??
          0;
      await response.addStream(_changed(remote, start, source.changes));
    } else {
      // Not every server takes a HEAD, so it was a GET whose body is dropped.
      unawaited(remote.listen(null).cancel());
    }
  }

  /// [stream], which starts at [at] in the file, with [changes] made to it.
  static Stream<List<int>> _changed(
    Stream<List<int>> stream,
    int at,
    Map<int, int> changes,
  ) {
    if (changes.isEmpty) return stream;
    return stream.map((chunk) {
      final given = Mp4Names.apply(chunk, at, changes);
      at += chunk.length;
      return given;
    });
  }

  /// A playlist with every address in it replaced by one of this relay, so
  /// the pieces are asked for with the same headers as the playlist.
  String _rewrite(String playlist, Uri base, Map<String, String> headers) {
    String relayed(String address) {
      final uri = base.resolve(address.trim());
      if (!uri.isScheme('http') && !uri.isScheme('https')) return address;
      final isPlaylist = uri.path.toLowerCase().endsWith('.m3u8');
      return _add(_Source(
        uri: uri,
        headers: headers,
        type: isPlaylist
            ? 'application/x-mpegurl'
            : CastService.contentTypeFor(uri.toString()),
      ));
    }

    var nextIsPlaylist = false;
    return const LineSplitter().convert(playlist).map((line) {
      if (line.startsWith('#')) {
        nextIsPlaylist = line.startsWith('#EXT-X-STREAM-INF');
        return line.replaceAllMapped(
          RegExp('URI="([^"]+)"'),
          (m) => 'URI="${relayed(m[1]!)}"',
        );
      }
      if (line.trim().isEmpty) return line;
      if (!nextIsPlaylist) return relayed(line);
      nextIsPlaylist = false;
      return _add(_Source(
        uri: base.resolve(line.trim()),
        headers: headers,
        type: 'application/x-mpegurl',
      ));
    }).join('\n');
  }

  Future<void> _answerConverted(
    HttpRequest request,
    MkvHls converted,
    String name,
    CastSubtitles? subtitles,
  ) async {
    final response = request.response;
    final time = Stopwatch()..start();
    final (type, body) = switch (name) {
      'index.m3u8' => (
          'application/vnd.apple.mpegurl',
          utf8.encode(converted.playlist),
        ),
      'master.m3u8' when subtitles != null => (
          'application/vnd.apple.mpegurl',
          utf8.encode(CastSubtitles.master('index.m3u8', 'subs.m3u8')),
        ),
      'subs.m3u8' when subtitles != null => (
          'application/vnd.apple.mpegurl',
          utf8.encode(subtitles.playlist(converted.duration)),
        ),
      _ when subtitles != null && name.endsWith('.vtt') => (
          'text/vtt',
          utf8.encode(subtitles.piece(
            int.parse(name.replaceAll(RegExp(r'\D'), '')),
          )),
        ),
      'init.mp4' => ('video/mp4', converted.initSegment),
      _ => (
          'video/mp4',
          await converted.segment(
            int.parse(RegExp(r'^(\d+)\.m4s$').firstMatch(name)![1]!),
          ),
        ),
    };
    response.headers.set(HttpHeaders.contentTypeHeader, type);
    _giveBytes(request, body);
    _note(name, response.statusCode, time, body.length);
  }

  /// Gives [body], or the part of it that was asked for. An Apple TV asks for
  /// the first two bytes of anything before the rest, and takes the whole as
  /// an answer to that for a server it cannot play from.
  static void _giveBytes(HttpRequest request, Uint8List body) {
    final response = request.response;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    final range = parseRange(
      request.headers.value(HttpHeaders.rangeHeader),
      body.length,
    );
    if (range != null) {
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${range.start}-${range.end - 1}/${body.length}',
        );
    }
    final part = range == null
        ? body
        : Uint8List.sublistView(body, range.start, range.end);
    response.contentLength = part.length;
    if (request.method == 'GET') response.add(part);
  }

  // ── Reading a source ──────────────────────────────────────────────────

  static Future<Uint8List> _collect(Stream<List<int>> stream) async {
    final bytes = BytesBuilder(copy: false);
    await stream.forEach(bytes.add);
    return bytes.takeBytes();
  }

  /// Bytes [start] to [end] of [source], fewer at its end. A source that is
  /// busy for a moment is asked again: these services allow few connections at
  /// once, and the player here has just let go of its own.
  Future<Uint8List> _read(_Source source, int start, int end) async {
    for (var attempt = 1;; attempt++) {
      try {
        return await _readOnce(source, start, end);
      } on IOException {
        if (attempt == 3 || _server == null) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
  }

  Future<Uint8List> _readOnce(_Source source, int start, int end) async {
    final file = source.file;
    if (file != null) return _collect(file.openRead(start, end));
    final remote = await _open(source, range: 'bytes=$start-${end - 1}');
    if (remote.statusCode == HttpStatus.partialContent) return _collect(remote);
    if (remote.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      unawaited(remote.drain<void>());
      return Uint8List(0);
    }
    if (remote.statusCode != 200 || start > 0) {
      unawaited(remote.listen(null).cancel());
      throw HttpException('answered ${remote.statusCode}');
    }
    // It ignored the range and is sending everything.
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in remote) {
      bytes.add(chunk);
      if (bytes.length >= end) break;
    }
    final all = bytes.takeBytes();
    return all.length > end ? all.sublist(0, end) : all;
  }
}

class _Source {
  final Uri? uri;
  final File? file;
  final Map<String, String> headers;
  final String type;

  /// Bytes given in place of the file's own, by where they are in it.
  final Map<int, int> changes;

  const _Source({
    this.uri,
    this.file,
    this.headers = const {},
    required this.type,
    this.changes = const {},
  });

  factory _Source.of(
    CastMedia media, {
    String type = '',
    Map<int, int> changes = const {},
  }) {
    final file = media.file;
    return _Source(
      uri: file == null ? Uri.parse(media.url) : null,
      file: file,
      headers: media.headers,
      type: type,
      changes: changes,
    );
  }

  Object get identity => (uri, file?.path, type, changes.isEmpty);
}

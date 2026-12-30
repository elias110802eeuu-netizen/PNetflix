import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cast_models.dart';
import 'cast_relay.dart';

/// Televisions and players that speak DLNA: nearly every smart TV without
/// Google's or Apple's own system, and many with them.
class DlnaReceiver implements CastReceiver {
  @override
  final String id;
  @override
  final String name;
  final Uri transport;
  final Uri? volume;

  const DlnaReceiver({
    required this.id,
    required this.name,
    required this.transport,
    this.volume,
  });

  @override
  CastKind get kind => CastKind.dlna;

  /// The receiver described by [xml], or null for something that shows no
  /// video. [location] is where the description was found.
  static DlnaReceiver? parse(String xml, Uri location) {
    String? tag(String name, String text) => RegExp(
          '<(?:\\w+:)?$name(?:\\s[^>]*)?>([^<]*)</(?:\\w+:)?$name>',
          caseSensitive: false,
        ).firstMatch(text)?[1]?.trim();
    final urlBase = tag('URLBase', xml);
    final base = urlBase == null || urlBase.isEmpty
        ? location
        : location.resolve(_plain(urlBase));
    Uri? control(String service) {
      for (final m in RegExp(
        r'<(?:\w+:)?service>(.*?)</(?:\w+:)?service>',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(xml)) {
        if (!(tag('serviceType', m[1]!) ?? '').contains(':$service:')) continue;
        final path = tag('controlURL', m[1]!);
        if (path == null || path.isEmpty) return null;
        final uri = base.resolve(_plain(path));
        // It answers for itself and for nobody else.
        return uri.host == location.host ? uri : null;
      }
      return null;
    }

    final transport = control('AVTransport');
    if (transport == null) return null;
    final name = _plain(tag('friendlyName', xml) ?? '');
    return DlnaReceiver(
      id: tag('UDN', xml) ?? location.toString(),
      name: name.isEmpty ? location.host : name,
      transport: transport,
      volume: control('RenderingControl'),
    );
  }

  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    final relay = CastRelay.instance;
    final type = await relay.typeOf(media);
    var url = media.url;
    // Few televisions open an HTTPS address.
    if (CastRelay.isNeeded(media, allowHttps: false)) {
      // The side of this device that the television can see.
      final socket = await Socket.connect(
        transport.host,
        transport.port,
        timeout: const Duration(seconds: 5),
      );
      final local = socket.address;
      socket.destroy();
      url = '${await relay.share(media, type, localAddress: local)}';
    }
    final session = _DlnaSession(this);
    try {
      await session._start(url, type, media);
    } catch (_) {
      session._timer?.cancel();
      rethrow;
    }
    return session;
  }
}

class _DlnaSession extends CastSession {
  final DlnaReceiver receiver;
  Timer? _timer;
  bool _isAsking = false;
  int _silences = 0;

  _DlnaSession(this.receiver);

  @override
  String get receiverName => receiver.name;
  @override
  bool get hasVolume => receiver.volume != null;

  static const _transport = 'urn:schemas-upnp-org:service:AVTransport:1';
  static const _rendering = 'urn:schemas-upnp-org:service:RenderingControl:1';

  Future<String> _do(String action, [Map<String, String> args = const {}]) =>
      soap(receiver.transport, _transport, action, args);

  Future<void> _start(String url, String type, CastMedia media) async {
    // Some refuse a new film over one still playing.
    await _do('Stop').then((_) {}, onError: (Object _) {});
    try {
      await _do('SetAVTransportURI', {
        'CurrentURI': url,
        'CurrentURIMetaData': describe(url, type, media.title),
      });
    } on HttpException {
      // And some refuse the description, but not the film.
      await _do('SetAVTransportURI', {
        'CurrentURI': url,
        'CurrentURIMetaData': '',
      });
    }
    await _do('Play', {'Speed': '1'});
    var hasTried = false;
    for (var i = 0;; i++) {
      final state = await _state();
      if (state == 'PLAYING') break;
      hasTried = hasTried || state == 'TRANSITIONING';
      // It looked at the film and gave up, or never moved.
      if (i > 60 || (hasTried && _isStopped(state)) || (i > 16 && !hasTried)) {
        throw CastUnsupported(type);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (media.start > Duration.zero) {
      try {
        await seek(media.start);
      } catch (e) {
        debugPrint('[DLNA] did not go to the position: $e');
      }
    }
    await _update();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _update());
  }

  static bool _isStopped(String state) =>
      state == 'STOPPED' || state == 'NO_MEDIA_PRESENT';

  Future<String> _state() async =>
      _tag(await _do('GetTransportInfo'), 'CurrentTransportState') ?? '';

  Future<void> _update() async {
    if (_isAsking || isEnded.value) return;
    _isAsking = true;
    try {
      final state = await _state();
      final place = await _do('GetPositionInfo');
      _silences = 0;
      if (_isStopped(state)) {
        _finish();
        return;
      }
      progress.value = CastProgress(
        position: parseTime(_tag(place, 'RelTime')) ?? progress.value.position,
        duration:
            parseTime(_tag(place, 'TrackDuration')) ?? progress.value.duration,
        isPlaying: state != 'PAUSED_PLAYBACK',
      );
    } catch (e) {
      // Busy televisions miss a question now and then.
      if (++_silences >= 10) _finish();
    } finally {
      _isAsking = false;
    }
  }

  void _finish() {
    _timer?.cancel();
    isEnded.value = true;
  }

  @override
  Future<void> play() => _do('Play', {'Speed': '1'});
  @override
  Future<void> pause() => _do('Pause');

  @override
  Future<void> seek(Duration position) =>
      _do('Seek', {'Unit': 'REL_TIME', 'Target': formatTime(position)});

  @override
  Future<void> changeVolume(double step) async {
    final control = receiver.volume;
    if (control == null) return;
    const channel = {'Channel': 'Master'};
    final now = int.tryParse(
      _tag(await soap(control, _rendering, 'GetVolume', channel),
              'CurrentVolume') ??
          '',
    );
    if (now == null) return;
    await soap(control, _rendering, 'SetVolume', {
      ...channel,
      'DesiredVolume': '${(now + step * 100).round().clamp(0, 100)}',
    });
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    await _do('Stop');
  }

  // ── The protocol ──────────────────────────────────────────────────────

  static Future<String> soap(
    Uri control,
    String service,
    String action,
    Map<String, String> args,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(control);
      final body = utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="$service">'
        '<InstanceID>0</InstanceID>'
        '${args.entries.map((a) => '<${a.key}>${_escaped(a.value)}</${a.key}>').join()}'
        '</u:$action></s:Body></s:Envelope>',
      );
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
        ..set('SOAPAction', '"$service#$action"', preserveHeaderCase: true);
      request
        ..contentLength = body.length
        ..add(body);
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      final answer = await utf8
          .decodeStream(response)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw HttpException(
          '$action: ${response.statusCode} ${_tag(answer, 'errorCode') ?? ''}',
        );
      }
      return answer;
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  static String describe(String url, String type, String title) =>
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="0" parentID="-1" restricted="1">'
      '<dc:title>${_escaped(title)}</dc:title>'
      '<upnp:class>object.item.videoItem.movie</upnp:class>'
      '<res protocolInfo="http-get:*:$type:${CastRelay.dlnaFeatures}">'
      '${_escaped(url)}</res></item></DIDL-Lite>';

  static String formatTime(Duration d) =>
      '${d.inHours.toString().padLeft(2, '0')}:'
      '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  static Duration? parseTime(String? text) {
    final m = RegExp(r'^(\d+):(\d+):(\d+)').firstMatch(text ?? '');
    return m == null
        ? null
        : Duration(
            hours: int.parse(m[1]!),
            minutes: int.parse(m[2]!),
            seconds: int.parse(m[3]!),
          );
  }

  static String? _tag(String xml, String name) =>
      RegExp('<(?:\\w+:)?$name(?:\\s[^>]*)?>([^<]*)<').firstMatch(xml)?[1];
}

String _escaped(String s) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(s);

String _plain(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

/// Finds [DlnaReceiver]s while it is running.
///
/// They are meant to be found by a question to the whole network at once. An
/// iPhone may not send those without a permit from Apple, and some routers
/// drop them, so every address of the home network is asked by itself too.
class DlnaDiscovery {
  final ValueNotifier<List<DlnaReceiver>> found = ValueNotifier(const []);

  RawDatagramSocket? _socket;
  bool _isRunning = false;
  final Set<String> _asked = {};
  HttpClient? _client;

  static const _targets = [
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'urn:schemas-upnp-org:service:AVTransport:1',
  ];

  /// Where two big makers keep the description, for those that do not answer
  /// when asked on their own.
  static const _usual = [(9197, '/dmr'), (52323, '/dmr.xml')];

  Future<void> start() async {
    if (_isRunning) return;
    _isRunning = true;
    _asked.clear();
    found.value = const [];
    _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final local = await CastRelay.lanAddress();
      if (!_isRunning) return;
      final socket = await RawDatagramSocket.bind(local, 0);
      if (!_isRunning) return socket.close();
      _socket = socket;
      socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          for (var d = socket.receive(); d != null; d = socket.receive()) {
            _heard(d);
          }
        },
        // One for every address with nobody there, and on iOS one for the
        // question to everybody. None of them ends the search.
        onError: (Object _) {},
      );
      final home = local.address.substring(0, local.address.lastIndexOf('.'));
      final everyone = [
        for (var i = 1; i < 255; i++)
          if ('$home.$i' != local.address) '$home.$i',
      ];
      unawaited(_tryUsual(everyone));
      for (var round = 0; _isRunning; round++) {
        for (final target in _targets) {
          _ask(socket, '239.255.255.250', target);
          for (final (i, host) in everyone.indexed) {
            if (!_isRunning) return;
            _ask(socket, host, target);
            // Not all in one breath, or the network drops some.
            if (i % 32 == 31) {
              await Future<void>.delayed(const Duration(milliseconds: 30));
            }
          }
        }
        await Future<void>.delayed(Duration(seconds: round < 2 ? 2 : 8));
      }
    } catch (e) {
      debugPrint('[DLNA] not searching: $e');
    }
  }

  void stop() {
    _isRunning = false;
    _socket?.close();
    _socket = null;
    _client?.close(force: true);
    _client = null;
  }

  static void _ask(RawDatagramSocket socket, String host, String target) {
    try {
      socket.send(
        ascii.encode(
          'M-SEARCH * HTTP/1.1\r\nHOST: $host:1900\r\n'
          'MAN: "ssdp:discover"\r\nMX: 2\r\nST: $target\r\n\r\n',
        ),
        InternetAddress(host),
        1900,
      );
    } catch (_) {
      // Nobody at that address.
    }
  }

  void _heard(Datagram d) {
    final text = latin1.decode(d.data);
    final location = RegExp(r'^location:\s*(\S+)', multiLine: true,
            caseSensitive: false)
        .firstMatch(text)?[1];
    final uri = location == null ? null : Uri.tryParse(location);
    // Whoever answers may only speak of itself.
    if (uri == null || uri.host != d.address.address) return;
    unawaited(_look(uri));
  }

  Future<void> _tryUsual(List<String> hosts) async {
    final places = [
      for (final (port, path) in _usual)
        for (final host in hosts) Uri.parse('http://$host:$port$path'),
    ];
    for (var i = 0; i < places.length && _isRunning; i += 48) {
      await Future.wait(places.skip(i).take(48).map(_look));
    }
  }

  Future<void> _look(Uri location) async {
    final client = _client;
    if (client == null || !_asked.add('$location')) return;
    try {
      final request = await client.getUrl(location);
      final response =
          await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final bytes = <int>[];
      await for (final part in response.timeout(const Duration(seconds: 5))) {
        bytes.addAll(part);
        if (bytes.length > 512 * 1024) return;
      }
      final receiver = DlnaReceiver.parse(
        utf8.decode(bytes, allowMalformed: true),
        location,
      );
      if (receiver == null || !_isRunning) return;
      if (found.value.any((r) => r.id == receiver.id)) return;
      found.value = [...found.value, receiver];
    } catch (_) {
      // Silent, or not there. It may be asked again.
      _asked.remove('$location');
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../home_network.dart';
import 'bplist.dart';
import 'hap.dart';

class AirPlayAnswer {
  final int status;
  final Uint8List body;
  const AirPlayAnswer(this.status, this.body);

  bool get isOk => status >= 200 && status < 300;
  Map<String, Object?> get plist =>
      decodeBplist(body) as Map<String, Object?>? ?? const {};
}

/// A message of either side, the same in HTTP and in RTSP.
class _Message {
  final String firstLine;
  final Map<String, String> headers;
  final Uint8List body;
  const _Message(this.firstLine, this.headers, this.body);

  /// The first one in [data] and how many bytes it took, or null when it has
  /// not all arrived.
  static (_Message, int)? parse(Uint8List data) {
    var end = -1;
    for (var i = 0; i + 3 < data.length; i++) {
      if (data[i] == 13 && data[i + 1] == 10 && data[i + 2] == 13 &&
          data[i + 3] == 10) {
        end = i;
        break;
      }
    }
    if (end < 0) return null;
    final lines = latin1.decode(data.sublist(0, end)).split('\r\n');
    final headers = {
      for (final line in lines.skip(1))
        if (line.contains(':'))
          line.substring(0, line.indexOf(':')).trim().toLowerCase():
              line.substring(line.indexOf(':') + 1).trim(),
    };
    final length = int.tryParse(headers['content-length'] ?? '') ?? 0;
    final start = end + 4;
    if (length < 0 || data.length < start + length) return null;
    return (
      _Message(lines.first, headers, data.sublist(start, start + length)),
      start + length,
    );
  }
}

/// One connection, in the clear until it is given a [HapCipher].
class _Wire {
  final Socket _socket;
  final void Function(_Message) onMessage;
  final void Function() onClosed;
  HapCipher? cipher;
  Uint8List _buffer = Uint8List(0);
  Future<void> _reading = Future.value(), _writing = Future.value();

  _Wire(this._socket, {required this.onMessage, required this.onClosed}) {
    _socket.listen(
      // One after another: decrypting takes time and the order matters.
      (data) => _reading = _reading.then((_) => _read(data)).catchError((Object e) {
        debugPrint('[AirPlay] unreadable answer (${e.runtimeType})');
        close();
      }),
      onError: (Object _) => onClosed(),
      onDone: onClosed,
      cancelOnError: true,
    );
  }

  Future<void> _read(Uint8List data) async {
    final plain = await cipher?.decrypt(data) ?? data;
    _buffer = Uint8List.fromList([..._buffer, ...plain]);
    while (true) {
      final next = _Message.parse(_buffer);
      if (next == null) return;
      _buffer = _buffer.sublist(next.$2);
      onMessage(next.$1);
    }
  }

  Future<void> send(String firstLine, Map<String, Object> headers,
      [Uint8List? body]) {
    final data = Uint8List.fromList([
      ...utf8.encode([
        firstLine,
        ...headers.entries.map((h) => '${h.key}: ${h.value}'),
        'Content-Length: ${body?.length ?? 0}',
        '',
        '',
      ].join('\r\n')),
      ...?body,
    ]);
    return _writing = _writing.then((_) async {
      _socket.add(await cipher?.encrypt(data) ?? data);
    });
  }

  void close() {
    _socket.destroy();
    onClosed();
  }
}

/// Speaks AirPlay to one receiver: pairs with it, and has it play an address.
///
/// The way a film is started is the one tvOS 26 takes and televisions with
/// AirPlay use too: it goes into the receiver's play queue, and orders and news
/// travel as messages. The older `/play` is accepted there and does nothing.
/// After pyatv's work (MIT license, Pierre Ståhl and contributors, pull
/// requests 2846 and 2941).
class AirPlayClient {
  static const _agent = 'AirPlay/870.14.1';

  final _Wire _wire;
  final InternetAddress address;

  /// This device's address as the receiver sees it.
  final InternetAddress localAddress;
  final Queue _waiting = Queue();
  final String _dacpId =
      [for (var i = 0; i < 8; i++) Random.secure().nextInt(256)]
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join()
          .toUpperCase();
  final int _activeRemote = Random.secure().nextInt(1 << 32);
  final int _session = Random.secure().nextInt(1 << 32);
  final String _sessionId = newUuid();
  int _sequence = 0;
  bool isClosed = false;

  Uint8List? _secret;
  _Wire? _events;
  RawDatagramSocket? _clock;
  Timer? _feedback;
  Object? _stream;
  final String _item = newUuid();
  int _messageId = 0;
  final Map<int, Completer<Map<String, Object?>>> _answers = {};

  /// News from the receiver about what it plays.
  void Function(Map<String, Object?> event)? onEvent;
  void Function()? onClosed;

  AirPlayClient._(this._wire, this.address, this.localAddress);

  static Future<AirPlayClient> connect(InternetAddress address, int port) async {
    final socket =
        await Socket.connect(address, port, timeout: const Duration(seconds: 6));
    socket.setOption(SocketOption.tcpNoDelay, true);
    final InternetAddress local;
    try {
      local = await HomeNetwork.towards(address);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
    late final AirPlayClient client;
    client = AirPlayClient._(
      _Wire(
        socket,
        onMessage: (m) => client._answered(m),
        onClosed: () => client._closed(),
      ),
      address,
      local,
    );
    return client;
  }

  // ── Asking and being answered ─────────────────────────────────────────

  void _answered(_Message message) {
    final status = int.tryParse(message.firstLine.split(' ').elementAtOrNull(1) ?? '');
    _waiting.next()?.complete(AirPlayAnswer(status ?? 0, message.body));
  }

  Future<AirPlayAnswer> _ask(
    String method,
    String target, {
    String protocol = 'HTTP/1.1',
    Map<String, Object> headers = const {},
    Uint8List? body,
  }) async {
    if (isClosed) throw const SocketException('AirPlay connection closed');
    final answer = Completer<AirPlayAnswer>();
    _waiting.add(answer);
    await _wire.send('$method $target $protocol', headers, body);
    return answer.future.timeout(const Duration(seconds: 20));
  }

  Future<Uint8List> _pairingStep(String path, Uint8List body) async {
    final answer = await _ask('POST', path, body: body, headers: {
      'User-Agent': _agent,
      'Connection': 'keep-alive',
      'X-Apple-HKP': 3,
      'Content-Type': 'application/octet-stream',
    });
    if (!answer.isOk) throw HapRefused(answer.status == 470 ? 2 : 1);
    return answer.body;
  }

  Future<AirPlayAnswer> _rtsp(
    String method, {
    String? target,
    String protocol = 'RTSP/1.0',
    Map<String, Object> headers = const {},
    Map<String, Object>? plist,
  }) =>
      _ask(
        method,
        target ?? 'rtsp://${localAddress.address}/$_session',
        protocol: protocol,
        headers: {
          'CSeq': _sequence++,
          'DACP-ID': _dacpId,
          'Active-Remote': _activeRemote,
          'Client-Instance': _dacpId,
          'User-Agent': _agent,
          if (plist != null)
            'Content-Type': 'application/x-apple-binary-plist',
          ...headers,
        },
        body: plist == null ? null : encodeBplist(plist),
      );

  // ── Who is who ────────────────────────────────────────────────────────

  Future<HapCredentials?> pair(
    Future<String?> Function() askCode, {
    required String deviceName,
  }) =>
      PairSetup.run(_pairingStep, askCode, deviceName: deviceName);

  Future<void> verify(HapCredentials known) async {
    final secret = _secret = await PairVerify.run(_pairingStep, known);
    _wire.cipher = HapCipher(
      await hapKey(secret, 'Control-Salt', 'Control-Write-Encryption-Key'),
      await hapKey(secret, 'Control-Salt', 'Control-Read-Encryption-Key'),
    );
  }

  // ── Playing ───────────────────────────────────────────────────────────

  /// Has [url] play from [start]. [isStreaming] is for HLS where the receiver
  /// tells it apart, which Apple's own do not.
  Future<void> play(
    String url, {
    required Duration start,
    required bool isStreaming,
    required String deviceName,
  }) async {
    final clock = _clock =
        await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    clock.listen((e) {
      if (e == RawSocketEvent.read) _tellTime(clock);
    }, onError: (Object _) {});
    final random = Random.secure();
    final mac = [
      // Marked as made up, and as one device's.
      (random.nextInt(256) & 0xfc) | 2,
      for (var i = 0; i < 5; i++) random.nextInt(256),
    ].map((b) => b.toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();

    final base = await _rtsp('SETUP', plist: {
      'deviceID': mac,
      'macAddress': mac,
      'sessionUUID': _sessionId,
      'sessionCorrelationUUID': newUuid(),
      'timingPort': clock.port,
      'timingProtocol': 'NTP',
      'isMultiSelectAirPlay': true,
      'groupContainsGroupLeader': false,
      'model': 'iPhone14,3',
      'name': deviceName,
      'osBuildVersion': '20F66',
      'osName': 'iPhone OS',
      'osVersion': '16.5',
      'senderSupportsRelay': false,
      'sourceVersion': '690.7.1',
      'statsCollectionEnabled': false,
    });
    _need(base, 'SETUP');
    await _openEvents(base.plist['eventPort'] as int? ?? 0);
    _feedback = Timer.periodic(const Duration(seconds: 2), (_) {
      _rtsp('POST', target: '/feedback').then((_) {}, onError: (Object _) {});
    });
    await _rtsp('GET', target: '/info');
    _need(await _rtsp('RECORD'), 'RECORD');

    final control = await _rtsp('SETUP', plist: {
      'streams': [
        {
          'type': 130,
          'controlType': 1,
          'channelID': '$mac-RCS-1',
          'clientUUID': newUuid(),
          // Which of the receiver's services this is for: playing videos.
          'clientTypeUUID': 'A6B27562-B43A-4F2D-B75F-82391E250194',
        },
      ],
    });
    _need(control, 'SETUP stream');
    final streams = control.plist['streams'] as List?;
    _stream = (streams?.firstOrNull as Map?)?['streamID'];
    if (_stream == null) throw const HttpException('no control stream');

    _need(
      await command({
        'type': 'insertPlayQueueItem',
        'item': {
          'uuid': _item,
          'mediaType': isStreaming ? 'streaming' : 'file',
          'Content-Location': url,
          'Start-Position-Seconds': start.inMilliseconds / 1000,
          // A live stream has no place to start from.
          if (!isStreaming || start > Duration.zero)
            'Start-Position': _time(start),
          if (isStreaming) ...{
            'timeToPausePlayback': _noTime,
            'timeToPauseBuffering': _noTime,
          },
        },
      }),
      'insert',
    );
    await command({
      'type': 'setProperty',
      'property': 'isInterestedInDateRange',
      'value': true,
      'item': {'uuid': _item},
    });
    // Stay on the last picture, as an iPhone does, and say it has ended.
    await command(
        {'type': 'setProperty', 'property': 'actionAtItemEnd', 'value': 1});
    _need(await setRate(1), 'rate');
  }

  static void _need(AirPlayAnswer answer, String step) {
    if (!answer.isOk) throw HttpException('$step: ${answer.status}');
  }

  static const _noTime = {'value': 0, 'timescale': 0, 'flags': 0, 'epoch': 0};

  static Map<String, Object> _time(Duration d) =>
      {'value': d.inMilliseconds, 'timescale': 1000, 'flags': 1, 'epoch': 0};

  Future<AirPlayAnswer> command(Map<String, Object> order) => _rtsp(
        'POST',
        target: '/command',
        protocol: 'HTTP/1.1',
        headers: {
          'X-Apple-ProtocolVersion': '1',
          'X-Apple-Session-ID': _sessionId,
          'X-Apple-StreamID': _stream!,
        },
        plist: {
          'params': {'data': encodeBplist(order)},
        },
      );

  Future<AirPlayAnswer> setRate(double rate) =>
      command({'type': 'setRate', 'rate': rate});

  Future<void> seek(Duration position) => command({
        'type': 'seek',
        'kind': 'request',
        'messageID': ++_messageId,
        'item': {'uuid': _item},
        'time': _time(position),
      });

  /// Where the film is. The answer comes back among the events.
  Future<Map<String, Object?>> playbackInfo() async {
    final id = ++_messageId;
    final answer = _answers[id] = Completer();
    try {
      await command({'type': 'playbackInfo', 'kind': 'request', 'messageID': id});
      return await answer.future.timeout(const Duration(seconds: 4));
    } finally {
      _answers.remove(id);
    }
  }

  // ── What the receiver says ────────────────────────────────────────────

  Future<void> _openEvents(int port) async {
    if (port == 0) return;
    Socket? socket;
    for (var i = 0; socket == null; i++) {
      try {
        socket = await Socket.connect(address, port,
            timeout: const Duration(seconds: 5));
      } on SocketException {
        // It opens the door a moment after saying which it is.
        if (i >= 4) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    late final _Wire events;
    // The names are from the receiver's side, that does the asking here.
    final cipher = HapCipher(
      await hapKey(_secret!, 'Events-Salt', 'Events-Read-Encryption-Key'),
      await hapKey(_secret!, 'Events-Salt', 'Events-Write-Encryption-Key'),
    );
    events = _Wire(
      socket,
      onMessage: (message) {
        if (!message.firstLine.startsWith('POST /command')) {
          debugPrint('[AirPlay] asked ${message.firstLine}');
        }
        final sequence = message.headers['cseq'];
        final server = message.headers['server'];
        unawaited(events.send('RTSP/1.0 200 OK', {
          'Audio-Latency': 0,
          if (server != null) 'Server': server,
          if (sequence != null) 'CSeq': sequence,
        }));
        _heard(message.body);
      },
      onClosed: () {},
    )..cipher = cipher;
    _events = events;
  }

  void _heard(Uint8List body) {
    var event = decodeBplist(body);
    if (event is Map && event['params'] is Map) {
      final data = (event['params'] as Map)['data'];
      if (data is Uint8List) event = decodeBplist(data);
    }
    if (event is! Map<String, Object?>) {
      debugPrint('[AirPlay] heard something else (${body.length} bytes)');
      return;
    }
    if (event['kind'] == 'response') {
      final waiting = _answers.remove(event['messageID']);
      if (waiting != null) {
        waiting.complete(event);
        return;
      }
    }
    onEvent?.call(event);
  }

  /// Receivers set their clock by the sender's.
  static void _tellTime(RawDatagramSocket socket) {
    final question = socket.receive();
    if (question == null || question.data.length < 32) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    final seconds = now ~/ 1000000 + 2208988800; // from 1900
    final fraction = ((now % 1000000) << 32) ~/ 1000000;
    final answer = ByteData(32)
      ..setUint8(0, question.data[0])
      ..setUint8(1, 0xd3)
      ..setUint16(2, 7);
    for (var i = 0; i < 8; i++) {
      answer.setUint8(8 + i, question.data[24 + i]);
    }
    for (final at in const [16, 24]) {
      answer
        ..setUint32(at, seconds)
        ..setUint32(at + 4, fraction);
    }
    socket.send(answer.buffer.asUint8List(), question.address, question.port);
  }

  // ── The end ───────────────────────────────────────────────────────────

  void _closed() {
    if (isClosed) return;
    isClosed = true;
    _feedback?.cancel();
    _clock?.close();
    _events?.close();
    const gone = SocketException('AirPlay connection closed');
    _waiting.failAll(gone);
    for (final answer in _answers.values) {
      if (!answer.isCompleted) answer.completeError(gone);
    }
    _answers.clear();
    onClosed?.call();
  }

  void close() => _wire.close();
}

/// Answers come in the order of the questions.
class Queue {
  final List<Completer<AirPlayAnswer>> _items = [];
  void add(Completer<AirPlayAnswer> c) => _items.add(c);
  Completer<AirPlayAnswer>? next() => _items.isEmpty ? null : _items.removeAt(0);
  void failAll(Object error) {
    for (final c in _items) {
      if (!c.isCompleted) c.completeError(error);
    }
    _items.clear();
  }
}

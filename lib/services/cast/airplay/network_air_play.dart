import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../storage/secure_value_store.dart';
import '../cast_models.dart';
import '../cast_relay.dart';
import '../home_network.dart';
import 'airplay_client.dart';
import 'bplist.dart';
import 'hap.dart';
import 'mdns.dart';

/// An Apple TV, or a television with AirPlay, reached without Apple's help:
/// from Android, Windows and Linux. On Apple's own devices the system does it.
class NetworkAirPlayReceiver implements CastReceiver {
  static const usualPort = 7000;
  static const _sender = 'PNetflix';

  @override
  final String id;
  @override
  final String name;
  final InternetAddress address;
  final int port;

  /// Apple's take an HLS stream like any file. Others want to be told.
  final bool isApple;

  const NetworkAirPlayReceiver({
    required this.id,
    required this.name,
    required this.address,
    this.port = usualPort,
    required this.isApple,
  });

  @override
  CastKind get kind => CastKind.airPlay;

  /// The receiver that answered [info], or null for a loudspeaker.
  static NetworkAirPlayReceiver? parse(Object? info, InternetAddress address) {
    if (info is! Map) return null;
    final id = info['deviceID'];
    final features = info['features'];
    if (id is! String || features is! int || !_showsVideos(features)) {
      return null;
    }
    return NetworkAirPlayReceiver(
      id: id,
      name: info['name'] as String? ?? address.address,
      address: address,
      isApple: _isApples(info['model']),
    );
  }

  /// The same, from what it announces.
  static NetworkAirPlayReceiver? announced(
    MdnsService service,
    InternetAddress address,
  ) {
    final id = service.about['deviceid'];
    // Two halves, the lower one first: "0x5A7FDFD5,0x3C155FDE".
    final halves = [
      for (final half in (service.about['features'] ?? '').split(','))
        int.tryParse(half.trim()),
    ];
    final low = halves.first;
    if (id == null || low == null) return null;
    final features = (halves.elementAtOrNull(1) ?? 0) << 32 | low;
    if (!_showsVideos(features)) return null;
    return NetworkAirPlayReceiver(
      id: id,
      name: service.name,
      address: address,
      port: service.port ?? usualPort,
      isApple: _isApples(service.about['model']),
    );
  }

  /// Bit 0 is videos the old way, and 49 the new one.
  static bool _showsVideos(int features) =>
      features & 1 != 0 || features >> 49 & 1 != 0;

  static bool _isApples(Object? model) =>
      '$model'.startsWith('AppleTV') || '$model'.startsWith('Mac');

  String get _storageKey => 'airplay_pairing_$id';

  /// A connection the receiver trusts, pairing first if it does not know us.
  Future<AirPlayClient> _connect(CodePrompt? askCode) async {
    var known = HapCredentials.decode(await SecureValueStore.read(_storageKey));
    if (known != null) {
      final client = await AirPlayClient.connect(address, port);
      try {
        await client.verify(known);
        return client;
      } on HapRefused {
        // It was told to forget us, or was reset.
        client.close();
        await SecureValueStore.delete(_storageKey);
      } catch (_) {
        client.close();
        rethrow;
      }
    }
    if (askCode == null) throw const CastCancelled();
    final pairing = await AirPlayClient.connect(address, port);
    try {
      known = await pairing.pair(() => askCode(name), deviceName: _sender);
    } finally {
      pairing.close();
    }
    if (known == null) throw const CastCancelled();
    await SecureValueStore.write(_storageKey, known.encode());
    final client = await AirPlayClient.connect(address, port);
    try {
      await client.verify(known);
      return client;
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    // Before asking for a code: there is no point in one for a film that
    // cannot be sent.
    final type = await CastRelay.instance.typeOf(media);
    if (!CastRelay.isForApple(type)) throw CastUnsupported(type);
    final client = await _connect(askCode);
    try {
      final url = await CastRelay.instance.shareForApple(
        media,
        type,
        localAddress: client.localAddress,
      );
      final session = _NetworkAirPlaySession(this, client, media.start);
      await client.play(
        url,
        start: media.start,
        isStreaming: !isApple && Uri.parse(url).path.endsWith('.m3u8'),
        deviceName: _sender,
      );
      await session._waitForPicture();
      return session;
    } catch (_) {
      client.close();
      rethrow;
    }
  }
}

class _NetworkAirPlaySession extends CastSession {
  final NetworkAirPlayReceiver receiver;
  final AirPlayClient client;
  final Completer<void> _start = Completer();
  Timer? _timer;
  bool _isAsking = false;
  DateTime _asked = DateTime.now();

  _NetworkAirPlaySession(this.receiver, this.client, Duration start) {
    // It may fail before anybody is waiting for it.
    _start.future.ignore();
    progress.value = CastProgress(position: start);
    client
      ..onEvent = _heard
      ..onClosed = () {
        debugPrint('[AirPlay] closed by the screen');
        _finish();
      };
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _update());
  }

  /// What it last said of itself, and why it gave up if it did.
  String _said = 'silent';

  /// Completes once it plays. As long as it keeps coming for more of the film
  /// it is filling its buffer, which a large one over a slow source takes time
  /// to do.
  Future<void> _waitForPicture() async {
    final relay = CastRelay.instance;
    final time = Stopwatch()..start();
    while (!_start.isCompleted) {
      await Future.any([
        _start.future.then((_) {}, onError: (Object _) {}),
        Future<void>.delayed(const Duration(seconds: 1)),
      ]);
      final limit = relay.wasAskedWithin(const Duration(seconds: 20))
          ? const Duration(seconds: 120)
          : const Duration(seconds: 30);
      if (time.elapsed > limit) break;
    }
    if (!_start.isCompleted || _hasFailed) {
      _timer?.cancel();
      throw CastStalled('$_said; ${relay.report}');
    }
  }

  bool _hasFailed = false;

  @override
  String get receiverName => receiver.name;

  /// The television's own remote has it.
  @override
  bool get hasVolume => false;

  void _heard(Map<String, Object?> event) {
    final params = event['params'];
    final name = event['name'];
    // What the television's remote does can only be known from these. Without
    // values: they carry the film's address.
    if (event['kind'] != 'response') {
      debugPrint('[AirPlay] heard ${[
        event['type'],
        name,
        event['reason'],
        event['property'],
        if (params is Map) '(${params.keys.join(' ')})',
        ..._codes(params),
      ].nonNulls.join(' ')}');
    }
    if (!_start.isCompleted && name is String) {
      _said = [name, ..._codes(params)].join(' ');
    }
    if (event['type'] == 'playbackState') {
      _setState((params is Map ? params['playbackState'] : null) ?? name);
    } else if (name == 'itemPlayedToEnd' || name == 'itemFailedToPlayToEnd') {
      _finish();
    }
  }

  /// The numbers and families of the errors in [params], which are the only
  /// parts sure not to carry the film's address.
  static List<String> _codes(Object? params) => switch (params) {
        Map() => [
            for (final MapEntry(:key, :value) in params.entries)
              if (value is Map || value is List)
                ..._codes(value)
              else if ((RegExp('code', caseSensitive: false).hasMatch('$key') &&
                      value is int) ||
                  (RegExp('domain', caseSensitive: false).hasMatch('$key') &&
                      value is String &&
                      !value.contains('/')))
                '$value',
          ],
        List() => [for (final p in params) ..._codes(p)],
        _ => const [],
      };

  void _setState(Object? state) {
    switch ('$state'.toLowerCase()) {
      case 'playing':
        if (!_start.isCompleted) _start.complete();
        _show(isPlaying: true);
      case 'paused':
        _show(isPlaying: false);
      case 'stopped' || 'idle' when _start.isCompleted:
        _finish();
    }
  }

  void _show({Duration? position, Duration? duration, bool? isPlaying}) {
    final now = progress.value;
    progress.value = CastProgress(
      position: position ?? now.position,
      duration: duration ?? now.duration,
      isPlaying: isPlaying ?? now.isPlaying,
    );
  }

  static Duration? _time(Object? time) {
    if (time is! Map) return null;
    final value = time['value'];
    final scale = time['timescale'];
    if (value is! int || scale is! int || scale <= 0 || value < 0) return null;
    return Duration(microseconds: (value / scale * 1e6).round());
  }

  Future<void> _update() async {
    if (_isAsking || isEnded.value) return;
    _isAsking = true;
    final since = DateTime.now().difference(_asked);
    try {
      final info = (await client.playbackInfo())['info'];
      if (info is! Map) return;
      _show(position: _time(info['position']), duration: _time(info['duration']));
      _setState(info['playbackState']);
    } on SocketException {
      _finish();
    } catch (_) {
      // Not all of them say where they are. The clock is close enough.
      if (_start.isCompleted && progress.value.isPlaying) {
        _show(position: progress.value.position + since);
      }
    } finally {
      _asked = DateTime.now();
      _isAsking = false;
    }
  }

  void _finish() {
    _timer?.cancel();
    if (!_start.isCompleted) {
      _hasFailed = true;
      _start.completeError(CastStalled(_said));
    }
    if (!isEnded.value) isEnded.value = true;
  }

  @override
  Future<void> play() => client.setRate(1);
  @override
  Future<void> pause() => client.setRate(0);
  @override
  Future<void> seek(Duration position) => client.seek(position);
  @override
  Future<void> changeVolume(double step) async {}

  /// Closing the connection is how a sender says it is over.
  @override
  Future<void> stop() async {
    _timer?.cancel();
    client
      ..onClosed = null
      ..close();
  }
}

/// Finds them in two ways at once: with the question they are made to answer,
/// and by going to each address of the home network, for routers that do not
/// pass the question on. Newer Apple TVs do not say who they are to whoever
/// just comes to their door, so those are asked the first way there too.
class NetworkAirPlayDiscovery {
  static const _service = '_airplay._tcp.local';

  final ValueNotifier<List<NetworkAirPlayReceiver>> found =
      ValueNotifier(const []);
  bool _isRunning = false;
  RawDatagramSocket? _socket;

  static bool get isNeeded => !Platform.isIOS && !Platform.isMacOS;

  Future<void> start() async {
    if (_isRunning || !isNeeded) return;
    _isRunning = true;
    found.value = const [];
    try {
      final local = await CastRelay.lanAddress();
      final hosts = await HomeNetwork.neighbors(local);
      final socket = await RawDatagramSocket.bind(local, 0);
      if (!_isRunning) return socket.close();
      _socket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        for (var d = socket.receive(); d != null; d = socket.receive()) {
          heard(d.data, d.address);
        }
      }, onError: (Object _) {});
      unawaited(_visit(hosts));
      for (var round = 0; _isRunning; round++) {
        _ask(Mdns.group);
        await Future<void>.delayed(Duration(seconds: round < 4 ? 1 : 5));
      }
    } catch (e) {
      debugPrint('[AirPlay] not searching: $e');
    }
  }

  void stop() {
    _isRunning = false;
    _socket?.close();
    _socket = null;
  }

  void _ask(String host) {
    try {
      _socket?.send(Mdns.question(_service), InternetAddress(host), Mdns.port);
    } catch (_) {
      // No way there just now.
    }
  }

  @visibleForTesting
  void heard(Uint8List answer, InternetAddress from) {
    for (final service in Mdns.read(answer, _service)) {
      _add(NetworkAirPlayReceiver.announced(service, from));
    }
  }

  void _add(NetworkAirPlayReceiver? receiver) {
    if (receiver == null) return;
    if (found.value.any((r) =>
        r.id == receiver.id ||
        r.address.address == receiver.address.address)) {
      return;
    }
    found.value = [...found.value, receiver];
  }

  Future<void> _visit(List<String> hosts) async {
    while (_isRunning) {
      for (var i = 0; i < hosts.length && _isRunning; i += 64) {
        await Future.wait(hosts.skip(i).take(64).map(_look));
      }
      await Future<void>.delayed(const Duration(seconds: 8));
    }
  }

  Future<void> _look(String host) async {
    if (found.value.any((r) => r.address.address == host)) return;
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final request = await client.getUrl(
        Uri.parse('http://$host:${NetworkAirPlayReceiver.usualPort}/info'),
      );
      request.headers.set('X-Apple-ProtocolVersion', '1');
      final response =
          await request.close().timeout(const Duration(seconds: 4));
      final bytes = BytesBuilder(copy: false);
      await for (final part in response.timeout(const Duration(seconds: 4))) {
        bytes.add(part);
        if (bytes.length > 256 * 1024) return;
      }
      if (!_isRunning) return;
      final info = decodeBplist(bytes.takeBytes());
      if (info != null) {
        _add(NetworkAirPlayReceiver.parse(info, InternetAddress(host)));
      } else {
        _ask(host);
      }
    } catch (_) {
      // Nobody there, or nobody who speaks this.
    } finally {
      client.close(force: true);
    }
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../storage/secure_value_store.dart';
import '../cast_models.dart';
import '../cast_relay.dart';
import 'airplay_client.dart';
import 'bplist.dart';
import 'hap.dart';

/// An Apple TV, or a television with AirPlay, reached without Apple's help:
/// from Android, Windows and Linux. On Apple's own devices the system does it.
class NetworkAirPlayReceiver implements CastReceiver {
  static const _port = 7000;
  static const _sender = 'PNetflix';

  @override
  final String id;
  @override
  final String name;
  final InternetAddress address;

  /// Apple's take an HLS stream like any file. Others want to be told.
  final bool isApple;

  const NetworkAirPlayReceiver({
    required this.id,
    required this.name,
    required this.address,
    required this.isApple,
  });

  @override
  CastKind get kind => CastKind.airPlay;

  /// The receiver that answered [info], or null for a loudspeaker.
  static NetworkAirPlayReceiver? parse(Object? info, InternetAddress address) {
    if (info is! Map) return null;
    final id = info['deviceID'];
    final features = info['features'];
    if (id is! String || features is! int) return null;
    // Bit 0 is videos the old way, and 49 the new one.
    if (features & 1 == 0 && features >> 49 & 1 == 0) return null;
    return NetworkAirPlayReceiver(
      id: id,
      name: info['name'] as String? ?? address.address,
      address: address,
      isApple: '${info['model']}'.startsWith('AppleTV') ||
          '${info['model']}'.startsWith('Mac'),
    );
  }

  String get _storageKey => 'airplay_pairing_$id';

  /// A connection the receiver trusts, pairing first if it does not know us.
  Future<AirPlayClient> _connect(CodePrompt? askCode) async {
    var known = HapCredentials.decode(await SecureValueStore.read(_storageKey));
    if (known != null) {
      final client = await AirPlayClient.connect(address, _port);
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
    final pairing = await AirPlayClient.connect(address, _port);
    try {
      known = await pairing.pair(() => askCode(name), deviceName: _sender);
    } finally {
      pairing.close();
    }
    if (known == null) throw const CastCancelled();
    await SecureValueStore.write(_storageKey, known.encode());
    final client = await AirPlayClient.connect(address, _port);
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
      await session._started.timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw CastUnsupported(type),
      );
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
    progress.value = CastProgress(position: start);
    client
      ..onEvent = _heard
      ..onClosed = _finish;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _update());
  }

  Future<void> get _started => _start.future;

  @override
  String get receiverName => receiver.name;

  /// The television's own remote has it.
  @override
  bool get hasVolume => false;

  void _heard(Map<String, Object?> event) {
    final params = event['params'];
    final name = event['name'];
    if (event['type'] == 'playbackState') {
      _setState((params is Map ? params['playbackState'] : null) ?? name);
    } else if (name == 'itemPlayedToEnd' || name == 'itemFailedToPlayToEnd') {
      _finish();
    }
  }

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
      _start.completeError(const CastUnsupported('AirPlay'));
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

/// Finds them by asking each address of the home network who it is. The usual
/// way is an announcement to everybody, which many routers do not pass on and
/// Android only hears with a special lock.
class NetworkAirPlayDiscovery {
  final ValueNotifier<List<NetworkAirPlayReceiver>> found =
      ValueNotifier(const []);
  bool _isRunning = false;

  static bool get isNeeded => !Platform.isIOS && !Platform.isMacOS;

  Future<void> start() async {
    if (_isRunning || !isNeeded) return;
    _isRunning = true;
    found.value = const [];
    try {
      final local = (await CastRelay.lanAddress()).address;
      final home = local.substring(0, local.lastIndexOf('.'));
      final hosts = [
        for (var i = 1; i < 255; i++)
          if ('$home.$i' != local) '$home.$i',
      ];
      while (_isRunning) {
        for (var i = 0; i < hosts.length && _isRunning; i += 48) {
          await Future.wait(hosts.skip(i).take(48).map(_look));
        }
        await Future<void>.delayed(const Duration(seconds: 8));
      }
    } catch (e) {
      debugPrint('[AirPlay] not searching: $e');
    }
  }

  void stop() => _isRunning = false;

  Future<void> _look(String host) async {
    if (found.value.any((r) => r.address.address == host)) return;
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final request = await client.getUrl(Uri.parse('http://$host:7000/info'));
      request.headers.set('X-Apple-ProtocolVersion', '1');
      final response =
          await request.close().timeout(const Duration(seconds: 4));
      final bytes = BytesBuilder(copy: false);
      await for (final part in response.timeout(const Duration(seconds: 4))) {
        bytes.add(part);
        if (bytes.length > 256 * 1024) return;
      }
      final receiver = NetworkAirPlayReceiver.parse(
        decodeBplist(bytes.takeBytes()),
        InternetAddress(host),
      );
      if (receiver == null || !_isRunning) return;
      found.value = [...found.value, receiver];
    } catch (_) {
      // Nobody there, or nobody who speaks this.
    } finally {
      client.close(force: true);
    }
  }
}

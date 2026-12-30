import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'cast_models.dart';
import 'cast_relay.dart';

/// Apple TV and the many televisions with AirPlay.
///
/// The app's own player draws the picture itself, and AirPlay only carries
/// that kind of player's sound. So the film is handed to Apple's player, which
/// the system can send to a screen. See apple/AirPlay.swift.
///
/// There is one of these and not one for each television: which ones there are
/// is only known to the system, that shows its own list.
class AirPlayReceiver implements CastReceiver {
  const AirPlayReceiver();

  static bool get isSupported => Platform.isIOS || Platform.isMacOS;

  static const _channel = MethodChannel('com.pnetflix.app/airplay');

  @override
  String get id => 'airplay';
  @override
  String get name => 'AirPlay';
  @override
  CastKind get kind => CastKind.airPlay;

  /// Lets go of a film nobody has sent anywhere yet.
  static Future<void> cancel() => _channel.invokeMethod('cancel');

  @override
  Future<CastSession> play(CastMedia media) async {
    final relay = CastRelay.instance;
    final type = await relay.typeOf(media);
    final String url;
    switch (type) {
      case 'video/x-matroska':
        url = '${await relay.shareAsHls(media)}';
      case 'video/mp4' || 'application/x-mpegurl':
        url = CastRelay.isNeeded(media)
            ? '${await relay.share(media, type)}'
            : media.url;
      default:
        throw CastUnsupported(type);
    }
    final session = _AirPlaySession();
    await session._start(url, media);
    return session;
  }
}

class _AirPlaySession extends CastSession {
  static const _channel = AirPlayReceiver._channel;
  final Completer<void> _started = Completer();
  String _name = 'AirPlay';

  @override
  String get receiverName => _name;

  /// The device's own buttons move the television's.
  @override
  bool get hasVolume => false;

  Future<void> _start(String url, CastMedia media) async {
    _channel.setMethodCallHandler(_heard);
    try {
      await _channel.invokeMethod<void>('start', {
        'url': url,
        'title': media.title,
        'position': media.start.inMilliseconds / 1000,
      });
      await _started.future;
    } catch (_) {
      _channel.setMethodCallHandler(null);
      rethrow;
    }
  }

  Future<void> _heard(MethodCall call) async {
    final info = (call.arguments as Map?) ?? const {};
    switch (call.method) {
      case 'progress':
        _name = info['receiver'] as String? ?? _name;
        Duration time(String key) =>
            Duration(milliseconds: ((info[key] as double) * 1000).round());
        progress.value = CastProgress(
          position: time('position'),
          duration: time('duration'),
          isPlaying: info['isPlaying'] as bool,
        );
        if (!_started.isCompleted) _started.complete();
      case 'cancelled':
        if (!_started.isCompleted) {
          _started.completeError(const CastCancelled());
        }
      case 'failed':
        if (_started.isCompleted) {
          isEnded.value = true;
        } else {
          _started.completeError(
            CastUnsupported(info['reason'] as String? ?? 'AirPlay'),
          );
        }
      case 'ended':
        isEnded.value = true;
    }
  }

  @override
  Future<void> play() => _channel.invokeMethod('play');
  @override
  Future<void> pause() => _channel.invokeMethod('pause');
  @override
  Future<void> seek(Duration position) =>
      _channel.invokeMethod('seek', position.inMilliseconds / 1000);
  @override
  Future<void> changeVolume(double step) async {}

  @override
  Future<void> stop() async {
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop');
  }
}

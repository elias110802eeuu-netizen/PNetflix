import 'dart:async';

import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import 'cast_models.dart';
import 'cast_relay.dart';
import 'cast_service.dart';

/// Chromecast, and televisions with it inside.
class GoogleCastReceiver implements CastReceiver {
  final GoogleCastDevice device;
  const GoogleCastReceiver(this.device);

  @override
  String get id => device.deviceID;
  @override
  String get name => device.friendlyName;
  @override
  CastKind get kind => CastKind.googleCast;

  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    final relay = CastRelay.instance;
    final type = await relay.typeOf(media);
    final url = CastRelay.isNeeded(media)
        ? '${await relay.share(media, type)}'
        : media.url;
    if (!await CastService.connect(device)) {
      throw StateError('The Cast session request was rejected.');
    }
    await CastService.waitUntilConnected();
    await CastService.loadMedia(
      url: url,
      contentType: type,
      title: media.title,
      posterUrl: media.posterUrl,
      isLive: media.isLive,
      startPosition: media.start,
    );
    final session = _GoogleCastSession(name, media.start);
    // The receiver takes any address, and only then finds out what it is.
    await session.hasPlayed.timeout(
      const Duration(seconds: 30),
      onTimeout: () async {
        await session.stop();
        throw CastUnsupported(type);
      },
    );
    if (session.isEnded.value) {
      await CastService.disconnect();
      throw CastUnsupported(type);
    }
    return session;
  }
}

class _GoogleCastSession extends CastSession {
  @override
  final String receiverName;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _hasPlayed = false;
  final Completer<void> _settled = Completer();

  /// Completes when it plays, or ends without having done so.
  Future<void> get hasPlayed => _settled.future;

  static GoogleCastRemoteMediaClientPlatformInterface get _remote =>
      GoogleCastRemoteMediaClient.instance;

  _GoogleCastSession(this.receiverName, Duration start) {
    progress.value = CastProgress(position: start);
    _subscriptions.addAll([
      _remote.playerPositionStream.listen((_) => _update()),
      _remote.mediaStatusStream.listen((_) => _update()),
      CastService.sessionStream.listen((session) {
        if (session == null) _finish();
      }),
    ]);
  }

  void _update() {
    final status = _remote.mediaStatus;
    final state = status?.playerState;
    if (state == CastMediaPlayerState.playing) {
      _hasPlayed = true;
      if (!_settled.isCompleted) _settled.complete();
    }
    // Idle is also what it says before it has loaded anything.
    if (state == CastMediaPlayerState.idle &&
        (_hasPlayed || status?.idleReason == GoogleCastMediaIdleReason.error)) {
      return _finish();
    }
    if (!_hasPlayed) return;
    progress.value = CastProgress(
      position: _remote.playerPosition,
      duration: status?.mediaInformation?.duration ?? progress.value.duration,
      isPlaying: state != CastMediaPlayerState.paused,
    );
  }

  void _finish() {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    isEnded.value = true;
    if (!_settled.isCompleted) _settled.complete();
  }

  @override
  Future<void> play() => _remote.play();
  @override
  Future<void> pause() => _remote.pause();
  @override
  Future<void> seek(Duration position) =>
      _remote.seek(GoogleCastMediaSeekOption(position: position));

  @override
  Future<void> changeVolume(double step) async {
    final manager = GoogleCastSessionManager.instance;
    final now = manager.currentSession?.currentDeviceVolume;
    if (now != null) manager.setDeviceVolume((now + step).clamp(0, 1));
  }

  @override
  Future<void> stop() async {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    await CastService.disconnect();
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'airplay/network_air_play.dart';
import 'cast_models.dart';
import 'cast_relay.dart';
import 'cast_service.dart';
import 'dlna.dart';
import 'google_cast.dart';

/// A television that answers in several ways, shown as the one thing it is.
class CombinedReceiver implements CastReceiver {
  final List<CastReceiver> ways;
  const CombinedReceiver(this.ways);

  @override
  String get id => ways.first.id;
  @override
  String get name => ways.first.name;
  @override
  CastKind get kind => ways.first.kind;

  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    // Google's player is meant for these. The television's own opens nearly
    // everything else. AirPlay comes last, for it may ask for a code.
    const forGoogle = {
      'video/mp4',
      'video/webm',
      'application/x-mpegurl',
      'application/dash+xml',
    };
    final type = await CastRelay.instance.typeOf(media);
    final order = forGoogle.contains(type)
        ? const [CastKind.googleCast, CastKind.dlna, CastKind.airPlay]
        : const [CastKind.dlna, CastKind.googleCast, CastKind.airPlay];
    final sorted = [
      for (final kind in order) ...ways.where((w) => w.kind == kind),
    ];
    for (final way in sorted.take(sorted.length - 1)) {
      try {
        return await way.play(media, askCode: askCode);
      } catch (e) {
        debugPrint('[Cast] ${way.kind.name} failed (${e.runtimeType})');
      }
    }
    return sorted.last.play(media, askCode: askCode);
  }
}

/// Every screen on the network that can be sent a video, of any make. On
/// Apple's devices, the AirPlay ones are not here: only the system knows them.
class CastDiscovery {
  final ValueNotifier<List<CastReceiver>> receivers = ValueNotifier(const []);

  final DlnaDiscovery _dlna = DlnaDiscovery();
  final NetworkAirPlayDiscovery _airPlay = NetworkAirPlayDiscovery();
  StreamSubscription<Object?>? _google;
  List<CastReceiver> _chromecasts = const [];

  void start() {
    _dlna.found.addListener(_gather);
    unawaited(_dlna.start());
    _airPlay.found.addListener(_gather);
    unawaited(_airPlay.start());
    if (!CastService.isSupported) return;
    // The list stays empty until something asks the plugin to scan.
    unawaited(CastService.startDiscovery());
    _google = CastService.devicesStream.listen((devices) {
      _chromecasts = [for (final d in devices) GoogleCastReceiver(d)];
      _gather();
    });
  }

  void _gather() => receivers.value =
      merge(receivers.value, [
        _chromecasts,
        _dlna.found.value,
        _airPlay.found.value,
      ]);

  /// One entry for each television. Those already [shown] keep their place, or
  /// a row would move from under the finger about to press it.
  @visibleForTesting
  static List<CastReceiver> merge(
    List<CastReceiver> shown,
    List<List<CastReceiver>> byKind,
  ) {
    String key(CastReceiver r) => r.name.trim().toLowerCase();
    // Two of one kind with the same name are two televisions.
    final repeated = {
      for (final kind in byKind)
        for (final r in kind)
          if (kind.where((o) => key(o) == key(r)).length > 1) key(r),
    };
    final groups = <String, List<CastReceiver>>{};
    final found = <CastReceiver>[];
    for (final r in byKind.expand((kind) => kind)) {
      if (repeated.contains(key(r))) {
        found.add(r);
      } else {
        (groups[key(r)] ??= []).add(r);
      }
    }
    for (final ways in groups.values) {
      found.add(ways.length == 1 ? ways.single : CombinedReceiver(ways));
    }
    final order = [for (final r in shown) key(r)];
    int place(CastReceiver r) {
      final i = order.indexOf(key(r));
      return i < 0 ? order.length : i;
    }

    final indexed = found.indexed.toList()
      ..sort((a, b) {
        final byPlace = place(a.$2).compareTo(place(b.$2));
        return byPlace != 0 ? byPlace : a.$1.compareTo(b.$1);
      });
    return [for (final (_, r) in indexed) r];
  }

  /// Searching keeps the radio awake. A video already sent does not need it.
  void stop() {
    _dlna.found.removeListener(_gather);
    _dlna.stop();
    _airPlay.found.removeListener(_gather);
    _airPlay.stop();
    unawaited(_google?.cancel());
    if (CastService.isSupported) unawaited(CastService.stopDiscovery());
  }
}

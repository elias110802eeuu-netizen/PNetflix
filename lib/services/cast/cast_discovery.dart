import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cast_models.dart';
import 'cast_relay.dart';
import 'cast_service.dart';
import 'dlna.dart';
import 'google_cast.dart';

/// A television that answers in two ways, shown as the one thing it is.
class CombinedReceiver implements CastReceiver {
  final CastReceiver google;
  final CastReceiver dlna;
  const CombinedReceiver({required this.google, required this.dlna});

  @override
  String get id => google.id;
  @override
  String get name => google.name;
  @override
  CastKind get kind => google.kind;

  @override
  Future<CastSession> play(CastMedia media) async {
    // Google's player is meant for these. The television's own opens nearly
    // everything else.
    const forGoogle = {
      'video/mp4',
      'video/webm',
      'application/x-mpegurl',
      'application/dash+xml',
    };
    final type = await CastRelay.instance.typeOf(media);
    final [first, second] =
        forGoogle.contains(type) ? [google, dlna] : [dlna, google];
    try {
      return await first.play(media);
    } catch (e) {
      debugPrint('[Cast] ${first.kind.name} failed (${e.runtimeType})');
      return second.play(media);
    }
  }
}

/// Every screen on the network that can be sent a video, of any make. AirPlay
/// ones are not here: only the system knows them.
class CastDiscovery {
  final ValueNotifier<List<CastReceiver>> receivers = ValueNotifier(const []);

  final DlnaDiscovery _dlna = DlnaDiscovery();
  StreamSubscription<Object?>? _google;
  List<CastReceiver> _chromecasts = const [];

  void start() {
    _dlna.found.addListener(_gather);
    unawaited(_dlna.start());
    if (!CastService.isSupported) return;
    // The list stays empty until something asks the plugin to scan.
    unawaited(CastService.startDiscovery());
    _google = CastService.devicesStream.listen((devices) {
      _chromecasts = [for (final d in devices) GoogleCastReceiver(d)];
      _gather();
    });
  }

  void _gather() => receivers.value =
      merge(receivers.value, _chromecasts, _dlna.found.value);

  /// One entry for each television. Those already [shown] keep their place, or
  /// a row would move from under the finger about to press it.
  @visibleForTesting
  static List<CastReceiver> merge(
    List<CastReceiver> shown,
    List<CastReceiver> google,
    List<CastReceiver> dlna,
  ) {
    String key(CastReceiver r) => r.name.trim().toLowerCase();
    // Two of one kind with the same name are two televisions.
    bool isOnly(CastReceiver r, List<CastReceiver> all) =>
        all.where((o) => key(o) == key(r)).length == 1;
    final rest = [...dlna];
    final found = <CastReceiver>[];
    for (final g in google) {
      final twin = rest.where((d) => key(d) == key(g)).firstOrNull;
      if (twin != null && isOnly(g, google) && isOnly(twin, dlna)) {
        rest.remove(twin);
        found.add(CombinedReceiver(google: g, dlna: twin));
      } else {
        found.add(g);
      }
    }
    found.addAll(rest);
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
    unawaited(_google?.cancel());
    if (CastService.isSupported) unawaited(CastService.stopDiscovery());
  }
}

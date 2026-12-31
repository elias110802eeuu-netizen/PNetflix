import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cast_relay.dart';

/// Where this device is on the home network, and who else may be there.
abstract final class HomeNetwork {
  static const _channel = MethodChannel('com.pnetflix.app/network');

  /// This device's address as [other] sees it.
  ///
  /// `Socket.address` is not it, whatever its name says: on a connection this
  /// device opened it is the other side's. A television given that one looked
  /// for the film in itself.
  static Future<InternetAddress> towards(InternetAddress other) async {
    if (other.isLoopback) return other;
    final mine = [
      for (final i in await NetworkInterface.list(type: other.type))
        ...i.addresses,
    ];
    final best = pickTowards(other.address, [for (final a in mine) a.address]);
    if (best == null) return CastRelay.lanAddress();
    return mine.firstWhere((a) => a.address == best);
  }

  /// The one of [mine] with the most in common with [other], or null when
  /// none is near: with a VPN on there are several.
  @visibleForTesting
  static String? pickTowards(String other, List<String> mine) {
    final to = _number(other);
    if (to == null) return null;
    String? best;
    var most = 15;
    for (final address in mine) {
      final from = _number(address);
      if (from == null) continue;
      final shared = 32 - (from ^ to).bitLength;
      if (shared > most) {
        most = shared;
        best = address;
      }
    }
    return best;
  }

  static int? _number(String address) {
    final parts = [for (final p in address.split('.')) int.tryParse(p)];
    if (parts.length != 4 || parts.contains(null)) return null;
    return parts.fold(0, (v, p) => v! << 8 | p!);
  }

  /// Every other address of the network [local] is on.
  static Future<List<String>> neighbors(InternetAddress local) async {
    int? prefix;
    try {
      prefix = await _channel.invokeMethod<int>('prefixLength', local.address);
    } catch (_) {
      // Not Android: the usual size is assumed.
    }
    return around(local.address, prefix ?? 24);
  }

  /// The addresses of a network with a [prefix] of that many bits, the nearest
  /// to [local] first. Mesh routers hand out four times the usual ones, and a
  /// television may get one of the others. Past that there are too many to ask.
  @visibleForTesting
  static List<String> around(String local, int prefix) {
    final own = _number(local);
    if (own == null) return const [];
    final size = 1 << (32 - prefix.clamp(22, 24));
    final first = own & ~(size - 1);
    final near = own & ~255;
    return [
      for (final block in {
        near,
        for (var b = first; b < first + size; b += 256) b,
      })
        for (var i = 1; i < 255; i++)
          if (block + i != own) _text(block + i),
    ];
  }

  static String _text(int n) =>
      [for (final shift in const [24, 16, 8, 0]) n >> shift & 255].join('.');
}

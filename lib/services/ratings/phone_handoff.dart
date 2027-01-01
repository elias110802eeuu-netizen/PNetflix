import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../cast/cast_relay.dart';

/// Sends a phone that scans a code on the television to a web page, and tells
/// the television that it went.
///
/// A code with the page's own address would open it just as well, but nobody
/// would tell the television. So the code holds an address of this device,
/// which answers with the way to the page. Only a phone on the same network
/// can reach it.
class PhoneHandoff {
  PhoneHandoff._(this.address, this._server);

  /// What the code says.
  final Uri address;

  final HttpServer? _server;
  final _opened = Completer<void>();

  /// Done once a phone was sent to the page. Never when [noticesScan] is
  /// false.
  Future<void> get opened => _opened.future;

  /// Whether a scan can be noticed. Without a home network the code holds the
  /// page's own address, and is closed by hand.
  bool get noticesScan => _server != null;

  static Future<PhoneHandoff> start(
    Uri page, {
    @visibleForTesting InternetAddress? localAddress,
  }) async {
    try {
      final local = localAddress ?? await CastRelay.lanAddress();
      final server = await HttpServer.bind(local, 0);
      final random = Random.secure();
      // Short, so the code stays coarse enough to be read from a sofa.
      final key = [
        for (var i = 0; i < 4; i++)
          random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join();
      final handoff = PhoneHandoff._(
        Uri.parse('http://${local.address}:${server.port}/$key'),
        server,
      );
      server.listen(
        (request) => unawaited(handoff._answer(request, '/$key', page)),
        onError: (Object e) =>
            debugPrint('[PhoneHandoff] not listening (${e.runtimeType})'),
      );
      return handoff;
    } on IOException catch (e) {
      debugPrint('[PhoneHandoff] no local address (${e.runtimeType})');
      return PhoneHandoff._(page, null);
    }
  }

  Future<void> _answer(HttpRequest request, String path, Uri page) async {
    final response = request.response;
    final isPage = request.uri.path == path;
    try {
      if (isPage) {
        response.statusCode = HttpStatus.found;
        response.headers
          ..set(HttpHeaders.locationHeader, '$page')
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    } on IOException catch (e) {
      debugPrint('[PhoneHandoff] not answered (${e.runtimeType})');
      return;
    }
    // A HEAD is something looking at the address, not a phone opening it.
    if (isPage && request.method == 'GET' && !_opened.isCompleted) {
      _opened.complete();
    }
  }

  /// Lets an answer on its way finish.
  Future<void> close() async => _server?.close();
}

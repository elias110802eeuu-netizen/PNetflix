import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

/// Downloads an update to [target], for computers.
///
/// It is written beside it and only takes its name once it is whole and is
/// what was published: whoever finds the file there is going to run it.
class UpdateDownload {
  final http.Client _client;
  bool _isCanceled = false;

  UpdateDownload({http.Client? client}) : _client = client ?? http.Client();

  /// Completes with false when it was canceled.
  Future<bool> run(
    Uri url,
    File target, {
    Map<String, String> headers = const {},
    String? sha256,
    void Function(double progress)? onProgress,
  }) async {
    final part = File('${target.path}.part');
    IOSink? sink;
    try {
      final response = await _client
          .send(http.Request('GET', url)..headers.addAll(headers))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('${response.statusCode}');
      }
      final total = response.contentLength ?? 0;
      var received = 0;
      final file = sink = part.openWrite();
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 60))) {
        if (_isCanceled) return false;
        file.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      }
      await file.close();
      sink = null;
      if (_isCanceled) return false;
      if (total > 0 && received != total) {
        throw const HttpException('incomplete');
      }
      if (sha256 != null) {
        final found = await part.openRead().transform(_sha256).first;
        if ('$found' != sha256) throw const HttpException('SHA-256');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return true;
    } catch (_) {
      // Closing the client is how it is canceled, and breaks what was going on.
      if (_isCanceled) return false;
      rethrow;
    } finally {
      await sink?.close().catchError((Object _) {});
      _client.close();
      if (await part.exists()) await part.delete().catchError((_) => part);
    }
  }

  static const _sha256 = crypto.sha256;

  void cancel() {
    _isCanceled = true;
    _client.close();
  }
}

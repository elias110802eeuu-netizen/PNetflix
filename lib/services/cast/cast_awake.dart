import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps an Android phone and its Wi-Fi working while it serves a film to a
/// television. With its screen off it would fall asleep, and the film stop.
abstract final class CastAwake {
  static const _channel = MethodChannel('com.example.playtorrio/power');

  static Future<void> hold() => _ask('acquireLocks');
  static Future<void> release() => _ask('releaseLocks');

  static Future<void> _ask(String method) async {
    try {
      await _channel.invokeMethod<bool>(method);
    } on MissingPluginException {
      // Not Android.
    } catch (e) {
      debugPrint('[Cast] $method: $e');
    }
  }
}

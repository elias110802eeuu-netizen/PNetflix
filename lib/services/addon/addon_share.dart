import 'package:flutter/services.dart';

/// Passing an addon to someone else, and taking in what they pass.
///
/// An addon is its address, so that is all that travels, inside a message
/// that says what to do with it. It goes straight from one person to the
/// other: nothing is uploaded anywhere.
abstract final class AddonShare {
  static const _channel = MethodChannel('com.pnetflix.app/share');

  static String linkOf(String baseUrl) => '$baseUrl/manifest.json';

  /// Whether the address has its owner's settings in it, which is where an
  /// addon keeps the key to a paid account.
  static bool carriesSettings(String baseUrl) {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null) return false;
    return uri.hasQuery ||
        uri.userInfo.isNotEmpty ||
        uri.pathSegments.any(
          (part) =>
              part.contains(RegExp(r'[=|{]')) ||
              // Settings packed into one long code.
              (part.length >= 20 && part.contains(RegExp(r'[\dA-Z]'))),
        );
  }

  static final _link = RegExp(r'(?:https?|stremio):/*[^\s<>"]+');

  /// The addresses in a pasted message, or [text] itself when it is one
  /// typed without its "https://".
  static List<String> linksIn(String text) {
    final found = {
      for (final m in _link.allMatches(text))
        // What closes a sentence is not part of an address.
        m[0]!.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), ''),
    };
    if (found.isNotEmpty) return found.toList();
    final typed = text.trim();
    return typed.isEmpty || typed.contains(RegExp(r'\s')) ? const [] : [typed];
  }

  /// Opens the system's own share menu. False where there is none.
  static Future<bool> send(String message) async {
    try {
      return await _channel.invokeMethod<bool>('text', message) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

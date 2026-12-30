import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/iptv/live_channel.dart';
import '../locale/system_language.dart';
import 'hardcoded_channels.dart';

/// The channels of Live TV.
///
/// The list is put together and checked every few hours in the app's own
/// repository (`scripts/canales.py`), so it stays right without an update.
/// The last one is kept on the device and shown at once, while a newer one
/// comes.
abstract final class LiveTv {
  static const _source = String.fromEnvironment(
    'LIVE_TV_URL',
    defaultValue:
        'https://raw.githubusercontent.com/elias110802eeuu-netizen/PNetflix/guia',
  );
  static const _freshFor = Duration(hours: 1);

  static final ValueNotifier<List<LiveChannel>> channels = ValueNotifier(
    const [],
  );

  /// Set when there is nothing to show: no list yet, and none came.
  static final ValueNotifier<bool> failed = ValueNotifier(false);

  static Map<String, LiveChannel> _byId = const {};
  static DateTime? _loadedAt;
  static Future<void>? _loading;

  static LiveChannel? of(HardcodedChannel channel) =>
      _byId[LiveChannel.idOf(channel.id)];

  static Future<void> load() {
    final last = _loadedAt;
    if (last != null && DateTime.now().difference(last) < _freshFor) {
      return Future.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static Future<void> _load() async {
    failed.value = false;
    if (channels.value.isEmpty) {
      final kept = await _kept();
      if (kept != null) await _publish(kept);
    }
    final fresh = await fetch('canales.json');
    if (fresh != null && await _publish(fresh)) {
      _loadedAt = DateTime.now();
      try {
        await (await _file()).writeAsString(fresh);
      } catch (e) {
        debugPrint('[LiveTv] not kept: $e');
      }
    }
    failed.value = channels.value.isEmpty;
  }

  /// A file of the list's own, or null when it cannot be had.
  static Future<String?> fetch(String path) async {
    try {
      final answer = await http
          .get(Uri.parse('$_source/$path'))
          .timeout(const Duration(seconds: 40));
      if (answer.statusCode == 200) return utf8.decode(answer.bodyBytes);
      debugPrint('[LiveTv] $path: ${answer.statusCode}');
    } catch (e) {
      debugPrint('[LiveTv] $path: $e');
    }
    return null;
  }

  static Future<File> _file() async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'canales.json'));

  static Future<String?> _kept() async {
    try {
      final file = await _file();
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _publish(String json) async {
    try {
      show(await compute(parse, json));
      return true;
    } catch (e) {
      debugPrint('[LiveTv] unreadable list: $e');
      return false;
    }
  }

  @visibleForTesting
  static List<LiveChannel> parse(String json) => [
    for (final row in (jsonDecode(json) as Map)['channels'] as List)
      LiveChannel.fromRow(row as List),
  ];

  @visibleForTesting
  static void show(List<LiveChannel> list) {
    final here = SystemLanguage.locale;
    channels.value = arrange(
      list,
      language: here.languageCode,
      country: here.countryCode ?? '',
    );
    _byId = {for (final c in list) c.id: c};
    HardcodedChannels.lookup = (id) =>
        id == LiveChannel.idOf(id) ? null : _byId[LiveChannel.idOf(id)]?.asChannel;
  }

  /// The viewer's language first, and their country first of all. The rest
  /// of the order is the list's own: steadier and sharper channels lead.
  @visibleForTesting
  static List<LiveChannel> arrange(
    List<LiveChannel> list, {
    required String language,
    required String country,
  }) {
    int rank(LiveChannel c) =>
        (c.isLocalOnly && c.country != country ? 4 : 0) +
        (c.language == language ? 0 : 2) +
        (c.country == country && c.language == language ? 0 : 1);
    final groups = <int, List<LiveChannel>>{};
    for (final c in list) {
      (groups[rank(c)] ??= []).add(c);
    }
    return [for (var i = 0; i <= 7; i++) ...?groups[i]];
  }
}

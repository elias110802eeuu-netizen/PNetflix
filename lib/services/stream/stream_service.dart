import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/addon/addon.dart';
import '../../models/stream/stream_model.dart';
import '../addon/addon_manager.dart';
import '../anime/anime_stream_service.dart';
import '../p2p/p2p_settings_service.dart';

/// Fetches playback streams from the Stremio addons the user has installed.
///
/// Addons are the only origin: the app ships no source of its own, so with no
/// stream addon enabled every search here closes empty.
class StreamService {
  StreamService._();

  /// Whether any enabled addon can answer a stream request. Pages use it to
  /// tell "nothing found" apart from "nothing installed to ask".
  static bool get hasStreamAddons =>
      AddonManager.instance.activeStreamAddons.isNotEmpty;

  /// Fetches streams from every active stream addon, each addon's results as
  /// soon as it answers.
  static Stream<StreamSource> fetchStreams({
    required String type,
    required String id,
    required String title,
    int? year,
    int? season,
    int? episode,
  }) =>
      _fetchFrom(AddonManager.instance.activeStreamAddons, [type], id);

  /// Fetches streams for a non-IMDb id that addons may file under more than
  /// one type: anime is `series` to most and `anime` to some. Each addon is
  /// asked once, with the first of [types] it declares.
  static Stream<StreamSource> fetchStreamsForTypes({
    required List<String> types,
    required String id,
  }) =>
      _fetchFrom(AddonManager.instance.activeStreamAddons, types, id);

  /// Fetches streams from the addon the user last played from, or from all of
  /// them when that addon is gone.
  static Stream<StreamSource> fetchStreamsForTargetAddon({
    required String targetAddonName,
    required String type,
    required String id,
    required String title,
    int? year,
    int? season,
    int? episode,
  }) {
    if (type == 'anime' || id.startsWith('anilist:')) {
      return AnimeStreamService.instance.streamsForId(
        id: id,
        episodeNumber: episode ?? 1,
      );
    }

    final addons = AddonManager.instance.activeStreamAddons;
    final target = targetAddonName.trim().toLowerCase();
    final matching = target.isEmpty
        ? const <InstalledAddon>[]
        : addons.where((a) {
            final name = a.manifest.name.toLowerCase();
            return name.contains(target) || target.contains(name);
          }).take(1).toList();
    return _fetchFrom(matching.isEmpty ? addons : matching, [type], id);
  }

  /// Whether any stream addon has [id]. Null when that is not known: no addon
  /// takes such ids, or one that might have it did not answer. The difference
  /// matters to the release alerts, which would otherwise read a dropped
  /// connection as "gone" and its return as news.
  static Future<bool?> isAvailable({
    required String type,
    required String id,
  }) async {
    final addons = AddonManager.instance.activeStreamAddons
        .where((a) => _typeFor(a, [type], id) != null)
        .toList();
    if (addons.isEmpty) return null;
    final client = http.Client();
    final p2pAllowed = P2pSettingsService.isP2pEnabled.value;
    try {
      // A link that opens a web page is not something the app can play.
      bool plays(StreamSource s) =>
          s.isMagnet ? p2pAllowed : (s.url ?? '').isNotEmpty;
      var isSure = true;
      final answers = Stream.fromFutures([
        for (final addon in addons)
          _requestStreams(client, addon, type, id)
              .then<bool?>((found) => found.any(plays))
              .catchError((Object _) => null),
      ]);
      // One yes settles it, without waiting for the slowest addon.
      await for (final answer in answers) {
        if (answer == true) return true;
        if (answer == null) isSure = false;
      }
      return isSure ? false : null;
    } finally {
      client.close();
    }
  }

  /// The type to ask [addon] for [id] under, or null when it does not take it.
  static String? _typeFor(InstalledAddon addon, List<String> types, String id) {
    final prefixes = addon.manifest.idPrefixes;
    if (prefixes.isNotEmpty && !prefixes.any(id.startsWith)) return null;
    final declared = addon.manifest.types;
    return declared.isEmpty
        ? types.first
        : types.where(declared.contains).firstOrNull;
  }

  static Stream<StreamSource> _fetchFrom(
    List<InstalledAddon> addons,
    List<String> types,
    String id,
  ) {
    final controller = StreamController<StreamSource>();
    // One client per search, so leaving the page can abort what is in flight.
    final client = http.Client();
    final p2pAllowed = P2pSettingsService.isP2pEnabled.value;
    final seen = <String>{};

    controller.onCancel = client.close;

    Future<void> ask(InstalledAddon addon) async {
      final sources = await _fetchFromAddon(client, addon, types, id);
      if (controller.isClosed) return;
      for (final source in sources) {
        if (!p2pAllowed && source.isMagnet) continue;
        // Two addons often index the same release. The file index is part of
        // the key: a season pack is one hash with an episode per file.
        final hash = source.infoHash?.toLowerCase();
        final key = hash != null && hash.isNotEmpty
            ? '$hash:${source.fileIdx}'
            : source.url ?? source.externalUrl;
        if (key != null && !seen.add(key)) continue;
        controller.add(source);
      }
    }

    Future.wait(addons.map(ask)).whenComplete(() {
      client.close();
      if (!controller.isClosed) controller.close();
    });

    return controller.stream;
  }

  static Future<List<StreamSource>> _fetchFromAddon(
    http.Client client,
    InstalledAddon addon,
    List<String> types,
    String id,
  ) async {
    final type = _typeFor(addon, types, id);
    if (type == null) return const [];
    try {
      return await _requestStreams(client, addon, type, id);
    } catch (e, st) {
      debugPrint('Addon ${addon.manifest.name} failed: $e\n$st');
      return const [];
    }
  }

  /// Throws when the addon did not give a usable answer.
  static Future<List<StreamSource>> _requestStreams(
    http.Client client,
    InstalledAddon addon,
    String type,
    String id,
  ) async {
    final response = await client.get(
      Uri.parse('${addon.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json'),
      headers: {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 15));
    // Some addons say "nothing for this title" with a 404.
    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) {
      throw http.ClientException('stream answered ${response.statusCode}');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true)) as Map<String, dynamic>;
    return (data['streams'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((json) => StreamSource.fromJson(Map<String, dynamic>.from(json), addon.manifest.name))
        .where((s) => [s.url, s.infoHash, s.externalUrl]
            .any((link) => link != null && link.isNotEmpty))
        .toList();
  }
}

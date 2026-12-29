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
    try {
      // Check idPrefixes filtering if declared by addon
      if (addon.manifest.idPrefixes.isNotEmpty) {
        final matchesPrefix = addon.manifest.idPrefixes.any((p) => id.startsWith(p));
        if (!matchesPrefix) return [];
      }

      // Check types filtering if declared by addon
      final declared = addon.manifest.types;
      final accepted = declared.isEmpty ? types : types.where(declared.contains);
      if (accepted.isEmpty) return [];
      final type = accepted.first;

      final pathId = Uri.encodeComponent(id);
      final url = '${addon.baseUrl}/stream/$type/$pathId.json';

      final response = await client.get(
        Uri.parse(url),
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final streams = data['streams'] as List<dynamic>?;

      if (streams == null || streams.isEmpty) return [];

      return streams
          .whereType<Map>()
          .map((json) => StreamSource.fromJson(Map<String, dynamic>.from(json), addon.manifest.name))
          .where((s) => s.url != null || s.infoHash != null || s.externalUrl != null)
          .toList();
    } catch (e, st) {
      debugPrint('Addon ${addon.manifest.name} failed: $e\n$st');
      return [];
    }
  }
}

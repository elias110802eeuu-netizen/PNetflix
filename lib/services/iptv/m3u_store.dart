// Persistence + network fetch for M3U playlists.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/iptv/m3u_models.dart';
import 'm3u_parser.dart';

/// The user's playlists.
///
/// The bundled lists alone come to about 5 MB, and iOS refuses more than 4 MB
/// in its preferences. So preferences keep the shelf itself, and the channels
/// of a playlist that has an address live in a file of their own, since they
/// can be downloaded again. That also keeps them out of every backup and
/// profile sync. An uploaded playlist has no address, so its channels stay in
/// preferences: a backup is their only other copy.
class M3uStore {
  static const _key = 'pt_iptv_m3u_playlists_v1';

  /// Where channel files are kept. Tests point it at a temp folder, since
  /// path_provider has no platform behind it in a unit test.
  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  static Future<Directory> _directory() async {
    final override = directoryOverride;
    if (override != null) return override();
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'm3u_channels'));
  }

  /// Ids whose channel file already matches memory. Channels never change
  /// under an id without a refill, which starts from an empty list.
  static final Set<String> _written = {};

  @visibleForTesting
  static void resetForTest() => _written.clear();

  static Future<List<M3uPlaylist>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = [
        for (final e in json.decode(raw) as List)
          M3uPlaylist.fromJson(e as Map<String, dynamic>),
      ];
      // Written by a version that kept every channel in preferences.
      if (list.any((p) => p.sourceUrl != null && p.channels.isNotEmpty)) {
        await saveAll(list);
        return list;
      }
      return await Future.wait(list.map(_withChannels));
    } catch (e) {
      debugPrint('M3uStore.loadAll failed: $e');
      return [];
    }
  }

  static Future<M3uPlaylist> _withChannels(M3uPlaylist playlist) async {
    if (playlist.sourceUrl == null) return playlist;
    try {
      final file = await _file(playlist.id);
      if (!await file.exists()) return playlist;
      final channels = [
        for (final e in json.decode(await file.readAsString()) as List)
          M3uChannel.fromJson(e as Map<String, dynamic>),
      ];
      _written.add(playlist.id);
      return playlist.copyWith(channels: channels);
    } catch (e) {
      // Left empty, which is what makes the controller download it again.
      debugPrint('M3uStore: channels of ${playlist.name} unreadable: $e');
      return playlist;
    }
  }

  static Future<void> saveAll(List<M3uPlaylist> list) async {
    final shelf = <Map<String, dynamic>>[];
    for (final playlist in list) {
      final inFile = playlist.sourceUrl != null &&
          playlist.channels.isNotEmpty &&
          await _writeChannels(playlist);
      shelf.add(
        (inFile ? playlist.copyWith(channels: const []) : playlist).toJson(),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, json.encode(shelf));
    await _deleteOrphans({for (final p in list) p.id});
  }

  /// False when the file could not be written; the channels then stay in
  /// preferences rather than being lost.
  static Future<bool> _writeChannels(M3uPlaylist playlist) async {
    if (_written.contains(playlist.id)) return true;
    try {
      final file = await _file(playlist.id);
      await file.parent.create(recursive: true);
      await file.writeAsString(
        json.encode([for (final c in playlist.channels) c.toJson()]),
        flush: true,
      );
      _written.add(playlist.id);
      return true;
    } catch (e) {
      debugPrint('M3uStore: channels of ${playlist.name} not written: $e');
      return false;
    }
  }

  static Future<void> _deleteOrphans(Set<String> ids) async {
    _written.retainAll(ids);
    try {
      final directory = await _directory();
      if (!await directory.exists()) return;
      final keep = {for (final id in ids) _fileName(id)};
      await for (final entry in directory.list()) {
        if (entry is File && !keep.contains(p.basename(entry.path))) {
          await entry.delete();
        }
      }
    } catch (e) {
      // A leftover file costs disk space and nothing else.
      debugPrint('M3uStore: cleanup failed: $e');
    }
  }

  /// An id can arrive from a restored backup, so it is not trusted as a path.
  static String _fileName(String id) =>
      '${id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')}.json';

  static Future<File> _file(String id) async =>
      File(p.join((await _directory()).path, _fileName(id)));

  static String newId() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final r = Random.secure().nextInt(1 << 32).toRadixString(16);
    return '${ts.toRadixString(16)}_$r';
  }
}

class M3uFetcher {
  static const _ua = 'VLC/3.0.20 LibVLC/3.0.20';

  static Future<String> fetch(String url) async {
    final uri = Uri.parse(url);
    final res = await http
        .get(uri, headers: const {'User-Agent': _ua})
        .timeout(const Duration(seconds: 25));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
          'HTTP ${res.statusCode} while fetching playlist',
          uri: uri);
    }
    final body = res.body;
    if (body.trim().isEmpty) {
      throw const FormatException('Empty response body');
    }
    return body;
  }

  static Future<List<M3uChannel>> fetchAndParse(String url) async {
    final body = await fetch(url);
    return M3uParser.parse(body);
  }
}

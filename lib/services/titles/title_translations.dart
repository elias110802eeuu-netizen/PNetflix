import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/movie/movie_detail.dart';
import '../../models/movie/video.dart';
import '../locale/system_language.dart';
import '../theme/app_theme_service.dart';
import '../tmdb/tmdb_settings.dart';

/// A film or series as the viewer's language has it.
class TitleTranslation {
  final String name;
  final String overview;
  final List<String> genres;

  const TitleTranslation({
    required this.name,
    this.overview = '',
    this.genres = const [],
  });

  Map<String, dynamic> toJson() =>
      {'n': name, 'o': overview, if (genres.isNotEmpty) 'g': genres};

  factory TitleTranslation.fromJson(Map<String, dynamic> json) =>
      TitleTranslation(
        name: json['n'] as String,
        overview: json['o'] as String? ?? '',
        genres: (json['g'] as List?)?.cast<String>() ?? const [],
      );
}

/// Titles and descriptions in the viewer's language, by IMDb id.
///
/// The catalogs only speak English. TMDB has the rest, and tells Spain from
/// Latin America. It is asked directly when there is a key, and through a
/// public Stremio addon that needs none when there is not.
///
/// **For display only.** The English name stays the one everything else is
/// matched by: library, history and sources. See the Localization section of
/// docs/CONVENTIONS.md.
abstract final class TitleTranslations {
  static const _publicUrl = 'https://tmdb.elfhosted.com';
  static const _atOnce = 4;

  /// Kept on disk per language. The oldest go first past this.
  static const _maxStored = 3000;

  /// After this many failures in a row the service is left alone for a while:
  /// a row of posters must not hammer one that is down.
  static const _maxFailures = 5;
  static const _rest = Duration(minutes: 3);

  /// Ids come from addons and end up in the path of a request, which may
  /// carry the viewer's TMDB key: nothing but an IMDb id gets that far.
  static final _imdbId = RegExp(r'^tt\d+$');

  static final Map<String, ValueNotifier<TitleTranslation?>> _byId = {};
  static final Queue<(String, String)> _queue = Queue();
  static final Set<String> _asked = {};
  static int _running = 0;
  static int _failures = 0;
  static DateTime? _restUntil;
  static Timer? _saveTimer;
  static String _tag = 'en-US';

  /// Replaces the network in tests.
  @visibleForTesting
  static Future<TitleTranslation?> Function(String type, String id, String tag)
      fetch = _fetch;

  @visibleForTesting
  static Future<Directory> Function() directory = getApplicationSupportDirectory;

  /// The catalogs already speak the viewer's language when this is false.
  static bool get isNeeded => !_tag.startsWith('en');

  static Future<void> initialize() async {
    AppThemeService.locale.addListener(_onLanguageChanged);
    _tag = SystemLanguage.metadataTag;
    await _load();
  }

  static void _onLanguageChanged() {
    final tag = SystemLanguage.metadataTag;
    if (tag == _tag) return;
    // Titles are about to be cleared; saving them now would empty the new
    // language's file.
    _saveTimer?.cancel();
    _tag = tag;
    _asked.clear();
    _queue.clear();
    _failures = 0;
    _restUntil = null;
    for (final title in _byId.values) {
      title.value = null;
    }
    unawaited(_load());
  }

  /// The translation of a title, which starts null and arrives later. Asking
  /// is what fetches it, so only what is on screen is ever requested.
  static ValueListenable<TitleTranslation?> of(String type, String id) {
    final title = _byId.putIfAbsent(id, () => ValueNotifier(null));
    if (isNeeded &&
        title.value == null &&
        _imdbId.hasMatch(id) &&
        _asked.add(id)) {
      _queue.add((type == 'movie' ? 'movie' : 'series', id));
      // After the frame: this is called while building.
      scheduleMicrotask(_pump);
    }
    return title;
  }

  /// The translation of a title if there is one already, asking nobody.
  static TitleTranslation? known(String id) => _byId[id]?.value;

  static void _pump() {
    final rest = _restUntil;
    if (rest != null && DateTime.now().isBefore(rest)) return;
    while (_running < _atOnce && _queue.isNotEmpty) {
      final (type, id) = _queue.removeFirst();
      _running++;
      unawaited(_translate(type, id).whenComplete(() {
        _running--;
        _pump();
      }));
    }
  }

  static Future<void> _translate(String type, String id) async {
    final tag = _tag;
    try {
      final found = await fetch(type, id, tag);
      // The language may have been changed meanwhile.
      if (tag != _tag) return;
      _failures = 0;
      if (found == null) return;
      _byId[id]!.value = found;
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(seconds: 3), _save);
    } catch (e) {
      debugPrint('[TitleTranslations] $id not translated: $e');
      if (tag != _tag) return;
      // Asked again the next time it is on screen.
      _asked.remove(id);
      if (++_failures >= _maxFailures) {
        _failures = 0;
        _restUntil = DateTime.now().add(_rest);
        // Forgotten rather than left waiting: each is asked for again when it
        // is next on screen.
        _asked.removeAll([for (final (_, id) in _queue) id]);
        _queue.clear();
      }
    }
  }

  // ── Where it comes from ───────────────────────────────────────────────

  static Future<TitleTranslation?> _fetch(String type, String id, String tag) =>
      switch (TmdbSettings.effectiveApiKey) {
        final key? => _fetchFromTmdb(type, id, tag, key),
        null => _fetchFromAddon(type, id, tag),
      };

  static Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw http.ClientException('answered ${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  static Future<TitleTranslation?> _fetchFromTmdb(
    String type,
    String id,
    String tag,
    String key,
  ) async {
    final json = await _getJson(
      Uri.https('api.themoviedb.org', '/3/find/$id', {
        'api_key': key,
        'external_source': 'imdb_id',
        'language': tag,
      }),
    );
    final found = json[type == 'movie' ? 'movie_results' : 'tv_results'];
    if (found is! List || found.isEmpty) return null;
    final title = found.first as Map<String, dynamic>;
    return _read(title[type == 'movie' ? 'title' : 'name'], title['overview']);
  }

  static Uri _addonUri(String type, String id, String tag) {
    final config = Uri.encodeComponent(jsonEncode({'language': tag}));
    return Uri.parse('$_publicUrl/$config/meta/$type/$id.json');
  }

  static Future<TitleTranslation?> _fetchFromAddon(
    String type,
    String id,
    String tag,
  ) async {
    final meta = (await _getJson(_addonUri(type, id, tag)))['meta'];
    if (meta is! Map) return null;
    return _read(meta['name'], meta['description'], meta['genres']);
  }

  static TitleTranslation? _read(Object? name, Object? overview, [Object? genres]) {
    if (name is! String || name.trim().isEmpty) return null;
    return TitleTranslation(
      name: name.trim(),
      overview: overview is String ? overview.trim() : '',
      genres: genres is List ? [for (final g in genres) '$g'] : const [],
    );
  }

  /// [detail]'s episodes with their names and descriptions translated, or null
  /// when there is nothing better than what it has. Not stored: a long series
  /// is more text than every other title together.
  static Future<List<Video>?> episodes(MovieDetail detail) async {
    if (!isNeeded || !_imdbId.hasMatch(detail.id) || detail.videos.isEmpty) {
      return null;
    }
    try {
      final meta = (await _getJson(_addonUri('series', detail.id, _tag)))['meta'];
      final videos = (meta as Map?)?['videos'];
      if (videos is! List) return null;
      final byPlace = {
        for (final v in videos.whereType<Map<String, dynamic>>())
          (v['season'], v['episode']): v,
      };
      return [
        for (final v in detail.videos)
          switch (byPlace[(v.season, v.episode)]) {
            final found? => v.withTexts(
                title: (found['title'] ?? found['name']) as String?,
                overview: (found['overview'] ?? found['description']) as String?,
              ),
            null => v,
          },
      ];
    } catch (e) {
      debugPrint('[TitleTranslations] episodes of ${detail.id}: $e');
      return null;
    }
  }

  // ── What is kept ──────────────────────────────────────────────────────

  static Future<File> _file(String tag) async =>
      File(p.join((await directory()).path, 'titles_$tag.json'));

  static Future<void> _load() async {
    if (!isNeeded) return;
    final tag = _tag;
    try {
      final file = await _file(tag);
      if (!await file.exists()) return;
      final stored =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (tag != _tag) return;
      for (final MapEntry(:key, :value) in stored.entries) {
        _byId.putIfAbsent(key, () => ValueNotifier(null)).value ??=
            TitleTranslation.fromJson(value as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('[TitleTranslations] stored titles not read: $e');
    }
  }

  static Future<void> _save() async {
    final known = [
      for (final MapEntry(:key, :value) in _byId.entries)
        if (value.value case final title?) MapEntry(key, title.toJson()),
    ];
    final kept = known.skip(
      known.length > _maxStored ? known.length - _maxStored : 0,
    );
    try {
      final file = await _file(_tag);
      await file.writeAsString(jsonEncode(Map.fromEntries(kept)));
    } catch (e) {
      debugPrint('[TitleTranslations] titles not stored: $e');
    }
  }

  @visibleForTesting
  static Future<void> resetForTest({String tag = 'en-US'}) async {
    AppThemeService.locale.removeListener(_onLanguageChanged);
    _saveTimer?.cancel();
    _byId.clear();
    _queue.clear();
    _asked.clear();
    _failures = 0;
    _restUntil = null;
    _tag = tag;
    fetch = _fetch;
  }

  @visibleForTesting
  static Future<void> saveForTest() => _save();
  @visibleForTesting
  static Future<void> loadForTest() => _load();
}

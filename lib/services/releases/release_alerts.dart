import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/movie/movie.dart';
import '../addon/addon_manager.dart';
import '../my_list/my_list_service.dart';
import '../stream/stream_service.dart';
import 'release_service.dart';

/// A title that could not be played and now can.
class ReadyTitle {
  final Movie movie;
  final DateTime since;

  const ReadyTitle(this.movie, this.since);

  Map<String, dynamic> toJson() => {
        'id': movie.id,
        'type': movie.type,
        'name': movie.name,
        'poster': movie.poster,
        'year': movie.year,
        'base': movie.addonBaseUrl,
        'since': since.millisecondsSinceEpoch,
      };

  factory ReadyTitle.fromJson(Map<String, dynamic> json) => ReadyTitle(
        Movie(
          id: json['id'] as String,
          type: json['type'] as String,
          name: json['name'] as String,
          poster: json['poster'] as String?,
          year: json['year'] as String?,
          addonBaseUrl: json['base'] as String? ?? '',
        ),
        DateTime.fromMillisecondsSinceEpoch(json['since'] as int),
      );
}

/// What the viewer wants to be told about.
enum AlertScope { all, releases, watchlist, off }

/// Watches the newest releases and the user's watchlist, and records when the
/// installed addons start having one of them.
///
/// It runs when the app opens. There is no server behind it, so nothing can
/// be noticed while the app is closed; what appeared meanwhile is noticed the
/// next time.
abstract final class ReleaseAlerts {
  static const _key = 'release_alerts_v1';
  static const _interval = Duration(hours: 6);
  static const _historySize = 100;

  /// How many releases of each type are watched, and how many are asked for at
  /// once. Every one is a request to every addon.
  static const _watched = 15;
  static const _atOnce = 3;

  /// Titles that became playable, newest first.
  static final ValueNotifier<List<ReadyTitle>> ready = ValueNotifier(const []);

  /// How many of [ready] the viewer has not seen listed.
  static final ValueNotifier<int> unread = ValueNotifier(0);

  /// Ids no addon had the last time they were asked.
  static final ValueNotifier<Set<String>> waiting = ValueNotifier(const {});

  static const _scopeKey = 'release_alerts_scope';

  static final ValueNotifier<AlertScope> scope = ValueNotifier(AlertScope.all);

  static Future<void> setScope(AlertScope value) async {
    if (scope.value == value) return;
    scope.value = value;
    // The next check has other titles to look at.
    _lastCheck = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scopeKey, value.name);
    if (value == AlertScope.off) {
      // Nobody will ask again, so nobody can say these are still missing.
      waiting.value = const {};
      await _save();
      return;
    }
    await check();
  }

  static DateTime? _lastCheck;
  static String _lastAddons = '';
  static bool _isChecking = false;

  /// Finds out whether a title is playable. Tests replace it.
  @visibleForTesting
  static Future<bool?> Function(Movie movie) isAvailable = _askAddons;

  static Future<bool?> _askAddons(Movie movie) => StreamService.isAvailable(
        type: movie.type,
        // A series is there when its first episode is.
        id: movie.type == 'series' ? '${movie.id}:1:1' : movie.id,
      );

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final wanted = prefs.getString(_scopeKey);
    scope.value = AlertScope.values.firstWhere(
      (s) => s.name == wanted,
      orElse: () => AlertScope.all,
    );
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      ready.value = [
        for (final e in json['ready'] as List)
          ReadyTitle.fromJson(e as Map<String, dynamic>),
      ];
      waiting.value = (json['waiting'] as List).cast<String>().toSet();
      unread.value = json['unread'] as int? ?? 0;
      _lastAddons = json['addons'] as String? ?? '';
      _lastCheck = DateTime.fromMillisecondsSinceEpoch(json['checked'] as int);
    } catch (e) {
      debugPrint('[ReleaseAlerts] stored state not read: $e');
    }
  }

  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'ready': [for (final r in ready.value) r.toJson()],
        'waiting': waiting.value.toList(),
        'unread': unread.value,
        'addons': _lastAddons,
        'checked': (_lastCheck ?? DateTime(2000)).millisecondsSinceEpoch,
      }),
    );
  }

  static Future<void> markRead() async {
    if (unread.value == 0) return;
    unread.value = 0;
    await _save();
  }

  /// Asks the addons again, unless it was done a short while ago with the same
  /// addons. Never throws: nothing waits on it.
  static Future<void> check() async {
    if (_isChecking ||
        scope.value == AlertScope.off ||
        !StreamService.hasStreamAddons) {
      return;
    }
    final addons = [
      for (final a in AddonManager.instance.activeStreamAddons) a.manifest.id,
    ].join(',');
    final last = _lastCheck;
    if (addons == _lastAddons &&
        last != null &&
        DateTime.now().difference(last) < _interval) {
      return;
    }
    _isChecking = true;
    try {
      final [films, series] = await Future.wait([
        ReleaseService.load('movie'),
        ReleaseService.load('series'),
      ]);
      await update([
        if (scope.value != AlertScope.releases) ..._watchlist(),
        if (scope.value != AlertScope.watchlist) ...[
          ...films.latest.take(_watched),
          ...series.latest.take(_watched),
        ],
      ]);
      _lastAddons = addons;
      _lastCheck = DateTime.now();
      await _save();
    } catch (e) {
      debugPrint('[ReleaseAlerts] check failed: $e');
    } finally {
      _isChecking = false;
    }
  }

  static Iterable<Movie> _watchlist() => MyListService.items.value
      .where((i) => i.isWatchlist && (i.imdbId ?? '').startsWith('tt'))
      .take(_watched)
      .map(
        (i) => Movie(
          id: i.imdbId!,
          name: i.title,
          poster: i.poster,
          year: i.year?.toString(),
          type: i.type == 'movie' ? 'movie' : 'series',
          addonBaseUrl: '',
        ),
      );

  /// Compares each of [titles] with what was known of it. Only one that was
  /// missing before is news: the first look at a title already there is not.
  @visibleForTesting
  static Future<void> update(List<Movie> titles) async {
    final missing = {...waiting.value};
    final fresh = <ReadyTitle>[];
    final queue = {for (final m in titles) m.id: m}.values.toList();
    for (var i = 0; i < queue.length; i += _atOnce) {
      await Future.wait([
        for (final movie in queue.skip(i).take(_atOnce))
          isAvailable(movie).then((available) {
            if (available == null) return;
            if (!available) {
              missing.add(movie.id);
            } else if (missing.remove(movie.id)) {
              fresh.add(ReadyTitle(movie, DateTime.now()));
            }
          }),
      ]);
    }
    // Only what is still watched is kept, or the set would grow for ever.
    waiting.value = missing.intersection({for (final m in queue) m.id});
    if (fresh.isEmpty) return;
    ready.value = [...fresh, ...ready.value].take(_historySize).toList();
    unread.value += fresh.length;
  }

  @visibleForTesting
  static void resetForTest() {
    ready.value = const [];
    unread.value = 0;
    scope.value = AlertScope.all;
    waiting.value = const {};
    _lastCheck = null;
    _lastAddons = '';
    isAvailable = _askAddons;
  }
}

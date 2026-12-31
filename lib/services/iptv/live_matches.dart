import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/iptv/live_channel.dart';
import '../../models/iptv/live_match.dart';
import 'live_guide.dart';
import 'live_tv.dart';

/// The matches of the next days, and which channel of Live TV shows each.
///
/// The list comes from the same place as the channels
/// (`scripts/partidos.py`). Who shows a match is read from the channels' own
/// guide, so nothing is promised that no channel has announced.
abstract final class LiveMatches {
  static const _freshFor = Duration(minutes: 30);

  /// How far ahead the guide reaches: past this, no channel is known yet.
  static const guideReach = Duration(hours: 24);

  static final ValueNotifier<List<LiveMatch>> matches = ValueNotifier(const []);

  /// Set when the list could not be had, and there is none from before.
  static final ValueNotifier<bool> failed = ValueNotifier(false);

  static DateTime? _loadedAt;
  static Future<void>? _loading;

  static bool get isLoading => _loading != null;

  static Future<void> load() {
    final last = _loadedAt;
    if (last != null && DateTime.now().difference(last) < _freshFor) {
      return Future.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static Future<void> _load() async {
    failed.value = false;
    final json = await LiveTv.fetch('partidos.json');
    if (json != null) {
      try {
        matches.value = parse(json);
        _loadedAt = DateTime.now();
      } catch (e) {
        debugPrint('[LiveMatches] unreadable: $e');
      }
    }
    failed.value = _loadedAt == null;
  }

  @visibleForTesting
  static List<LiveMatch> parse(String json) => [
    for (final row in (jsonDecode(json) as Map)['matches'] as List)
      LiveMatch.fromRow(row as List),
  ];

  /// Those of [sport] (empty: any) that answer [query] and are not over.
  static List<LiveMatch> find({
    String sport = '',
    String query = '',
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    final asked = LiveGuide.wordsOf(query);
    return [
      for (final m in matches.value)
        if (!m.isOverAt(now) &&
            (sport.isEmpty || m.sport == sport) &&
            asked.every(
              LiveGuide.searchKey('${m.title} ${m.league} ${m.sport}').hasStart,
            ))
          m,
    ];
  }

  // ── Where to watch ────────────────────────────────────────────────────

  static Map<String, List<LiveChannel>> _shownOn = const {};
  static (List<LiveMatch>, List<LiveChannel>, int)? _shownFor;

  /// The channels that announce [match] at its time, best first.
  static List<LiveChannel> channelsOf(LiveMatch match) {
    final state = (
      matches.value,
      LiveTv.channels.value,
      LiveGuide.revision.value,
    );
    // Worked out for every match at once, and again only when a list changes.
    if (_shownFor != state) {
      _shownFor = state;
      _shownOn = _lookUp();
    }
    return _shownOn[match.id] ?? const [];
  }

  static Map<String, List<LiveChannel>> _lookUp() {
    final wanted = [
      for (final m in matches.value)
        if (m.isTimed && m.home.isNotEmpty)
          (
            m,
            [..._teamWords(m.home), ..._teamWords(m.away)],
            LiveGuide.searchKey('${m.title} ${m.league}'),
          ),
    ];
    final found = <String, List<LiveChannel>>{};
    for (final channel in LiveTv.channels.value) {
      LiveGuide.forEachProgram(channel, (program, key) {
        for (final (match, words, own) in wanted) {
          final lead = match.start.difference(program.start).inMinutes;
          // From an hour and a quarter of build-up to a late start.
          if (lead > 75 || lead < -15 || !program.stop.isAfter(match.start)) {
            continue;
          }
          final sport = program.sport;
          if (sport.isNotEmpty && sport != match.sport) continue;
          if (!words.every((w) => key.contains(' $w '))) continue;
          if (_another.any((w) => key.contains(' $w ') && !own.contains(' $w '))) {
            continue;
          }
          final on = found[match.id] ??= [];
          if (!on.contains(channel)) on.add(channel);
        }
      });
    }
    return found;
  }

  /// Says the programme is not this match, but an old one or another team's.
  static const _another = {
    'femenino', 'femenina', 'women', 'womens', 'feminino', 'u17', 'u19', //
    'u20', 'u21', 'u23', 'sub', 'juvenil', 'youth', 'resumen', 'highlights',
    'replay', 'repeticion', 'classic', 'clasicos', 'previa', 'preview',
  };

  /// What a guide may leave out of a club's name.
  static const _clubWords = {
    'cf', 'cd', 'ud', 'sd', 'rcd', 'ac', 'as', 'sc', 'ss', 'ssc', 'afc', //
    'club', 'sk', 'bc', 'bk', 'fk', 'sv', 'deportivo', 'baloncesto',
    'basketbol',
  };

  static List<String> _teamWords(String team) {
    final words = LiveGuide.wordsOf(team);
    final telling = [
      for (final w in words)
        if (!_clubWords.contains(w)) w,
    ];
    return telling.isEmpty ? words : telling;
  }
}

extension on String {
  /// Whether a word of this key starts with [word].
  bool hasStart(String word) => contains(' $word');
}

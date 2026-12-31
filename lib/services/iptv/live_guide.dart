import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/iptv/live_channel.dart';
import '../../utils/search/relevance_scorer.dart';
import 'live_tv.dart';

/// What is on each channel now and in the next hours, and a search through it.
///
/// Guides come one file per country, when something of that country is on
/// screen. A search asks for all of them.
abstract final class LiveGuide {
  static const _freshFor = Duration(hours: 1);

  /// Bumped when a guide arrives.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static final Map<String, List<GuideProgram>> _schedules = {};
  static final Map<String, List<String>> _keys = {};
  static final Map<String, DateTime> _askedAt = {};

  static bool _isDue(String country) {
    final last = _askedAt[country];
    return last == null || DateTime.now().difference(last) > _freshFor;
  }

  static Future<void> ensure(Iterable<String> countries) async {
    final due = countries.toSet().where(_isDue).toList();
    if (due.isEmpty) return;
    for (final country in due) {
      _askedAt[country] = DateTime.now();
    }
    await Future.wait(due.map(_load));
  }

  static Future<void> ensureAll() =>
      ensure({for (final c in LiveTv.channels.value) c.country});

  static Future<void> _load(String country) async {
    final json = await LiveTv.fetch('guia/$country.json');
    if (json == null) {
      // Tried again in a while, not at every row that scrolls by.
      _askedAt[country] = DateTime.now().subtract(
        _freshFor - const Duration(minutes: 2),
      );
      return;
    }
    try {
      publish(await compute(parse, json));
    } catch (e) {
      debugPrint('[LiveGuide] $country unreadable: $e');
    }
  }

  @visibleForTesting
  static void publish(ParsedGuide guide) {
    _schedules.addAll(guide.schedules);
    _keys.addAll(guide.keys);
    revision.value++;
  }

  @visibleForTesting
  static void clear() {
    _schedules.clear();
    _keys.clear();
    _askedAt.clear();
  }

  static DateTime _time(Object? minutes) =>
      DateTime.fromMillisecondsSinceEpoch((minutes! as num).toInt() * 60000);

  @visibleForTesting
  static ParsedGuide parse(String json) {
    final channels = (jsonDecode(json) as Map)['channels'] as Map;
    final schedules = <String, List<GuideProgram>>{};
    final keys = <String, List<String>>{};
    for (final MapEntry(:key, :value) in channels.entries) {
      final programs = [
        for (final p in value as List)
          GuideProgram(
            start: _time(p[0]),
            stop: _time(p[1]),
            title: '${p[2]}',
            description: '${p[3]}',
            sport: '${p[4]}',
          ),
      ];
      schedules['$key'] = programs;
      keys['$key'] = [
        for (final p in programs)
          searchKey('${p.title} ${p.description} ${p.sport}'),
      ];
    }
    return ParsedGuide(schedules, keys);
  }

  /// What is left of [channel]'s running order, on air first.
  static List<GuideProgram> scheduleOf(LiveChannel channel, {DateTime? at}) {
    final now = at ?? DateTime.now();
    return [
      for (final p in _schedules[channel.id] ?? const <GuideProgram>[])
        if (p.stop.isAfter(now)) p,
    ];
  }

  static GuideProgram? nowOn(LiveChannel channel, {DateTime? at}) {
    final now = at ?? DateTime.now();
    for (final p in _schedules[channel.id] ?? const <GuideProgram>[]) {
      if (p.isOnAt(now)) return p;
    }
    return null;
  }

  /// Every programme of [channel], with the words it is searched by.
  static void forEachProgram(
    LiveChannel channel,
    void Function(GuideProgram program, String key) visit,
  ) {
    final programs = _schedules[channel.id];
    final keys = _keys[channel.id];
    if (programs == null || keys == null) return;
    for (var i = 0; i < programs.length; i++) {
      visit(programs[i], keys[i]);
    }
  }

  /// The sport of [program]: its own, or else its channel's.
  static String sportOf(GuideProgram program, LiveChannel channel) =>
      program.sport.isNotEmpty ? program.sport : channel.sport;

  // ── Search ────────────────────────────────────────────────────────────

  /// Programmes that answer [query], on air first.
  ///
  /// Every word has to be there, in any order, language or common nickname:
  /// "barça-madrid" finds "Real Madrid vs FC Barcelona". One wrong letter is
  /// forgiven when nothing matches as typed. When nothing has all the words,
  /// those with some of them come instead, and `exact` is false.
  static ({List<(GuideProgram, LiveChannel)> items, bool exact}) search(
    String query, {
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    final asked = wordsOf(query);
    if (asked.isEmpty) return (items: const [], exact: true);
    var found = _match(asked, now, all: true, loose: false);
    if (found.isEmpty) found = _match(asked, now, all: true, loose: true);
    final exact = found.isNotEmpty;
    if (!exact && asked.length > 1) {
      found = _match(asked, now, all: false, loose: false);
    }
    return (
      items: [for (final f in found.take(80)) (f.$1, f.$2)],
      exact: exact || found.isEmpty,
    );
  }

  static List<(GuideProgram, LiveChannel, int)> _match(
    List<String> asked,
    DateTime now, {
    required bool all,
    required bool loose,
  }) {
    final found = <(GuideProgram, LiveChannel, int, int)>[];
    var order = 0;
    for (final channel in LiveTv.channels.value) {
      order++;
      final keys = _keys[channel.id];
      if (keys == null) continue;
      final programs = _schedules[channel.id]!;
      for (var i = 0; i < keys.length; i++) {
        if (!programs[i].stop.isAfter(now)) continue;
        var hits = 0;
        for (final word in asked) {
          if (_has(keys[i], word, loose: loose)) hits++;
        }
        if (all ? hits == asked.length : hits > 0) {
          found.add((programs[i], channel, hits, order));
        }
      }
    }
    int rank(GuideProgram p) => p.isOnAt(now) ? 0 : 1;
    found.sort((a, b) {
      var by = b.$3.compareTo(a.$3);
      if (by == 0) by = rank(a.$1).compareTo(rank(b.$1));
      if (by == 0 && rank(a.$1) == 1) by = a.$1.start.compareTo(b.$1.start);
      // Someone after "fútbol" means the sport before a cartoon about it.
      int sporty(GuideProgram p) => p.sport.isEmpty ? 1 : 0;
      if (by == 0) by = sporty(a.$1).compareTo(sporty(b.$1));
      return by != 0 ? by : a.$4.compareTo(b.$4);
    });
    return [for (final f in found) (f.$1, f.$2, f.$3)];
  }

  /// [word] at the start of one in [key]: enough while typing.
  static bool _has(String key, String word, {required bool loose}) {
    if (key.contains(' $word')) {
      return word.length > 2 || key.contains(' $word ');
    }
    return loose &&
        word.length >= 5 &&
        key.split(' ').any((other) => _oneApart(word, other));
  }

  static bool _oneApart(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    while (i < a.length && i < b.length && a[i] == b[i]) {
      i++;
    }
    var x = a.length, y = b.length;
    while (x > i && y > i && a[x - 1] == b[y - 1]) {
      x--;
      y--;
    }
    return x - i <= 1 && y - i <= 1;
  }

  /// The words of a query that say something.
  static List<String> wordsOf(String query) => searchKey(query)
      .split(' ')
      .where((w) => w.isNotEmpty && !_small.contains(w))
      .toList();

  /// [text] in lowercase words between spaces, with every name of a thing
  /// turned into one of them.
  static String searchKey(String text) {
    // Before normalizing, which would glue "barça-madrid" together.
    final clean = RelevanceScorer.normalize(text.replaceAll(_symbols, ' '));
    return ' ${clean.replaceAllMapped(_names, (m) => _aliases[m[0]]!)} ';
  }

  static final _symbols = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
  static const _small = {
    'vs', 'v', 'contra', 'de', 'del', 'la', 'el', 'los', 'las', 'the', 'of', //
    'and', 'y', 'e', 'en', 'in', 'partido', 'match', 'game', 'ver', 'a', 'fc',
  };

  static final _names = RegExp(
    '\\b(?:${(_aliases.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})\\b',
  );
  static final Map<String, String> _aliases = {
    for (final MapEntry(key: one, value: names) in const {
      'barcelona': ['fc barcelona', 'barca', 'fcb'],
      'atletico madrid': ['atleti', 'atletico de madrid'],
      'paris saint germain': ['psg'],
      'manchester united': ['man united', 'man utd'],
      'manchester city': ['man city'],
      'futbol': ['soccer', 'futebol', 'footy'],
      'boxeo': ['boxing', 'boxe'],
      'tenis': ['tennis'],
      'cricket': ['criquet'],
      'voleibol': ['volleyball'],
      'ciclismo': ['cycling'],
      'baloncesto': ['basketball', 'basquetbol', 'basket'],
      'beisbol': ['baseball'],
      'billar': ['billiards', 'billiard', 'snooker'],
      'lucha': ['wrestling'],
      'formula 1': ['f1', 'formula one', 'formula uno'],
      'motos': ['motogp', 'motociclismo'],
      'carreras': ['racing', 'motor'],
      'mundial': ['world cup', 'copa mundial', 'copa del mundo', 'copa do mundo'],
      'champions league': ['liga de campeones', 'champions'],
      'cuartos': ['quarter finals', 'quarter final', 'quarterfinal', 'quarterfinals'],
      'semifinal': ['semi finals', 'semi final', 'semifinals'],
      'noticias': ['news', 'noticiero', 'noticiario', 'informativo', 'informativos', 'telediario'],
      'alemania': ['germany', 'deutschland'],
      'brasil': ['brazil'],
      'espana': ['spain'],
      'francia': ['france'],
      'inglaterra': ['england'],
      'italia': ['italy'],
      'japon': ['japan'],
      'marruecos': ['morocco'],
      'noruega': ['norway'],
      'paises bajos': ['netherlands', 'holanda', 'holland'],
      'estados unidos': ['united states', 'usa', 'eeuu', 'ee uu'],
      'suecia': ['sweden'],
      'suiza': ['switzerland'],
      'sudafrica': ['south africa'],
      'corea': ['korea'],
      'belgica': ['belgium'],
      'croacia': ['croatia'],
      'dinamarca': ['denmark'],
      'escocia': ['scotland'],
      'gales': ['wales'],
      'polonia': ['poland'],
      'camerun': ['cameroon'],
      'tailandia': ['thailand'],
    }.entries) ...{
      for (final name in names) name: one,
      // Itself too, so "champions league" is not read as "champions" + league.
      one: one,
    },
  };
}

/// A guide read off the main thread: its programmes, and how to search them.
class ParsedGuide {
  final Map<String, List<GuideProgram>> schedules;
  final Map<String, List<String>> keys;

  const ParsedGuide(this.schedules, this.keys);
}

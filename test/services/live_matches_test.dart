import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/iptv/live_channel.dart';
import 'package:playtorriomov/models/iptv/live_match.dart';
import 'package:playtorriomov/services/iptv/live_guide.dart';
import 'package:playtorriomov/services/iptv/live_matches.dart';
import 'package:playtorriomov/services/iptv/live_tv.dart';

final _now = DateTime(2027, 1, 2, 12);

int _at(num hours) =>
    _now.add(Duration(minutes: (hours * 60).round())).millisecondsSinceEpoch ~/
    60000;

LiveMatch _match(
  String id,
  num hours,
  String home,
  String away, {
  String sport = 'futbol',
  String league = 'LaLiga',
}) => LiveMatch.fromRow([id, _at(hours), 1, sport, league, home, away, '']);

/// Whether a channel announcing [title] from [from] to [to] is found for
/// Real Madrid – Barcelona at 21:00, nine hours from now.
bool _isFound(String title, {num from = 9, num to = 11, String sport = ''}) {
  LiveGuide.publish(
    LiveGuide.parse(
      jsonEncode({
        'channels': {
          'a': [
            [_at(from), _at(to), title, '', sport],
          ],
        },
      }),
    ),
  );
  return LiveMatches.channelsOf(LiveMatches.matches.value.first).isNotEmpty;
}

void main() {
  setUp(() {
    LiveTv.show([
      const LiveChannel(id: 'a', name: 'A', urls: ['https://a/1']),
    ]);
    LiveMatches.matches.value = [
      _match('1', 9, 'Real Madrid', 'FC Barcelona'),
      _match('2', 9, 'Atlético Madrid', 'Getafe CF'),
      _match('3', -1, 'Lakers', 'Celtics', sport: 'baloncesto', league: 'NBA'),
    ];
  });
  tearDown(() {
    LiveTv.show(const []);
    LiveGuide.clear();
    LiveMatches.matches.value = const [];
  });

  test('a channel that announces the match at its time shows it', () {
    expect(_isFound('LaLiga: Real Madrid vs Barcelona'), isTrue);
    expect(_isFound('FC Barcelona - Real Madrid', sport: 'futbol'), isTrue);
    expect(_isFound('Real Madrid - Barça', from: 8), isTrue);
  });

  test('another match, hour, sport or team is not it', () {
    expect(_isFound('LaLiga: Real Madrid vs Getafe'), isFalse);
    expect(_isFound('Real Madrid vs Barcelona', from: 3, to: 5), isFalse);
    expect(_isFound('Real Madrid vs Barcelona', from: 3, to: 12), isFalse);
    expect(_isFound('Real Madrid - Barcelona', sport: 'baloncesto'), isFalse);
    expect(_isFound('Real Madrid - Barcelona Femenino'), isFalse);
    expect(_isFound('Resumen: Real Madrid - Barcelona'), isFalse);
  });

  test('is found by team, however it is written', () {
    List<String> find(String query, {String sport = ''}) => [
      for (final m in LiveMatches.find(query: query, sport: sport, at: _now))
        m.id,
    ];
    expect(find('Barça'), ['1']);
    expect(find('barça-madrid'), ['1']);
    expect(find('atleti'), ['2']);
    expect(find('laliga'), ['1', '2']);
    expect(find('', sport: 'baloncesto'), ['3']);
    expect(find('sevilla'), isEmpty);
  });

  test('leaves the list when it is over', () {
    final late = _now.add(const Duration(hours: 3));
    expect([for (final m in LiveMatches.find(at: late)) m.id], ['1', '2']);
  });

  test('a day without an hour is the same day everywhere', () {
    final midnight = DateTime.utc(2027, 3, 12).millisecondsSinceEpoch ~/ 60000;
    final race = LiveMatch.fromRow([
      '9', midnight, 0, 'motor', 'Fórmula 1', '', '', 'Bahrain Grand Prix', //
    ]);
    expect(race.start, DateTime(2027, 3, 12));
    expect(race.title, 'Bahrain Grand Prix');
    expect(race.isOnAt(DateTime(2027, 3, 12, 15)), isFalse);
    expect(race.isOverAt(DateTime(2027, 3, 12, 15)), isFalse);
  });
}

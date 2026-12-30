import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/iptv/live_channel.dart';
import 'package:playtorriomov/services/iptv/hardcoded_channels.dart';
import 'package:playtorriomov/services/iptv/live_guide.dart';
import 'package:playtorriomov/services/iptv/live_tv.dart';

final _now = DateTime(2026, 12, 30, 12);

int _at(int hours) =>
    _now.add(Duration(hours: hours)).millisecondsSinceEpoch ~/ 60000;

LiveChannel _channel(
  String id,
  String name, {
  String country = 'US',
  String language = 'en',
  String sport = '',
  bool local = false,
}) => LiveChannel(
  id: id,
  name: name,
  country: country,
  language: language,
  sport: sport,
  isLocalOnly: local,
  urls: ['https://$id/1', 'https://$id/2'],
);

List<String> _find(String query) => [
  for (final (p, c) in LiveGuide.search(query, at: _now).items)
    '${c.name}: ${p.title}',
];

void main() {
  setUp(() {
    LiveTv.show([
      _channel('box', 'Boxeo TV', sport: 'contacto'),
      _channel('gen', 'General'),
      _channel('mudo', 'Sin guia'),
    ]);
    LiveGuide.publish(
      LiveGuide.parse(
        jsonEncode({
          'channels': {
            'box': [
              [_at(-3), _at(-1), 'Real Madrid vs FC Barcelona (old)', '', 'futbol'],
              [_at(-1), _at(1), 'LaLiga: Real Madrid vs FC Barcelona', '', 'futbol'],
              [_at(1), _at(2), 'Canelo vs Crawford', 'Boxing night', ''],
            ],
            'gen': [
              [_at(-1), _at(1), 'Germany v Brazil | FIFA World Cup', '', 'futbol'],
              [_at(1), _at(3), 'Formula 1: Monza', '', 'motor'],
              [_at(3), _at(5), 'FC Barcelona vs Getafe', '', 'futbol'],
            ],
          },
        }),
      ),
    );
  });
  tearDown(() {
    LiveTv.show(const []);
    LiveGuide.clear();
  });

  test('finds a match by its teams, even on a boxing channel', () {
    for (final query in [
      'Barça-Madrid', 'madrid barcelna', 'barcelona vs real madrid', //
      'BARCA madrid', 'madr barc',
    ]) {
      expect(
        _find(query).firstOrNull,
        'Boxeo TV: LaLiga: Real Madrid vs FC Barcelona',
        reason: query,
      );
    }
  });

  test('a finished programme is not an answer', () {
    expect(_find('madrid barcelona'), hasLength(1));
  });

  test('understands other languages and names', () {
    expect(_find('alemania brasil'), ['General: Germany v Brazil | FIFA World Cup']);
    expect(_find('f1'), ['General: Formula 1: Monza']);
    expect(_find('mundial'), ['General: Germany v Brazil | FIFA World Cup']);
    expect(_find('boxeo'), ['Boxeo TV: Canelo vs Crawford']);
  });

  test('on air comes first, and near misses are said to be so', () {
    expect(_find('barcelona'), [
      'Boxeo TV: LaLiga: Real Madrid vs FC Barcelona',
      'General: FC Barcelona vs Getafe',
    ]);
    final near = LiveGuide.search('barcelona sevilla', at: _now);
    expect(near.exact, isFalse);
    expect(near.items, isNotEmpty);
    expect(LiveGuide.search('curling', at: _now).items, isEmpty);
  });

  test("a programme's sport is its own before its channel's", () {
    final box = LiveTv.channels.value.first;
    final [now, next] = LiveGuide.scheduleOf(box, at: _now);
    expect(LiveGuide.sportOf(now, box), 'futbol');
    expect(LiveGuide.sportOf(next, box), 'contacto');
  });

  test('a favorite is found again, and opens on every address it has', () {
    final channel = LiveTv.channels.value.first.asChannel;
    expect(HardcodedChannels.byId(channel.id)?.name, 'Boxeo TV');
    expect(HardcodedChannels.byId('box'), isNull);
    final hits = LiveTv.of(channel)!.hits;
    expect([for (final h in hits) h.streamUrl], ['https://box/1', 'https://box/2']);
    // One id: the player reads them as spares, not as other channels.
    expect({for (final h in hits) h.stream.streamId}, hasLength(1));
  });

  test("the viewer's language and country lead, what will not play trails", () {
    final list = LiveTv.arrange(
      [
        _channel('us', 'us'),
        _channel('ar', 'ar', country: 'AR', language: 'es'),
        _channel('es-only', 'x', country: 'ES', language: 'es', local: true),
        _channel('mx', 'mx', country: 'MX', language: 'es'),
      ],
      language: 'es',
      country: 'MX',
    );
    expect([for (final c in list) c.id], ['mx', 'ar', 'us', 'es-only']);
  });

  test('a 24/7 channel is in its theme and among the 24/7 ones', () {
    final [cartoon, old] = LiveTv.parse(
      '{"channels":[["a","Inazuma","","ES","es","animacion","",720,95,0,["https://a"],1],'
      '["b","B","","ES","es","series","",720,95,0,["https://b"]]]}',
    );
    expect(cartoon.isIn('animacion'), isTrue);
    expect(cartoon.isIn(LiveChannel.nonStop), isTrue);
    expect(cartoon.isIn('deportes'), isFalse);
    // A list from before there was such a thing.
    expect(old.isNonStop, isFalse);
  });
}

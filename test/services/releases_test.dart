import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/services/releases/release_alerts.dart';
import 'package:playtorriomov/services/releases/release_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Movie _movie(String id, {String? released, String? year, double popularity = 5}) =>
    Movie.fromJson({
      'id': id,
      'name': id,
      'released': released,
      'releaseInfo': year,
      'popularity': popularity,
    }, '');

void main() {
  final now = DateTime(2026, 12, 29);

  test('releases go by the day they came out, newest first', () {
    final (:latest, :upcoming) = ReleaseService.sort([
      _movie('old', released: '1995-06-16T00:00:00.000Z'),
      _movie('new', released: '2026-12-25T00:00:00.000Z'),
      _movie('obscure', released: '2026-12-28T00:00:00.000Z', popularity: 0.2),
      _movie('undated', year: '2026'),
      _movie('next year', year: '2027'),
      _movie('february', released: '2027-02-05T00:00:00.000Z'),
      _movie('new', released: '2026-12-25T00:00:00.000Z'),
    ], now);
    expect(latest.map((m) => m.id), ['new', 'old']);
    expect(upcoming.map((m) => m.id), ['february', 'next year']);
  });

  group('alerts', () {
    late Map<String, bool?> addons;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ReleaseAlerts.resetForTest();
      ReleaseAlerts.isAvailable = (m) async => addons[m.id];
    });
    tearDown(ReleaseAlerts.resetForTest);

    final titles = [_movie('a'), _movie('b'), _movie('c'), _movie('d')];

    test('only a title that was missing before is news', () async {
      addons = {'a': true, 'b': false, 'c': false, 'd': false};
      await ReleaseAlerts.update(titles);
      expect(ReleaseAlerts.ready.value, isEmpty);
      expect(ReleaseAlerts.waiting.value, {'b', 'c', 'd'});

      addons = {'a': true, 'b': true, 'c': false, 'd': false};
      await ReleaseAlerts.update(titles);
      expect(ReleaseAlerts.ready.value.single.movie.id, 'b');
      expect(ReleaseAlerts.unread.value, 1);

      await ReleaseAlerts.update(titles);
      expect(ReleaseAlerts.ready.value, hasLength(1), reason: 'told once');
    });

    test('an addon that does not answer changes nothing', () async {
      addons = {'a': true, 'b': false};
      await ReleaseAlerts.update(titles);
      addons = {};
      await ReleaseAlerts.update(titles);
      expect(ReleaseAlerts.waiting.value, {'b'});
      addons = {'a': true, 'b': false};
      await ReleaseAlerts.update(titles);
      expect(ReleaseAlerts.ready.value, isEmpty);
    });

    test('turned off, nothing is said to be missing, and it stays off',
        () async {
      addons = {'a': false};
      await ReleaseAlerts.update(titles);
      await ReleaseAlerts.setScope(AlertScope.off);
      expect(ReleaseAlerts.waiting.value, isEmpty);

      ReleaseAlerts.resetForTest();
      await ReleaseAlerts.initialize();
      expect(ReleaseAlerts.scope.value, AlertScope.off);
      expect(ReleaseAlerts.waiting.value, isEmpty);
    });

    test('the history survives being stored', () {
      final stored = ReadyTitle.fromJson(
        ReadyTitle(_movie('x', year: '2026'), now).toJson(),
      );
      expect(stored.movie.id, 'x');
      expect(stored.movie.year, '2026');
      expect(stored.since, now);
    });
  });
}

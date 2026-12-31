import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/utils/search/smart_search.dart';

Movie _movie(String name, int year) => Movie(
      id: '$name $year',
      name: name,
      year: '$year',
      type: 'movie',
      addonBaseUrl: '',
    );

void main() {
  test('a number at the end is read as a part, a name is not', () {
    void check(String query, String base, int? part) {
      final read = SmartSearch.splitPart(query);
      expect((read.base, read.part), (base, part), reason: query);
    }

    check('shrek 2', 'shrek', 2);
    check('El padrino parte dos', 'El padrino', 2);
    check('rocky IV', 'rocky', 4);
    check('dune part one', 'dune', 1);
    check('Blade Runner 2049', 'Blade Runner 2049', null);
    check('1917', '1917', null);
    check('los otros dos', 'los otros dos', null);
  });

  final rings = [
    _movie('The Lord of the Rings: The Return of the King', 2003),
    _movie('The Lord of the Rings', 1978),
    _movie('The Lord of the Rings: The Two Towers', 2002),
    _movie('The Lord of the Rings Symphony', 2002),
  ];
  final first = _movie('The Lord of the Rings: The Fellowship of the Ring', 2001);

  test('a number picks by release, leaving out what is not a part', () async {
    final found = await SmartSearch.run(
      'el señor de los anillos 2',
      (_) async => [first, ...rings],
    );
    expect(found.take(3).map((m) => m.year), ['2002', '2001', '2003']);
    expect(found.first.name, endsWith('Two Towers'));
    expect(found, hasLength(5), reason: 'nothing is hidden, only moved down');
  });

  test('a title that ends in a number is not taken for a part', () async {
    final found = await SmartSearch.run('apollo 13', (query) async => [
          _movie('Apollo 13', 1995),
          _movie('Apollo 18', 2011),
        ]);
    expect(found.first.name, 'Apollo 13');
  });

  test('the main question failing is a failure, the extra ones are not',
      () async {
    await expectLater(
      SmartSearch.run('shrek 2', (_) async => throw Exception('down')),
      throwsException,
    );
    final found = await SmartSearch.run(
      'shrek 2',
      (query) async => query == 'shrek 2'
          ? [_movie('Shrek 2', 2004)]
          : throw Exception('down'),
    );
    expect(found.single.name, 'Shrek 2');
  });

  test('a title written in one word is not buried under its namesakes',
      () async {
    final found = await SmartSearch.run('prime time', (_) async => [
          _movie('Prime Time', 2021),
          _movie('Primetime', 2026),
          for (final year in [1977, 2008, 1960, 2015]) _movie('Prime Time', year),
        ]);
    expect(found.take(2).map((m) => m.year), ['2021', '2026']);
    expect(found, hasLength(6));
  });

  test('a late sequel goes before old films of the same name', () async {
    final found = await SmartSearch.run('avatar', (_) async => [
          _movie('Avatar', 2009),
          _movie('Avatar: Fire and Ash', 2025),
          _movie('Avatar: The Way of Water', 2022),
          _movie('Tomorrow Never Dies', 1997),
          _movie('Avatar', 1916),
        ]);
    expect(found.take(3).map((m) => m.year), ['2009', '2025', '2022']);
  });

  test('words the catalog does not know are let go, not the search', () async {
    final found = await SmartSearch.run(
      'prime time robert pattinson',
      (q) async => switch (q) {
        'prime time robert' => [_movie('Robert', 2015)],
        'prime time' => [_movie('Primetime', 2026)],
        _ => [],
      },
    );
    expect(found.single.name, 'Primetime');
    expect(
      await SmartSearch.run('zzzz yyyy', (_) async => []),
      isEmpty,
    );
  });
}

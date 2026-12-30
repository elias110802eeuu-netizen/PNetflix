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
}

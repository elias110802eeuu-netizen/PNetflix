import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/utils/genre_names.dart';

void main() {
  test('a genre is found however the addon writes it', () {
    expect(GenreNames.find('Sci-Fi', ['Drama', 'Science Fiction']),
        'Science Fiction');
    expect(GenreNames.find('Sci-Fi', ['Drama', 'Ciencia ficción']),
        'Ciencia ficción');
    expect(GenreNames.find('Action', ['Action & Adventure', 'Drama']),
        'Action & Adventure');
    expect(GenreNames.find('Adventure', ['Action & Adventure', 'Aventura']),
        'Aventura');
    expect(GenreNames.find('Action', ['أكشن']), 'أكشن');
  });

  test('years, languages and periods are not genres', () {
    expect(GenreNames.find('Action', ['2026', '2025']), isNull);
    expect(GenreNames.find('Drama', ['English', 'Arabic', 'Hindi']), isNull);
    expect(GenreNames.find('Drama', ['Day', 'Week']), isNull);
    expect(GenreNames.find('Biography', ['Drama', 'Comedy']), isNull);
  });
}

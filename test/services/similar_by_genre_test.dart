import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/services/metadata/similar_by_genre.dart';

Movie _movie(String id, List<String> genres, {String? poster = 'p'}) =>
    Movie.fromJson({'id': id, 'name': id, 'genres': genres, 'poster': poster}, '');

void main() {
  test('the more genres in common the earlier, and never the title itself', () {
    final ranked = SimilarByGenre.rank(
      [
        _movie('comedy', ['Comedy']),
        _movie('self', ['Comedy', 'Crime']),
        _movie('both', ['Drama', 'Crime', 'Comedy']),
        _movie('crime', ['Crime']),
        _movie('both', ['Drama', 'Crime', 'Comedy']),
        _movie('no poster', ['Comedy', 'Crime'], poster: null),
      ],
      id: 'self',
      genres: ['Comedy', 'Crime'],
    );
    expect(ranked.map((m) => m.id), ['both', 'comedy', 'crime']);
  });

  test('only this year and the last are too new to have been compared', () {
    final now = DateTime(2026, 12, 30);
    expect(SimilarByGenre.isTooNew(2026, now), isTrue);
    expect(SimilarByGenre.isTooNew(2025, now), isTrue);
    expect(SimilarByGenre.isTooNew(2024, now), isFalse);
    expect(SimilarByGenre.isTooNew(null, now), isFalse);
  });
}

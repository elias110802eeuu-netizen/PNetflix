import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/services/taste/famous_titles.dart';
import 'package:playtorriomov/services/taste/taste_service.dart';
import 'package:playtorriomov/widgets/home/taste_mural.dart';
import 'package:shared_preferences/shared_preferences.dart';

Movie _movie(String id) =>
    Movie(id: id, name: id, type: 'movie', addonBaseUrl: '');

List<String> _genresOf(String id) =>
    famousTitles.firstWhere((t) => t.id == id).genres;

void main() {
  test('the picker offers at least fifty distinct titles of both types', () {
    expect(famousTitles.length, greaterThanOrEqualTo(50));
    expect(famousTitles.map((t) => t.id).toSet(), hasLength(famousTitles.length));
    expect(famousTitles.map((t) => t.type).toSet(), {'movie', 'series'});
    expect(famousTitles.every((t) => t.genres.isNotEmpty), isTrue);
  });

  test('horror picks make Horror the strongest genre, not Drama', () {
    // The Shining, Get Out, The Conjuring.
    final weights = TasteService.genreWeights(
      ['tt0081505', 'tt5052448', 'tt1457767'].map(_genresOf),
    );
    final top = weights.entries.reduce((a, b) => a.value >= b.value ? a : b);
    expect(top.key, 'Horror');
  });

  test('a title under two liked genres beats one under either', () {
    final ranked = TasteService.rank([
      (weight: 2, titles: [_movie('a'), _movie('both')]),
      (weight: 1.5, titles: [_movie('b'), _movie('both')]),
    ]);
    expect(ranked.first.id, 'both');
    expect(ranked.map((m) => m.id).toSet(), {'a', 'b', 'both'});
  });

  test('what was picked or seen is not suggested back', () {
    final ranked = TasteService.rank(
      [(weight: 1, titles: [_movie('seen'), _movie('new')])],
      exclude: {'seen'},
    );
    expect(ranked.single.id, 'new');
  });

  test('picks and the skipped state survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    await TasteService.initialize();
    expect(TasteService.asked, isFalse);
    expect(await TasteService.suggestions('movie'), isEmpty);

    await TasteService.save({'tt0068646'});
    TasteService.picks.value = const {};
    TasteService.asked = false;
    await TasteService.initialize();
    expect(TasteService.asked, isTrue);
    expect(TasteService.picks.value, {'tt0068646'});
  });

  test('the mural fills its grid with no holes or overlaps', () {
    for (final (columns, rows) in [(3, 5), (5, 3), (8, 3), (3, 1), (7, 4)]) {
      final covered = <(int, int)>[];
      for (final cell in muralCells(columns, rows)) {
        for (var c = 0; c < cell.span; c++) {
          for (var r = 0; r < cell.span; r++) {
            covered.add((cell.column + c, cell.row + r));
          }
        }
      }
      expect(covered, hasLength(columns * rows), reason: '$columns x $rows');
      expect(covered.toSet(), hasLength(columns * rows));
      expect(covered.every((c) => c.$1 < columns && c.$2 < rows), isTrue);
    }
  });
}

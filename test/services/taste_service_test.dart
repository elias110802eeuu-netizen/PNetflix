import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/services/taste/famous_titles.dart';
import 'package:playtorriomov/services/taste/taste_service.dart';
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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/services/taste/familiar_origin.dart';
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
      (genre: 'A', weight: 2, titles: [_movie('a'), _movie('both')]),
      (genre: 'B', weight: 1.5, titles: [_movie('b'), _movie('both')]),
    ]);
    expect(ranked.first.id, 'both');
    expect(ranked.map((m) => m.id).toSet(), {'a', 'b', 'both'});
  });

  test('what was picked or seen is not suggested back', () {
    final ranked = TasteService.rank(
      [(genre: 'A', weight: 1, titles: [_movie('seen'), _movie('new')])],
      exclude: {'seen'},
    );
    expect(ranked.single.id, 'new');
  });

  test('being in many catalogs of a genre does not make a title better', () {
    final ranked = TasteService.rank([
      (genre: 'A', weight: 1, titles: [_movie('everywhere')]),
      (genre: 'A', weight: 1, titles: [_movie('everywhere')]),
      (genre: 'A', weight: 1, titles: [_movie('everywhere')]),
      (genre: 'B', weight: 2, titles: [_movie('liked')]),
    ]);
    expect(ranked.first.id, 'liked');
  });

  test('a title with an id for each addon is suggested once', () {
    Movie dune(String id, {String? country}) => Movie(
          id: id,
          name: 'Dune: Part Two',
          year: '2024',
          type: 'movie',
          addonBaseUrl: '',
          country: country,
        );
    final catalogs = [
      (
        genre: 'A',
        weight: 1.0,
        titles: [dune('tmdb:1'), dune('tt1', country: 'United States')],
      ),
    ];
    expect(TasteService.rank(catalogs).single.country, 'United States');
    expect(
      TasteService.rank(
        catalogs,
        exclude: {TasteService.titleKey('Dune - Part Two', '2024-')!},
      ),
      isEmpty,
    );
    expect(TasteService.titleKey('Dune', null), isNull);

    Movie show(String id, String? year) => Movie(
        id: id, name: 'Fargo', year: year, type: 'series', addonBaseUrl: '');
    int count(List<Movie> titles) =>
        TasteService.rank([(genre: 'A', weight: 1, titles: titles)]).length;
    expect(count([show('a', '2014-'), show('b', null)]), 1);
    expect(count([show('a', '2014-'), show('b', '2015')]), 1);
    expect(count([show('a', '2014-'), show('b', '1996')]), 2);
  });

  test('titles from where the viewer never watches are left out', () async {
    Movie from(String id, String? country) => Movie(
          id: id,
          name: id,
          type: 'movie',
          addonBaseUrl: '',
          country: country,
        );
    final asked = <String>[];
    final kept = await TasteService.keepFamiliar(
      [
        from('indian', 'India'),
        from('unsaid indian', null),
        from('home', 'United States, India'),
        from('unsaid', null),
      ],
      FamiliarOrigin('es'),
      (movie) async {
        asked.add(movie.id);
        return movie.id == 'unsaid indian' ? 'India' : null;
      },
    );
    expect(kept.map((m) => m.id), ['home', 'unsaid']);
    expect(asked, ['unsaid indian', 'unsaid']);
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

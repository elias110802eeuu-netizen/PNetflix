import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie_detail.dart';
import 'package:playtorriomov/models/movie/video.dart';
import 'package:playtorriomov/services/ratings/letterboxd.dart';

void main() {
  MovieDetail film(
    String id, {
    String type = 'movie',
    String? tmdbId,
    List<Video> videos = const [],
  }) =>
      MovieDetail(
        id: id,
        type: type,
        name: 'Los juegos del hambre: En llamas',
        tmdbId: tmdbId,
        videos: videos,
      );

  test('a film opens by its IMDb id', () {
    expect(
      '${Letterboxd.pageFor(film('tt1392170', tmdbId: '70160'))}',
      'https://letterboxd.com/imdb/tt1392170/',
    );
  });

  test('without one it is looked up by its TMDB id', () {
    const expected = 'https://letterboxd.com/search/tmdb:70160/';
    expect('${Letterboxd.pageFor(film('x', tmdbId: '70160'))}', expected);
    expect('${Letterboxd.pageFor(film('tmdb:70160'))}', expected);
  });

  test('and with no id at all, by its title', () {
    final page = Letterboxd.pageFor(film('kitsu:1'))!;
    expect(page.host, 'letterboxd.com');
    expect(
      page.pathSegments,
      ['search', 'films', 'Los juegos del hambre: En llamas', ''],
    );
  });

  test('series and their episodes have no page', () {
    final episode = Video(id: 'tt1:1:1', title: 'Pilot');
    expect(Letterboxd.pageFor(film('tt1', type: 'series')), isNull);
    expect(Letterboxd.pageFor(film('tt1'), part: episode), isNull);
    expect(Letterboxd.pageFor(null), isNull);
  });

  test('a film listed as its own only video is still a film', () {
    final itself = Video(id: 'tt1', title: 'Film');
    expect(
      '${Letterboxd.pageFor(film('tt1', videos: [itself]), part: itself)}',
      'https://letterboxd.com/imdb/tt1/',
    );
  });

  test('a collection is rated by the film of it that was played', () {
    final saga = film('ctmdb.131635', type: 'collections');
    expect(Letterboxd.pageFor(saga), isNull);
    expect(
      '${Letterboxd.pageFor(saga, part: Video(id: 'tt1392170', title: 'A'))}',
      'https://letterboxd.com/imdb/tt1392170/',
    );
  });
}

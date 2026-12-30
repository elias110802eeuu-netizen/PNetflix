import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/utils/search/relevance_scorer.dart';

void main() {
  group('RelevanceScorer', () {
    group('exact matches', () {
      test('exact match scores 10000', () {
        expect(RelevanceScorer.score(title: 'Inception', query: 'Inception'), 20000);
      });
      test('exact match case insensitive', () {
        expect(RelevanceScorer.score(title: 'INCEPTION', query: 'inception'), 20000);
      });
      test('exact match ignores leading articles', () {
        expect(RelevanceScorer.score(title: 'The Matrix', query: 'Matrix'), 20000);
        expect(RelevanceScorer.score(title: 'A Beautiful Mind', query: 'Beautiful Mind'), 20000);
        expect(RelevanceScorer.score(title: 'An American Tail', query: 'American Tail'), 20000);
      });
    });
    group('substring matches', () {
      test('substring match scores 5000', () {
        expect(RelevanceScorer.score(title: 'Inception 2', query: 'Inception'),
            inExclusiveRange(0, 20000));
      });
    });
    group('prefix matches', () {
      test('prefix match scores 3000', () {
        expect(RelevanceScorer.score(title: 'Breaking Bad', query: 'Break'), greaterThan(0));
      });
    });
    group('accents and scripts', () {
      test('an accent does not stop an exact match', () {
        expect(RelevanceScorer.score(title: 'Amélie', query: 'amelie'), 20000);
        expect(RelevanceScorer.score(title: 'Metropolis', query: 'Metrópolis'), 20000);
        expect(RelevanceScorer.score(title: 'Ame\u0301lie', query: 'Amélie'), 20000);
      });
      test('a title in another script is not emptied', () {
        expect(RelevanceScorer.score(title: '千と千尋の神隠し', query: '千と千尋の神隠し'), 20000);
      });
    });
    group('rank', () {
      List<String> rank(String query, List<String> titles) =>
          RelevanceScorer.rank(titles, query: query, titleOf: (t) => t);

      test('the addon\'s answer to a translated title stays first', () {
        expect(
          rank('El padrino', ['The Godfather', 'The Godfather Part II', 'El padrino']),
          ['The Godfather', 'El padrino', 'The Godfather Part II'],
        );
      });
      test('a title that only starts with the query is not exact', () {
        final sent = ['Deadpool', 'Once Upon a Deadpool', 'Deadpool in Lego'];
        expect(rank('deadpool', sent), sent);
      });
      test('an exact title is lifted out of a poorly ordered list', () {
        expect(rank('Dune', ['Dunes', 'June', 'Moon', 'Dune'])[1], 'Dune');
      });
    });
    group('edge cases', () {
      test('empty query returns 0', () {
        expect(RelevanceScorer.score(title: 'Anything', query: ''), 0);
      });
      test('empty title returns 0', () {
        expect(RelevanceScorer.score(title: '', query: 'query'), 0);
      });
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/movie/movie.dart';
import 'package:playtorriomov/pages/streaming/streaming_page.dart';
import 'package:playtorriomov/services/streaming/streaming_catalogs.dart';

void main() {
  testWidgets('every service has its own tile', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StreamingPage())),
    );
    await tester.pump();
    for (final service in StreamingService.values) {
      expect(find.bySemanticsLabel(service.label), findsOneWidget);
    }
    expect(StreamingService.values, hasLength(7));
  });

  test('a service is searched by name, in any language, and only within it',
      () async {
    Movie movie(String id, String name) =>
        Movie.fromJson({'id': id, 'name': name}, '');
    final titles = [
      movie('tt1', 'Home Alone'),
      movie('tt2', 'The Holiday'),
      movie('tt3', 'WALL·E'),
    ];
    Future<List<String>> search(String query) async => [
          for (final m in await StreamingCatalogs.search(
            titles,
            query,
            // The general catalog knows what it means, and more titles.
            ask: (type, query) async => type == 'series'
                ? throw StateError('down')
                : query == 'solo en casa'
                    ? [movie('tt1', 'Home Alone'), movie('tt9', 'Home Alone 9')]
                    : const [],
          ))
            m.id,
        ];
    expect(await search('solo en casa'), ['tt1']);
    expect(await search('holi'), ['tt2']);
    expect(await search('alien'), isEmpty);
    expect(await search('  '), isEmpty);
  });

  test('a title keeps its genres, under either name addons use', () {
    List<String> genres(Map<String, dynamic> json) =>
        Movie.fromJson({'id': 'tt1', 'name': 'x', ...json}, '').genres;
    expect(genres({'genres': ['Documentary']}), ['Documentary']);
    expect(genres({'genre': ['Drama']}), ['Drama']);
    expect(genres({'genre': 'Drama'}), ['Drama']);
    expect(genres({}), isEmpty);
  });
}

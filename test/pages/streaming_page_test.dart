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
    expect(StreamingService.values, hasLength(6));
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

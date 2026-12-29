import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/pages/taste/taste_gate.dart';
import 'package:playtorriomov/services/taste/famous_titles.dart';
import 'package:playtorriomov/services/taste/taste_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TasteService.initialize();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: TasteGate(child: Text('the app'))),
    );
    await tester.pump();
  }

  testWidgets('three picks open the app and are kept', (tester) async {
    await open(tester);
    expect(find.text('the app'), findsNothing);
    expect(find.text('Pick 3 more'), findsOneWidget);

    for (final title in famousTitles.take(3)) {
      await tester.tap(find.bySemanticsLabel('${title.name}, ${title.year}'));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Continue (3)'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('the app'), findsOneWidget);
    expect(
      TasteService.picks.value,
      famousTitles.take(3).map((t) => t.id).toSet(),
    );
  });

  testWidgets('skipping opens the app and does not ask again', (tester) async {
    await open(tester);
    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('the app'), findsOneWidget);
    expect(TasteService.asked, isTrue);

    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text('the app'), findsOneWidget);
  });
}

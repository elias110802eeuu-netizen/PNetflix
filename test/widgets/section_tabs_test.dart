import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/utils/hub_controller.dart';
import 'package:playtorriomov/widgets/common/nav_menu_button.dart';
import 'package:playtorriomov/widgets/common/section_tabs.dart';

void main() {
  setUp(() => HubController.instance.setMediaSection('home'));

  Future<void> pump(WidgetTester tester, {VoidCallback? onSettings}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const SectionTabs(),
            NavMenuButton(onSettingsTap: onSettings ?? () {}),
          ],
        ),
      ),
    ));
  }

  testWidgets('only the main sections have a tab', (tester) async {
    await pump(tester);
    for (final label in ['All', 'Films', 'Series', 'Streaming']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in ['Anime', 'Live TV', 'Profile']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('a tab switches the section', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Series'));
    expect(HubController.instance.mediaSection, 'series');
  });

  testWidgets('the menu opens a secondary section, which then has a tab',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime'));
    await tester.pumpAndSettle();
    expect(HubController.instance.mediaSection, 'anime');
    expect(find.text('Anime'), findsOneWidget);

    await tester.tap(find.text('Films'));
    await tester.pumpAndSettle();
    expect(find.text('Anime'), findsNothing);
  });

  testWidgets('Settings is in the menu', (tester) async {
    var opened = false;
    await pump(tester, onSettings: () => opened = true);
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });
}

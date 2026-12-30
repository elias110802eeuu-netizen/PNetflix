import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/main.dart' show navigatorKey;
import 'package:playtorriomov/pages/hub/section_page.dart';
import 'package:playtorriomov/utils/hub_controller.dart';
import 'package:playtorriomov/widgets/common/glass_back_button.dart';
import 'package:playtorriomov/widgets/common/nav_menu_button.dart';
import 'package:playtorriomov/widgets/common/section_tabs.dart';

void main() {
  setUp(() => HubController.instance.setMediaSection('home'));

  Future<void> pump(WidgetTester tester, {VoidCallback? onSettings}) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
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

  testWidgets('the menu opens a section on its own page and back returns',
      (tester) async {
    HubController.instance.setMediaSection('series');
    await pump(tester);
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    // The menu closes first and only then runs its action.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SectionPage), findsOneWidget);
    expect(HubController.instance.mediaSection, 'series',
        reason: 'the tabs underneath are left alone');

    await tester.tap(find.byType(GlassBackButton).first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SectionPage), findsNothing);
    expect(find.text('Series'), findsOneWidget);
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

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:playtorriomov/pages/settings/guide_settings_page.dart';
import 'package:playtorriomov/services/tv_mode_service.dart';
import 'package:playtorriomov/widgets/common/open_page.dart';

void main() {
  Future<void> pump(WidgetTester tester, String language) async {
    tester.view
      ..physicalSize = const Size(360, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const GuideSettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'es', 'pt', 'ar']) {
    testWidgets('every topic opens on a phone with large text ($language)', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, language);
      final topics = find.byType(ExpansionTile);
      expect(topics, findsNWidgets(4));
      for (var i = 3; i >= 0; i--) {
        await tester.tap(
          find.descendant(of: topics.at(i), matching: find.byType(ListTile)),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(FilledButton), findsNWidgets(3));
    });
  }

  testWidgets('a television shows the site as a code', (tester) async {
    TvModeService.isTv.value = true;
    addTearDown(() => TvModeService.isTv.value = false);
    await pump(tester, 'en');
    await tester.tap(find.text('AllDebrid, for advanced users'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Open alldebrid.com'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PhoneCodeDialog), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneCodeDialog), findsNothing);
  });
}

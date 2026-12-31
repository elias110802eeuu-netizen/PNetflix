import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:playtorriomov/models/addon/addon.dart';
import 'package:playtorriomov/pages/search/search_page.dart';
import 'package:playtorriomov/services/addon/addon_manager.dart';
import 'package:playtorriomov/services/metadata/metadata_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A catalog like the default one: its search answers carry no rating, which
/// is only on each title's own page.
const _ratings = {'tt1': '7.2', 'tt2': '5.1'};

http.Client _catalog() => MockClient((request) async {
  final path = Uri.decodeComponent(request.url.path);
  if (path.contains('/meta/')) {
    final id = path.split('/').last.replaceAll('.json', '');
    return http.Response(
      jsonEncode({
        'meta': {
          'id': id,
          'type': 'movie',
          'name': id,
          'imdbRating': _ratings[id],
        },
      }),
      200,
    );
  }
  if (path.contains('/catalog/movie/')) {
    // The default catalog knows one more than the addon.
    final isDefault = request.url.host == 'v3-cinemeta.strem.io';
    return http.Response(
      jsonEncode({
        'metas': [
          {'id': 'tt1', 'type': 'movie', 'name': 'Good One'},
          {'id': 'tt2', 'type': 'movie', 'name': 'Bad One'},
          if (isDefault) {'id': 'tt3', 'type': 'movie', 'name': 'Famous One'},
        ],
      }),
      200,
    );
  }
  return http.Response('{}', 404);
});

Future<void> _pumpPage(
  WidgetTester tester, {
  bool listsOnly = false,
}) async {
  final addon = InstalledAddon(
    baseUrl: 'https://addon.test',
    manifest: AddonManifest(
      id: 'test',
      name: 'Test',
      version: '1',
      resources: const ['catalog', 'meta'],
      types: const ['movie'],
      idPrefixes: const [],
      catalogs: [
        AddonCatalog(type: 'movie', id: 'top', supportsSearch: !listsOnly),
      ],
    ),
  );
  SharedPreferences.setMockInitialValues({
    'installed_addons_v4': jsonEncode([addon.toJson()]),
    'starter_addon_v1': true,
  });
  MetadataService.clearCache();
  AddonManager.instance.resetForTest();
  await AddonManager.instance.initialize();

  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SearchPage(),
    ),
  );
  await tester.pump();
}

/// Lets the typing pause pass and the answers arrive.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

bool _isFieldFocused(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus;

void main() {
  testWidgets('results that arrive while typing leave the keyboard open', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await _pumpPage(tester);
      await tester.enterText(find.byType(TextField), 'good');
      await _settle(tester);
      expect(find.text('Good One'), findsOneWidget);
      expect(_isFieldFocused(tester), isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      // Deleting searches again.
      await tester.enterText(find.byType(TextField), 'goo');
      await _settle(tester);
      expect(find.text('Good One'), findsOneWidget);
      expect(_isFieldFocused(tester), isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    }, _catalog);
  });

  testWidgets('a confirmed search hands the focus to the results', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await _pumpPage(tester);
      await tester.enterText(find.byType(TextField), 'good');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      expect(find.text('Good One'), findsOneWidget);
      expect(_isFieldFocused(tester), isFalse);
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(focused.findAncestorWidgetOfExactType<ListView>(), isNotNull);
    }, _catalog);
  });

  testWidgets('a minimum rating keeps the titles that have it', (tester) async {
    await http.runWithClient(() async {
      await _pumpPage(tester);
      await tester.enterText(find.byType(TextField), 'good');
      await _settle(tester);
      expect(find.text('Bad One'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.star_rounded).first);
      await _settle(tester);
      await tester.tap(find.text('★ 6+').last);
      await _settle(tester);
      expect(find.text('Good One'), findsOneWidget);
      expect(find.text('Bad One'), findsNothing);

      // None is that good: said as such, with the way back.
      await tester.tap(find.byIcon(Icons.star_rounded).first);
      await _settle(tester);
      await tester.tap(find.text('★ 8+').last);
      await _settle(tester);
      expect(find.text('The filters hide every result.'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await _settle(tester);
      expect(find.text('Bad One'), findsOneWidget);
    }, _catalog);
  });

  testWidgets('an addon with a small collection does not hide the rest', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await _pumpPage(tester);
      await tester.enterText(find.byType(TextField), 'one');
      await _settle(tester);
      expect(find.text('Famous One'), findsOneWidget);
      // What the addon found is not repeated.
      expect(find.text('Good One'), findsOneWidget);
    }, _catalog);
  });

  testWidgets('addons that only list leave the search to the default catalog', (
    tester,
  ) async {
    final asked = <String>{};
    final catalog = _catalog();
    await http.runWithClient(
      () async {
        await _pumpPage(tester, listsOnly: true);
        await tester.enterText(find.byType(TextField), 'good');
        await _settle(tester);
        expect(find.text('Good One'), findsOneWidget);
        expect(asked, {'v3-cinemeta.strem.io'});
        // Asked, not installed.
        expect(AddonManager.instance.addons, hasLength(1));
        expect(AddonManager.instance.activeSearchAddons, isEmpty);
      },
      () => MockClient((request) async {
        if (request.url.path.contains('/catalog/')) asked.add(request.url.host);
        return http.Response.fromStream(
          await catalog.send(http.Request(request.method, request.url)),
        );
      }),
    );
  });
}

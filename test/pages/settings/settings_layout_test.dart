import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:playtorriomov/l10n/app_localizations_en.dart';
import 'package:playtorriomov/pages/settings/advanced_settings_page.dart';
import 'package:playtorriomov/pages/settings/privacy_settings_page.dart';
import 'package:playtorriomov/pages/settings/settings_page.dart';
import 'package:playtorriomov/pages/settings/video_player_settings_page.dart';
import 'package:playtorriomov/services/p2p/p2p_settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first page is for everybody; what needs explaining is in Advanced, and
/// nothing is in both.
void main() {
  final l10n = AppLocalizationsEn();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: page,
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the technical pages are only in Advanced', (tester) async {
    final technical = [
      l10n.settingsCategoryDebrid,
      l10n.settingsCategoryConnect,
      l10n.settingsCategorySources,
      l10n.settingsVideoEngine,
      l10n.homeRowsTitle,
      l10n.liveTvSettingsTitle,
      l10n.settingsCloudBackup,
    ];
    await show(tester, const SettingsPage());
    expect(find.text(l10n.settingsAdvanced), findsOneWidget);
    for (final title in technical) {
      expect(find.text(title), findsNothing, reason: title);
    }
    await show(tester, const AdvancedSettingsPage());
    for (final title in technical) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('quality and preload are for everybody, decoders are not',
      (tester) async {
    await show(tester, const VideoPlayerSettingsPage());
    expect(find.text(l10n.videoSectionQuality), findsOneWidget);
    expect(find.text(l10n.videoPreloadTitle), findsOneWidget);
    expect(find.text(l10n.videoBufferCustomLabel), findsNothing);
    expect(find.text(l10n.videoSectionDecoders), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await show(tester, const VideoPlayerSettingsPage(isEngine: true));
    expect(find.text(l10n.videoSectionDecoders), findsOneWidget);
    expect(find.text(l10n.videoPreloadTitle), findsNothing);
    expect(find.text(l10n.videoSectionQuality), findsNothing);
  });

  testWidgets('P2P can be turned off', (tester) async {
    addTearDown(() => P2pSettingsService.isP2pEnabled.value = true);
    await show(tester, const PrivacySettingsPage());
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(P2pSettingsService.isP2pEnabled.value, isFalse);
  });
}

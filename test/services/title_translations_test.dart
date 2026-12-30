import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/locale/system_language.dart';
import 'package:playtorriomov/services/theme/app_theme_service.dart';
import 'package:playtorriomov/services/titles/title_translations.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('titles');
    TitleTranslations.directory = () async => temp;
  });
  tearDown(() async {
    await TitleTranslations.resetForTest();
    AppThemeService.locale.value = null;
    SystemLanguage.debugDeviceLocale = null;
    await temp.delete(recursive: true);
  });

  test('each Spanish gets its own titles, and every country its Spanish', () {
    for (final (device, tag, app) in [
      (const Locale('es', 'ES'), 'es-ES', const Locale('es')),
      (const Locale('es', 'MX'), 'es-MX', const Locale('es', '419')),
      (const Locale('es', 'AR'), 'es-MX', const Locale('es', '419')),
      (const Locale('en', 'GB'), 'en-US', const Locale('en')),
    ]) {
      SystemLanguage.debugDeviceLocale = device;
      expect(SystemLanguage.metadataTag, tag);
      expect(
        AppThemeService.resolveLocale(device, AppLocalizations.supportedLocales),
        app,
      );
    }
  });

  test('the chosen language is kept with its region', () async {
    await AppThemeService.setLocale(const Locale('es', '419'));
    AppThemeService.locale.value = null;
    await AppThemeService.initialize();
    expect(AppThemeService.locale.value, const Locale('es', '419'));
  });

  test('a title is asked for once, shown when it arrives, and stored',
      () async {
    await TitleTranslations.resetForTest(tag: 'es-MX');
    var asked = 0;
    TitleTranslations.fetch = (type, id, tag) async {
      asked++;
      return const TitleTranslation(name: 'Mi pobre angelito', overview: 'o');
    };
    final title = TitleTranslations.of('movie', 'tt0099785');
    TitleTranslations.of('movie', 'tt0099785');
    expect(title.value, isNull);
    await pumpEventQueue();
    expect(title.value!.name, 'Mi pobre angelito');
    expect(asked, 1);

    await TitleTranslations.saveForTest();
    await TitleTranslations.resetForTest(tag: 'es-MX');
    await TitleTranslations.loadForTest();
    expect(TitleTranslations.of('movie', 'tt0099785').value!.name,
        'Mi pobre angelito');
  });

  test('nothing is asked for in English', () async {
    await TitleTranslations.resetForTest();
    TitleTranslations.fetch = (_, __, ___) async => fail('asked');
    TitleTranslations.of('movie', 'tt0099785');
    await pumpEventQueue();
  });

  test('a service that is down is left alone', () async {
    await TitleTranslations.resetForTest(tag: 'es-ES');
    var asked = 0;
    TitleTranslations.fetch = (_, __, ___) async {
      asked++;
      throw const SocketException('down');
    };
    for (var i = 0; i < 40; i++) {
      TitleTranslations.of('movie', 'tt$i');
    }
    await pumpEventQueue();
    expect(asked, lessThan(12));
  });
}

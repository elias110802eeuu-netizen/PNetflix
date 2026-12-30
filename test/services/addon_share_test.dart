import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations_es.dart';
import 'package:playtorriomov/services/addon/addon_share.dart';

void main() {
  test('what one sends, the other can paste whole', () {
    const base = 'https://addon.example.com/lang=es|quality=1080';
    final l10n = AppLocalizationsEs();
    final message = l10n.addonsShareMessage(
      'Pelis',
      l10n.settingsCategoryAddons,
      l10n.addonsAdd,
      AddonShare.linkOf(base),
    );
    expect(AddonShare.linksIn(message), ['$base/manifest.json']);
  });

  test('finds the links in any message, once each', () {
    expect(
      AddonShare.linksIn(
        'Mira (https://a.com/manifest.json), stremio://b.com/manifest.json. '
        'Otra vez: https://a.com/manifest.json!',
      ),
      ['https://a.com/manifest.json', 'stremio://b.com/manifest.json'],
    );
    expect(AddonShare.linksIn(' a.com/manifest.json '), ['a.com/manifest.json']);
    expect(AddonShare.linksIn('hola, ¿qué tal?'), isEmpty);
    expect(AddonShare.linksIn(''), isEmpty);
  });

  test('warns of a link with settings in it, not of a plain one', () {
    for (final own in [
      'https://a.com/realdebrid=ABC123',
      'https://a.com/eyJkZWJyaWQiOiJhYmMxMjMifQ',
      'https://a.com/3f2504e0-4f89-11d3-9a0c-0305e82c3301',
      'https://a.com/x?key=1',
    ]) {
      expect(AddonShare.carriesSettings(own), isTrue, reason: own);
    }
    for (final plain in [
      'https://v3-cinemeta.strem.io',
      'https://caching.stremio.net/publicdomainmovies.now.sh',
      'https://opensubtitles-v3.strem.io',
    ]) {
      expect(AddonShare.carriesSettings(plain), isFalse, reason: plain);
    }
  });
}

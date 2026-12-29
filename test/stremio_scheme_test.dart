@Tags(['network'])
library;

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/addon/addon_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllowAllHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _AllowAllHttpOverrides();

  test('AddonManager accepts stremio:// URLs', () async {
    // A stored empty set, so the default addon is not already installed.
    SharedPreferences.setMockInitialValues({'installed_addons_v4': '[]'});
    final manager = AddonManager.instance..resetForTest();
    await manager.initialize();

    final addon =
        await manager.addAddon('stremio://v3-cinemeta.strem.io/manifest.json');

    expect(addon.baseUrl, 'https://v3-cinemeta.strem.io');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/updater/app_updater_service.dart';

void main() {
  final assets = [
    {'name': 'a.apk', 'url': 'https://api/1', 'browser_download_url': 'https://web/1'},
  ];

  test('with a key, files come through the API', () {
    final got = AppUpdaterService.reachableAssets(assets, 'k');
    expect(got.single['browser_download_url'], 'https://api/1');
  });

  test('without one, the public address stays', () {
    final got = AppUpdaterService.reachableAssets(assets, null);
    expect(got.single['browser_download_url'], 'https://web/1');
  });
}

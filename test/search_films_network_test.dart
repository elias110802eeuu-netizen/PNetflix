@Tags(['network'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/addon/addon_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllowAllHttpOverrides extends HttpOverrides {}

/// The app's own search against the live default catalog: each title has to
/// be the first result of its row.
const _films = {
  // Old
  'Metrópolis': 'tt0017136',
  'Casablanca': 'tt0034583',
  'Lo que el viento se llevó': 'tt0031381',
  'Psicosis': 'tt0054215',
  'El padrino': 'tt0068646',
  // Not so old
  'Cadena perpetua': 'tt0111161',
  'Titanic': 'tt0120338',
  'Matrix': 'tt0133093',
  'Amelie': 'tt0211915',
  'El laberinto del fauno': 'tt0457430',
  'El caballero oscuro': 'tt0468569',
  'Origen': 'tt1375666',
  // Other countries
  'Los siete samuráis': 'tt0047478',
  'Ladrón de bicicletas': 'tt0040522',
  'La vida es bella': 'tt0118799',
  'El viaje de Chihiro': 'tt0245429',
  'Relatos salvajes': 'tt3011894',
  // New
  'Coco': 'tt2380307',
  'Parásitos': 'tt6751668',
  'spiderman no way home': 'tt10872600',
  'Dune': 'tt1160419',
  'Oppenheimer': 'tt15398776',
};

const _series = {
  'La casa de papel': 'tt6468322',
  'Breaking Bad': 'tt0903747',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _AllowAllHttpOverrides();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    AddonManager.instance.resetForTest();
    await AddonManager.instance.initialize();
  });

  for (final (type, titles) in [('movie', _films), ('series', _series)]) {
    for (final MapEntry(key: title, value: id) in titles.entries) {
      test('$title is the first $type found', () async {
        final sections = await AddonManager.instance.searchAll(title);
        final row = sections.firstWhere((s) => s.contentType == type);
        expect(row.movies.first.id, id, reason: row.movies.first.name);
      });
    }
  }
}

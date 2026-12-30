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

/// What is typed, and the ids that must open the row, in order.
const _sagas = {
  'los juegos del hambre': ['tt1392170', 'tt1951264', 'tt1951265', 'tt1951266'],
  'the hunger games': ['tt1392170', 'tt1951264', 'tt1951265', 'tt1951266'],
  'juegos del ambre': ['tt1392170', 'tt1951264'],
  'los juegos del hambre 2': ['tt1951264'],
  'hunger games 3': ['tt1951265'],
  'juegos del hambre parte 2': ['tt1951266'],
  'los juegos del hambre en llamas': ['tt1951264', 'tt1392170'],
  'el señor de los anillos': ['tt0120737', 'tt0167261', 'tt0167260'],
  'señor de los anillos 2': ['tt0167261'],
  'harry potter 3': ['tt0304141'],
  'volver al futuro 2': ['tt0096874', 'tt0088763', 'tt0099088'],
  'toy story 3': ['tt0435761', 'tt0114709', 'tt0120363'],
  'shrek 2': ['tt0298148', 'tt0126029'],
  'el padrino 2': ['tt0071562', 'tt0068646'],
  'godfather part two': ['tt0071562', 'tt0068646'],
  'los vengadores': ['tt0848228', 'tt2395427', 'tt4154756', 'tt4154796'],
  'rapidos y furiosos 5': ['tt1596343'],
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

  for (final MapEntry(key: query, value: ids) in _sagas.entries) {
    test('"$query" opens with the right films', () async {
      final sections = await AddonManager.instance.searchAll(query);
      final films = sections.firstWhere((s) => s.contentType == 'movie').movies;
      expect(
        films.take(ids.length).map((m) => m.id),
        ids,
        reason: films.take(8).map((m) => '${m.name} ${m.year}').join(' | '),
      );
    });
  }
}

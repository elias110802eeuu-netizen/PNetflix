import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/taste/familiar_origin.dart';
import 'package:playtorriomov/services/taste/famous_titles.dart';

void main() {
  test('home is the language of the viewer, and English', () {
    final spanish = FamiliarOrigin('es');
    expect(spanish.has('Spain', 'x'), isTrue);
    expect(spanish.has('Mexico, Chile', 'x'), isTrue);
    expect(spanish.has('United Kingdom', 'x'), isTrue);
    expect(spanish.has('India', 'x'), isFalse);
    expect(spanish.has('Egypt', 'x'), isFalse);
    expect(FamiliarOrigin('ar').has('Egypt', 'x'), isTrue);
    expect(FamiliarOrigin('hi').has('India', 'x'), isTrue);
  });

  test('one title watched from a place lets in the rest of its language', () {
    final viewer = FamiliarOrigin('es', seen: ['Saudi Arabia, France']);
    expect(viewer.has('Egypt', 'x'), isTrue);
    expect(viewer.has('France', 'x'), isFalse);
    expect(viewer.has('India', 'x'), isFalse);
  });

  test('a film made together with home says nothing of the other', () {
    final viewer = FamiliarOrigin('es', seen: ['United States, India']);
    expect(viewer.has('India', 'x'), isFalse);
    expect(viewer.has('India, United Kingdom', 'x'), isTrue);
  });

  test('without a country, the alphabet of the name decides', () {
    final viewer = FamiliarOrigin('es');
    expect(viewer.has(null, 'Amélie'), isTrue);
    expect(viewer.has(null, '1917'), isTrue);
    expect(viewer.has(null, 'फ़िल्म'), isFalse);
    expect(viewer.has('', 'فيلم'), isFalse);
    expect(FamiliarOrigin('ar').has(null, 'فيلم'), isTrue);
  });

  test('origins are of titles in the picker', () {
    final ids = famousTitles.map((t) => t.id);
    expect(famousOrigins.keys.where((id) => !ids.contains(id)), isEmpty);
  });
}

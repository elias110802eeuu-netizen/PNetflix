import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/metadata/metadata_service.dart';

void main() {
  test('names escaped for a web page are read as names', () {
    final decoded = jsonDecode(MetadataService.withoutEntities(
      '{"cast":["Judith O&apos;Dea","&quot;Weird Al&quot; Yankovic","Tom &amp; Jerry"]}',
    )) as Map<String, dynamic>;
    expect(decoded['cast'],
        ["Judith O'Dea", '"Weird Al" Yankovic', 'Tom & Jerry']);
  });
}

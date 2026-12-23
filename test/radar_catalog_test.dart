import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/rsshub/radar_models.dart';

/// The radar catalog is a bundled asset the app reads at runtime; these tests
/// parse the real file so a bad edit fails in CI instead of at runtime in
/// Explore.
void main() {
  late RadarCatalog catalog;

  setUpAll(() {
    final raw = File('assets/rsshub/radar_catalog.json').readAsStringSync();
    catalog = RadarCatalog.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  });

  test('instances have unique ids and https urls', () {
    expect(catalog.instances, isNotEmpty);
    final ids = catalog.instances.map((i) => i.id).toSet();
    expect(
      ids.length,
      catalog.instances.length,
      reason: 'duplicate instance id in radar_catalog.json',
    );
    for (final ins in catalog.instances) {
      expect(ins.id, isNotEmpty);
      expect(
        ins.url.startsWith('https://'),
        isTrue,
        reason: '${ins.id}: ${ins.url}',
      );
      expect(ins.origin, startsWith('https://'), reason: '${ins.id} origin');
    }
  });

  test('includes the woodland.cafe community instance', () {
    final woodland = catalog.instances
        .where((i) => i.url == 'https://rsshub.woodland.cafe')
        .toList();
    expect(woodland, hasLength(1));
    expect(woodland.single.id, 'woodland');
    expect(woodland.single.official, isFalse);
    expect(woodland.single.origin, 'https://rsshub.woodland.cafe');
  });

  test('sources and routes deserialize', () {
    expect(catalog.sources, isNotEmpty);
    final totalRoutes = catalog.sources.fold<int>(
      0,
      (n, s) => n + s.routes.length,
    );
    expect(totalRoutes, greaterThan(0));
    for (final s in catalog.sources) {
      expect(s.namespace, isNotEmpty);
      expect(s.routes, isNotEmpty, reason: s.namespace);
    }
  });
}

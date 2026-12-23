import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/image_validation.dart';
import 'package:wepseed/data/plugins/transport.dart';

void main() {
  test('raster MIME, signature and dimension guard', () {
    final png = Uint8List(33);
    png.setRange(0, 8, [137, 80, 78, 71, 13, 10, 26, 10]);
    png.setRange(12, 16, [73, 72, 68, 82]);
    final h = ByteData.sublistView(png);
    h.setUint32(16, 256);
    h.setUint32(20, 128);
    expect(() => validatePluginImage(png, 'image/png'), returnsNormally);
    expect(
      () => validatePluginImage(png, 'image/jpeg'),
      throwsA(isA<PluginFailure>()),
    );
    expect(
      () => validatePluginImage(png, 'image/svg+xml'),
      throwsA(isA<PluginFailure>()),
    );
    h.setUint32(16, 5000);
    expect(
      () => validatePluginImage(png, 'image/png'),
      throwsA(isA<PluginFailure>()),
    );
    h.setUint32(16, 4096);
    h.setUint32(20, 4096);
    expect(
      () => validatePluginImage(png, 'image/png'),
      throwsA(isA<PluginFailure>()),
    );
  });
  test(
    'authorization callback denies before DNS and releases persisted lease',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      try {
        final transport = PluginTransport(db);
        var count = 0;
        // Non-routable invented domain: no DNS request or socket should happen.
        final uri = Uri.parse('https://unused.invalid/fixture');
        await expectLater(
          transport.get(
            uri,
            authorize: () async {
              count++;
              return false;
            },
          ),
          throwsA(
            isA<PluginFailure>().having(
              (f) => f.kind,
              'kind',
              PluginFailureKind.stale,
            ),
          ),
        );
        expect(count, 1);
        expect(
          await db.customSelect('select * from plugin_leases').get(),
          isEmpty,
        );
      } finally {
        await db.close();
      }
    },
  );

  final live = Platform.environment['WEPSEED_LIVE_TLS_URL'];
  test(
    'opt-in public HTTPS integration uses pinned TLS connection',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      try {
        final uri = Uri.parse(live!);
        final result = await PluginTransport(db).get(
          uri,
          allowedOrigins: {PluginTransport.origin(uri)},
          format: 'html',
          timeout: const Duration(seconds: 20),
          maxBytes: PluginTransport.pageMaxBytes,
        );
        expect(result.body, isNotEmpty);
        expect(result.finalUrl.scheme, 'https');
      } finally {
        await db.close();
      }
    },
    skip: live == null
        ? 'Set WEPSEED_LIVE_TLS_URL to a permitted public HTTPS fixture'
        : false,
  );
}

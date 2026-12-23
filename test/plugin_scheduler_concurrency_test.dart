import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/scheduler.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';

void main() {
  test(
    'global six slots, background three, release after cross-instance handoff',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final first = PluginScheduler(
        db,
        sleep: (_) => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      final second = PluginScheduler(
        db,
        sleep: (_) => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      final release = Completer<void>();
      final six = Completer<void>();
      var active = 0, bg = 0, maxActive = 0, maxBg = 0;
      Future<void> work(bool background) async {
        active++;
        if (background) bg++;
        if (active > maxActive) maxActive = active;
        if (bg > maxBg) maxBg = bg;
        if (active == 6 && !six.isCompleted) six.complete();
        await release.future;
        active--;
        if (background) bg--;
      }

      final tasks = [
        for (var i = 0; i < 4; i++)
          first.run(
            'bg$i.example',
            RssRefreshMode.background,
            () => work(true),
          ),
        for (var i = 0; i < 4; i++)
          second.run(
            'fg$i.example',
            RssRefreshMode.foreground,
            () => work(false),
          ),
      ];
      try {
        await six.future.timeout(const Duration(seconds: 5));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(active, 6);
        expect(bg, 3);
        release.complete();
        await Future.wait(tasks).timeout(const Duration(seconds: 5));
        expect(maxActive, 6);
        expect(maxBg, 3);
        expect(
          await db.customSelect('SELECT * FROM plugin_leases').get(),
          isEmpty,
        );
      } finally {
        if (!release.isCompleted) release.complete();
        await Future.wait(tasks);
        await db.close();
      }
    },
  );

  test(
    'same task cannot be duplicated by another scheduler while lease is live',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final a = PluginScheduler(db);
      final b = PluginScheduler(db);
      final hold = Completer<void>();
      final started = Completer<void>();
      final running = a.run('example.org', RssRefreshMode.foreground, () async {
        started.complete();
        await hold.future;
      }, taskKey: 'refresh:one');
      try {
        await started.future;
        await expectLater(
          b.run(
            'other.example',
            RssRefreshMode.background,
            () async {},
            taskKey: 'refresh:one',
          ),
          throwsA(
            isA<PluginFailure>().having(
              (f) => f.kind,
              'kind',
              PluginFailureKind.waiting,
            ),
          ),
        );
      } finally {
        hold.complete();
        await running;
        await db.close();
      }
    },
  );

  test(
    'server cooldown persists across DB close/reopen and expired crash lease is recovered',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'wepseed_scheduler_fixture_',
      );
      final file = File('${dir.path}${Platform.pathSeparator}fixture.sqlite');
      var now = DateTime.utc(2026, 12, 23);
      AppDatabase? db;
      try {
        db = AppDatabase(NativeDatabase(file));
        var scheduler = PluginScheduler(db, clock: () => now);
        final cooldown = await scheduler.recordFailure(
          'example.org',
          rateLimited: true,
          retryAfter: '10000000000',
        );
        expect(cooldown, now.add(const Duration(seconds: 10000000000)));
        await db.customStatement(
          'INSERT INTO plugin_leases(id,host,mode,expires_at,task_key) VALUES(?,?,?,?,?)',
          [
            'dead',
            'other.example',
            'foreground',
            now.subtract(const Duration(seconds: 1)).millisecondsSinceEpoch,
            'dead',
          ],
        );
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        scheduler = PluginScheduler(db, clock: () => now);
        await expectLater(
          scheduler.run('example.org', RssRefreshMode.foreground, () async {}),
          throwsA(
            isA<PluginFailure>().having((f) => f.retryAt, 'retryAt', cooldown),
          ),
        );
        await scheduler.run(
          'other.example',
          RssRefreshMode.background,
          () async {},
        );
        expect(
          await db.customSelect('SELECT * FROM plugin_leases').get(),
          isEmpty,
        );
      } finally {
        await db?.close();
        await dir.delete(recursive: true);
      }
    },
  );
}

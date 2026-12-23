import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/scheduler.dart';
import 'package:wepseed/data/rss/rss_client.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';

void main() {
  late AppDatabase db;
  late DateTime now;
  late PluginScheduler scheduler;
  const rss =
      '<rss version="2.0"><channel><title>Example</title></channel></rss>';
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 23);
    scheduler = PluginScheduler(
      db,
      clock: () => now,
      sleep: (duration) async {
        now = now.add(duration);
      },
    );
  });
  tearDown(() async => db.close());

  test(
    'standard RSS shares persistent host cooldown with plugin requests',
    () async {
      var hits = 0;
      final client = RssClient(
        scheduler: scheduler,
        client: MockClient((request) async {
          hits++;
          if (request.url.host == 'slow.example') {
            return http.Response('', 429, headers: {'retry-after': '172800'});
          }
          return http.Response(rss, 200);
        }),
      );
      addTearDown(client.close);
      final cooldown = isA<PluginFailure>()
          .having((failure) => failure.kind, 'kind', PluginFailureKind.cooldown)
          .having(
            (failure) => failure.retryAt,
            'retryAt',
            now.add(const Duration(days: 2)),
          );
      await expectLater(
        client.fetch('https://slow.example/rss'),
        throwsA(cooldown),
      );
      // A different repository or isolate opens the same persisted scheduler.
      final next = PluginScheduler(db, clock: () => now);
      await expectLater(
        next.run('slow.example', RssRefreshMode.background, () async {
          fail('cooling site must not start a request');
        }),
        throwsA(cooldown),
      );
      await expectLater(
        client.fetch('https://slow.example/another'),
        throwsA(cooldown),
      );
      expect(hits, 1);
      expect((await client.fetch('https://other.example/rss')).body, rss);
      expect(hits, 2);
    },
  );

  test('redirect reacquires host lease and drops initial validators', () async {
    final times = <DateTime>[];
    final requests = <http.Request>[];
    final client = RssClient(
      scheduler: scheduler,
      client: MockClient((request) async {
        times.add(now);
        requests.add(request);
        if (request.url.path == '/original') {
          return http.Response('', 302, headers: {'location': '/canonical'});
        }
        return http.Response(rss, 200, headers: {'etag': '"new"'});
      }),
    );
    addTearDown(client.close);
    final result = await client.fetch(
      'https://feed.example/original',
      etag: '"old"',
    );
    expect(requests.map((r) => r.url.path), ['/original', '/canonical']);
    expect(requests[0].headers['if-none-match'], '"old"');
    expect(requests[1].headers['if-none-match'], isNull);
    expect(
      times.last.difference(times.first),
      greaterThanOrEqualTo(const Duration(seconds: 3)),
    );
    expect(result.resolvedUrl, 'https://feed.example/canonical');
    expect(result.etag, '"new"');
  });

  test('redirect to cooling host never reaches transport', () async {
    await scheduler.recordFailure('blocked.example', rateLimited: true);
    final hosts = <String>[];
    final client = RssClient(
      scheduler: scheduler,
      client: MockClient((request) async {
        hosts.add(request.url.host);
        return http.Response(
          '',
          302,
          headers: {'location': 'https://blocked.example/rss'},
        );
      }),
    );
    addTearDown(client.close);
    await expectLater(
      client.fetch('https://first.example/rss'),
      throwsA(
        isA<PluginFailure>().having(
          (e) => e.kind,
          'kind',
          PluginFailureKind.cooldown,
        ),
      ),
    );
    expect(hosts, ['first.example']);
  });
  test('queued standard requests recheck active scope at each hop', () async {
    var hits = 0;
    var permitted = true;
    final client = RssClient(
      scheduler: scheduler,
      client: MockClient((request) async {
        hits++;
        permitted = false;
        return http.Response(
          '',
          302,
          headers: {'location': 'https://second.example/canonical'},
        );
      }),
    );
    addTearDown(client.close);
    await expectLater(
      client.fetch(
        'https://first.example/rss',
        authorize: () async => permitted,
      ),
      throwsA(
        isA<PluginFailure>().having(
          (e) => e.kind,
          'kind',
          PluginFailureKind.waiting,
        ),
      ),
    );
    expect(hits, 1);
    await expectLater(
      client.fetch(
        'https://third.example/rss',
        authorize: () async => permitted,
      ),
      throwsA(
        isA<PluginFailure>().having(
          (e) => e.kind,
          'kind',
          PluginFailureKind.waiting,
        ),
      ),
    );
    expect(hits, 1);
  });
}

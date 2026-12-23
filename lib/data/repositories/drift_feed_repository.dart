import '../plugins/executor.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../models/models.dart';
import '../plugins/manifest.dart';
import '../plugins/parser.dart';
import '../plugins/template.dart';
import '../plugins/transport.dart';
import '../plugins/scheduler.dart';
import '../rss/feed_identity.dart';
import '../rss/opml.dart';
import '../rss/rss_client.dart';
import '../rss/rss_models.dart';
import '../rss/rss_parser.dart';
import '../rss/rss_refresh_config.dart';
import 'feed_repository.dart';

class PluginPreview {
  const PluginPreview({
    required this.manifest,
    required this.parameters,
    required this.parsed,
    required this.fetched,
    required this.createdAt,
  });
  final PluginManifest manifest;
  final Map<String, String> parameters;
  final PluginListResult parsed;
  final PluginHttpResult fetched;
  final DateTime createdAt;
}

/// Shared article write pipeline for standard feeds and declarative plugins.
/// Every write validates manifest snapshot/source identity after the network
/// operation so outdated work cannot overwrite a newer source or plugin.
class DriftFeedRepository implements FeedRepository {
  final PluginBrowser? browser;
  DriftFeedRepository(
    this._db, {
    RssClient? client,
    RssParser? parser,
    this.browser,
    PluginTransport? pluginTransport,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now,
       _parser = parser ?? RssParser(),
       _client = client ?? RssClient(scheduler: PluginScheduler(_db)),
       _transport = pluginTransport ?? PluginTransport(_db);

  final AppDatabase _db;
  final RssClient _client;
  final RssParser _parser;
  final PluginTransport _transport;
  final DateTime Function() _now;
  Future<void> _writeTail = Future<void>.value();
  final _refreshes = <String, Future<Set<String>>>{};
  final _history = <String, Future<int>>{};
  final _details = <String, Future<void>>{};
  int _refreshRound = 0;

  void dispose() => _client.close();
  Future<T> _serializedWrite<T>(Future<T> Function() op) {
    final result = _writeTail.then((_) => op());
    _writeTail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  @override
  Stream<List<FeedSource>> watchFeeds() =>
      (_db.select(_db.feeds)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch()
          .map((rows) => rows.map(_mapFeed).toList());
  Future<FeedRow?> _readFeed(String id) =>
      (_db.select(_db.feeds)..where((t) => t.id.equals(id))).getSingleOrNull();
  @override
  Future<FeedSource?> getFeed(String id) async {
    final row = await _readFeed(id);
    return row == null ? null : _mapFeed(row);
  }

  Future<FeedRow?> _byIdentity(String identity) => (_db.select(
    _db.feeds,
  )..where((t) => t.identityKey.equals(identity))).getSingleOrNull();

  @override
  Future<void> addFeed(String url) async {
    await addStandardFeed(url);
  }

  Future<String> addStandardFeed(
    String url, {
    Iterable<String> sceneIds = const [],
  }) async {
    final normalized = _normalizeUrl(url);
    final existing = await _byIdentity(feedIdentityForUrl(normalized));
    if (existing != null) {
      await _serializedWrite(
        () => _db.transaction(() => _assignScenes(existing.id, sceneIds)),
      );
      return existing.id;
    }
    final sw = Stopwatch()..start();
    final fetch = await _client.fetch(
      normalized,
      timeout: RssRefreshLimits.addFeedTimeout,
    );
    if (fetch.body == null) throw RssException('无法获取源内容');
    return _storeStandard(
      fetch,
      _normalizeUrl(fetch.resolvedUrl ?? normalized),
      sceneIds,
      sw.elapsedMilliseconds,
    );
  }

  Future<String> addStandardFromFetchedJson(
    PluginHttpResult fetched, {
    Iterable<String> sceneIds = const [],
  }) async {
    if (fetched.body == null) throw RssException('无法获取源内容');
    return _storeStandard(
      FeedFetchResult(
        body: fetched.body,
        resolvedUrl: fetched.finalUrl.toString(),
        etag: fetched.etag,
        lastModified: fetched.lastModified,
      ),
      fetched.finalUrl.toString(),
      sceneIds,
      0,
    );
  }

  Future<String> _storeStandard(
    FeedFetchResult fetch,
    String url,
    Iterable<String> sceneIds,
    int latencyMs,
  ) async {
    final parsed = _parser.parse(fetch.body!, sourceUrl: url);
    return _serializedWrite(
      () => _db.transaction(() async {
        final identity = feedIdentityForUrl(url);
        final existing = await _byIdentity(identity);
        final id = existing?.id ?? feedIdForUrl(url);
        if (existing == null) {
          final now = _now();
          await _db
              .into(_db.feeds)
              .insert(
                FeedsCompanion.insert(
                  id: id,
                  title: parsed.title,
                  url: url,
                  identityKey: Value(identity),
                  siteUrl: Value(parsed.siteUrl ?? _origin(url)),
                  lastFetchedAt: Value(now),
                  etag: Value(fetch.etag),
                  lastModified: Value(fetch.lastModified),
                  createdAt: now,
                  lastSuccessAt: Value(now),
                  avgLatencyMs: Value(latencyMs),
                ),
              );
          await _upsertItems(feedId: id, items: parsed.items, fetchedAt: now);
        }
        await _assignScenes(id, sceneIds);
        return id;
      }),
    );
  }

  Future<void> _assignScenes(String feedId, Iterable<String> sceneIds) async {
    for (final id in sceneIds.toSet()) {
      if (id == 'all' || id == 'unclassified') continue;
      final exists = await (_db.select(
        _db.scenes,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (exists == null) {
        throw const PluginFailure(PluginFailureKind.stale, '该场景已不存在');
      }
      await _db
          .into(_db.sceneFeeds)
          .insert(
            SceneFeedsCompanion.insert(sceneId: id, feedId: feedId),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  Future<PluginRow?> _pluginRow(String id) => (_db.select(
    _db.plugins,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  Future<void> _checkSnapshot(PluginManifest manifest) async {
    final p = await _pluginRow(manifest.id);
    if (p == null) {
      throw const PluginFailure(PluginFailureKind.missingPlugin, '插件未安装');
    }
    if (!p.enabled) {
      throw const PluginFailure(PluginFailureKind.blocked, '插件尚未确认启用');
    }
    if (p.version != manifest.version || p.manifestJson != manifest.rawJson) {
      // rawJson can be canonicalized by parser; compare exact parsed snapshots.
      if (p.version != manifest.version ||
          PluginManifest.parse(p.manifestJson).rawJson != manifest.rawJson) {
        throw const PluginFailure(PluginFailureKind.stale, '插件版本已变化，请重试');
      }
    }
  }

  Future<PluginManifest> _manifestForFeed(FeedRow feed) async {
    final id = feed.pluginId;
    if (id == null) {
      throw const PluginFailure(PluginFailureKind.missingPlugin, '缺少关联插件');
    }
    final row = await _pluginRow(id);
    if (row == null) {
      throw const PluginFailure(PluginFailureKind.missingPlugin, '缺少关联插件');
    }
    if (!row.enabled ||
        {'needsApproval', 'permissionPending'}.contains(feed.runStatus)) {
      throw const PluginFailure(PluginFailureKind.blocked, '插件尚未确认启用');
    }
    return PluginManifest.parse(row.manifestJson);
  }

  Map<String, String> _params(FeedRow row, PluginManifest manifest) =>
      manifest.effectiveParameters(
        Map<String, String>.from(jsonDecode(row.paramsJson) as Map),
      );

  Future<PluginHttpResult> _execute(
    PluginManifest manifest,
    PluginEndpoint endpoint,
    Map<String, String> parameters, {
    int page = 1,
    String? guid,
    String? link,
    String? etag,
    String? lastModified,
    String? taskKey,
    bool interactive = true,
    FeedRow? sourceSnapshot,
    Future<bool> Function()? stillDue,
    RssRefreshMode mode = RssRefreshMode.foreground,
    Duration timeout = RssRefreshLimits.addFeedTimeout,
  }) {
    final url = expandPluginUrl(
      manifest,
      endpoint,
      parameters,
      page: page,
      guid: guid,
      link: link,
    );
    Future<bool> authorized() async {
      try {
        if (stillDue != null && !await stillDue()) return false;
        await _checkSnapshot(manifest);
        if (sourceSnapshot != null) {
          final current = await _readFeed(sourceSnapshot.id);
          if (current == null ||
              current.createdAt != sourceSnapshot.createdAt ||
              current.paramsJson != sourceSnapshot.paramsJson ||
              {
                'needsApproval',
                'permissionPending',
                'missingPlugin',
              }.contains(current.runStatus) ||
              (current.isPaused && endpoint == manifest.list)) {
            return false;
          }
        }
        return true;
      } catch (_) {
        return false;
      }
    }

    if (endpoint.request.engine == 'webview') {
      final engine = browser;
      if (engine == null) {
        throw const PluginFailure(PluginFailureKind.waiting, '等待应用返回前台');
      }
      return engine.load(
        manifest,
        endpoint.request,
        url,
        interactive: interactive,
        authorize: authorized,
        scheduler: _transport.scheduler,
        mode: mode,
        taskKey: taskKey,
      );
    }
    return _transport.get(
      url,
      responsePolicy: endpoint.response,
      allowedOrigins: manifest.origins.toSet(),
      headers: endpoint.request.headers,
      format: endpoint.format,
      mode: mode,
      timeout: timeout,
      etag: etag,
      lastModified: lastModified,
      taskKey: taskKey,
      authorize: authorized,
    );
  }

  Future<PluginPreview> previewPlugin(
    PluginManifest manifest,
    Map<String, String> parameters,
  ) async {
    await _checkSnapshot(manifest);
    final effective = Map<String, String>.unmodifiable(
      manifest.effectiveParameters(parameters),
    );
    final fetched = await _execute(
      manifest,
      manifest.list,
      effective,
      taskKey: 'preview:${pluginFeedId(manifest.id, effective)}',
    );
    final now = _now();
    final parsed = await parsePluginList(
      manifest,
      fetched.body!,
      fetched.finalUrl,
      discoveredAt: now,
    );
    await _checkSnapshot(manifest);
    return PluginPreview(
      manifest: manifest,
      parameters: effective,
      parsed: parsed,
      fetched: fetched,
      createdAt: now,
    );
  }

  Future<String> addPluginFeed(
    PluginPreview preview, {
    String? title,
    Iterable<String> sceneIds = const [],
  }) async {
    final manifest = preview.manifest;
    final identity = pluginIdentityKey(manifest.id, preview.parameters);
    return _serializedWrite(
      () => _db.transaction(() async {
        await _checkSnapshot(manifest);
        final existing = await _byIdentity(identity);
        if (existing != null) {
          await _assignScenes(existing.id, sceneIds);
          return existing.id;
        }
        final id = pluginFeedId(manifest.id, preview.parameters);
        final parsed = preview.parsed;
        await _db
            .into(_db.feeds)
            .insert(
              FeedsCompanion.insert(
                id: id,
                title: (title?.trim().isNotEmpty ?? false)
                    ? title!.trim()
                    : manifest.name,
                url: preview.fetched.finalUrl.toString(),
                siteUrl: Value(parsed.feed.siteUrl),
                kind: const Value('plugin'),
                identityKey: Value(identity),
                pluginId: Value(manifest.id),
                paramsJson: Value(jsonEncode(preview.parameters)),
                createdAt: preview.createdAt,
                lastFetchedAt: Value(preview.createdAt),
                lastSuccessAt: Value(preview.createdAt),
                etag: Value(preview.fetched.etag),
                lastModified: Value(preview.fetched.lastModified),
              ),
            );
        await _upsertItems(
          feedId: id,
          items: parsed.feed.items,
          fetchedAt: preview.createdAt,
          plugin: true,
          missingPublishedAt: parsed.missingPublishedAt,
        );
        await _assignScenes(id, sceneIds);
        return id;
      }),
    );
  }

  Future<void> renameFeed(String id, String title) async {
    final value = title.trim();
    if (value.isEmpty) {
      throw const PluginFailure(PluginFailureKind.invalid, '名称不能为空');
    }
    await _serializedWrite(
      () => (_db.update(_db.feeds)..where((t) => t.id.equals(id))).write(
        FeedsCompanion(title: Value(value)),
      ),
    );
  }

  @override
  Future<void> removeFeed(String id) => _serializedWrite(
    () => _db.transaction(() async {
      await (_db.delete(
        _db.sceneFeeds,
      )..where((t) => t.feedId.equals(id))).go();
      await (_db.delete(_db.articles)..where((t) => t.feedId.equals(id))).go();
      await (_db.delete(_db.feeds)..where((t) => t.id.equals(id))).go();
    }),
  );

  @override
  Future<void> setPaused(String id, bool paused) async {
    await _serializedWrite(
      () => (_db.update(_db.feeds)..where((t) => t.id.equals(id))).write(
        FeedsCompanion(isPaused: Value(paused)),
      ),
    );
  }

  @override
  Future<void> refreshFeed(String id) async {
    final row = await _readFeed(id);
    if (row == null || row.isPaused) return;
    await _refreshRow(
      row,
      interactive: true,
      timeout: RssRefreshLimits.singleFeedTimeout,
      mode: RssRefreshMode.foreground,
    );
  }

  @override
  Future<void> refreshAll({
    bool wifiOnly = false,
    Iterable<String>? feedIds,
    RssRefreshMode mode = RssRefreshMode.foreground,
  }) async {
    final scoped = feedIds?.where((id) => id.isNotEmpty).toSet();
    if (scoped != null && scoped.isEmpty) return;
    final query = _db.select(_db.feeds)..where((t) => t.isPaused.equals(false));
    if (scoped != null) query.where((t) => t.id.isIn(scoped));
    final rows = await query.get();
    final round = ++_refreshRound;
    final selected = rows
        .where((r) => !_shouldSkipUnhealthy(r, round) && _autoEligible(r))
        .toList();
    selected.sort(_compareByHealth);
    final limits = RssRefreshLimits.forMode(mode);
    await _runPool(_interleaveHosts(selected), limits.poolSize, (row) async {
      try {
        await _refreshRow(row, timeout: limits.timeout, mode: mode);
      } catch (_) {}
    });
  }

  Future<int> countPending(Set<String>? scope) async {
    if (scope != null && scope.isEmpty) return 0;
    final feeds = _db.feeds;
    final count = feeds.id.count();
    final query = _db.selectOnly(feeds)
      ..addColumns([count])
      ..where(
        feeds.isPaused.equals(false) & feeds.runStatus.equals('needsAction'),
      );
    if (scope != null) query.where(feeds.id.isIn(scope));
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Scheduler for automatic entry points; returned IDs belong only to the
  /// currently active scene and this operation's successful first-page writes.
  Future<Set<String>> refreshDue({
    required bool wifiOnly,
    required int refreshMinutes,
    required Set<String>? activeFeedIds,
    required RssRefreshMode mode,
    Future<Set<String>?> Function()? currentActiveFeedIds,
  }) async {
    if (refreshMinutes <= 0) return {};
    final rows = await (_db.select(
      _db.feeds,
    )..where((t) => t.isPaused.equals(false))).get();
    // Include initially-cold rows in the pending selection: a scene switch
    // during this run must be able to promote any unstarted newly-hot work.
    final eligible = rows.where(_autoEligible).toList()..sort(_compareByHealth);
    final pending = _interleaveHosts(eligible);
    final limits = RssRefreshLimits.forMode(mode);
    final ids = <String>{};
    Future<void> worker() async {
      while (pending.isNotEmpty) {
        try {
          final scope = currentActiveFeedIds == null
              ? activeFeedIds
              : await currentActiveFeedIds();
          if (pending.isEmpty) return;
          // No await between selecting and removing; workers in this isolate
          // can never choose the same item from the pending list.
          final hot = pending.indexWhere(
            (r) => scope == null || scope.contains(r.id),
          );
          final selected = pending.removeAt(hot < 0 ? 0 : hot);
          final row = await _readFeed(selected.id);
          if (row == null || row.isPaused || !_autoEligible(row)) continue;
          final latest = currentActiveFeedIds == null
              ? activeFeedIds
              : await currentActiveFeedIds();
          final active = latest == null || latest.contains(row.id);
          final delay = await _dueDelay(row, refreshMinutes, active);
          if (delay == null ||
              (row.lastFetchedAt != null &&
                  _now().difference(row.lastFetchedAt!) < delay)) {
            continue;
          }
          final requestMode = active ? mode : RssRefreshMode.background;
          final result = await _refreshRow(
            row,
            timeout: RssRefreshLimits.forMode(requestMode).timeout,
            mode: requestMode,
            stillDue: () async {
              final currentScope = currentActiveFeedIds == null
                  ? activeFeedIds
                  : await currentActiveFeedIds();
              final activeNow =
                  currentScope == null || currentScope.contains(row.id);
              if (active && !activeNow) {
                return false; // defer into the cold lane
              }
              final current = await _readFeed(row.id);
              if (current == null ||
                  current.isPaused ||
                  !_autoEligible(current)) {
                return false;
              }
              final wait = await _dueDelay(current, refreshMinutes, activeNow);
              return wait != null &&
                  (current.lastFetchedAt == null ||
                      _now().difference(current.lastFetchedAt!) >= wait);
            },
          );
          final current = currentActiveFeedIds == null
              ? activeFeedIds
              : await currentActiveFeedIds();
          if (active && (current == null || current.contains(row.id))) {
            ids.addAll(result);
          }
        } catch (_) {
          // A scope lookup failure must not turn into unscoped requests.
          // If no item was selected yet, stop this worker rather than spin.
          if (currentActiveFeedIds != null) {
            try {
              await currentActiveFeedIds();
            } catch (_) {
              return;
            }
          }
        }
      }
    }

    await Future.wait(
      List.generate(math.min(limits.poolSize, pending.length), (_) => worker()),
    );
    return ids;
  }

  Future<Duration?> _dueDelay(
    FeedRow row,
    int requestedMinutes,
    bool active,
  ) async {
    var interval = requestedMinutes;
    if (row.kind == 'plugin') {
      try {
        final manifest = await _manifestForFeed(row);
        if (manifest.list.request.engine == 'webview' &&
            browser?.minimized == true) {
          active = false;
        }
        interval = math.max(
          interval,
          math.max(15, manifest.minIntervalMinutes),
        );
      } catch (_) {
        return null;
      }
    }
    // Extremely large declared intervals mean effectively never auto-refresh;
    // cap only to a representable duration (over a millennium).
    interval = math.min(interval, 1000000000);
    if (!active) interval = math.max(interval * 2, 120);
    final stable = row.id.codeUnits.fold<int>(
      0,
      (a, b) => (a * 31 + b) & 0x7fffffff,
    );
    final seconds = interval * 60;
    return Duration(
      seconds:
          seconds +
          (row.kind == 'plugin' ? (seconds * (stable % 101) ~/ 1000) : 0),
    );
  }

  static bool _autoEligible(FeedRow row) => !{
    'needsAction',
    'needsApproval',
    'permissionPending',
    'missingPlugin',
  }.contains(row.runStatus);

  @override
  Future<void> importOpml(String xml) async {
    final outlines = Opml.parse(xml);
    if (outlines.isEmpty) throw RssException('OPML 中没有可导入的订阅源');
    var failed = 0;
    for (final o in outlines) {
      try {
        await addFeed(o.xmlUrl);
      } catch (_) {
        failed++;
      }
    }
    if (failed == outlines.length) throw RssException('导入全部失败');
  }

  @override
  Future<String> exportOpml() async {
    final rows =
        await (_db.select(_db.feeds)
              ..where((t) => t.kind.equals('standard'))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return Opml.export(
      rows
          .map((r) => (title: r.title, xmlUrl: r.url, htmlUrl: r.siteUrl))
          .toList(),
    );
  }

  Future<Set<String>> _refreshRow(
    FeedRow row, {
    required Duration timeout,
    required RssRefreshMode mode,
    bool interactive = false,
    Future<bool> Function()? stillDue,
  }) {
    if (_refreshes.containsKey(row.id)) return _refreshes[row.id]!;
    final future = _refreshOnce(
      row,
      interactive: interactive,
      timeout: timeout,
      mode: mode,
      stillDue: stillDue,
    );
    _refreshes[row.id] = future;
    return future.whenComplete(() => _refreshes.remove(row.id));
  }

  Future<Set<String>> _refreshOnce(
    FeedRow row, {
    required Duration timeout,
    required RssRefreshMode mode,
    bool interactive = false,
    Future<bool> Function()? stillDue,
  }) async {
    final sw = Stopwatch()..start();
    PluginManifest? snapshot;
    try {
      FeedFetchResult fetch;
      ParsedFeed? parsed;
      Set<String> missingDates = {};
      if (row.kind == 'plugin') {
        snapshot = await _manifestForFeed(row);
        final res = await _execute(
          snapshot,
          snapshot.list,
          _params(row, snapshot),
          etag: row.etag,
          lastModified: row.lastModified,
          interactive: interactive,
          taskKey: 'refresh:${row.id}',
          sourceSnapshot: row,
          stillDue: stillDue,
          timeout: timeout,
          mode: mode,
        );
        fetch = FeedFetchResult(
          body: res.body,
          etag: res.etag,
          lastModified: res.lastModified,
          resolvedUrl: res.finalUrl.toString(),
          notModified: res.notModified,
        );
        if (!fetch.notModified && fetch.body != null) {
          final parsedPlugin = await parsePluginList(
            snapshot,
            fetch.body!,
            res.finalUrl,
            discoveredAt: _now(),
          );
          parsed = parsedPlugin.feed;
          missingDates = parsedPlugin.missingPublishedAt;
        }
      } else {
        fetch = await _client.fetch(
          row.url,
          etag: row.etag,
          lastModified: row.lastModified,
          timeout: timeout,
          mode: mode,
          authorize: () async {
            final current = await _readFeed(row.id);
            if (current == null ||
                current.createdAt != row.createdAt ||
                current.isPaused) {
              return false;
            }
            return stillDue == null || await stillDue();
          },
        );
        if (!fetch.notModified && fetch.body != null) {
          parsed = _parser.parse(
            fetch.body!,
            sourceUrl: fetch.resolvedUrl ?? row.url,
          );
        }
      }
      final now = _now();
      final latency = sw.elapsedMilliseconds;
      return await _serializedWrite(
        () => _db.transaction(() async {
          final current = await _readFeed(row.id);
          if (current == null ||
              current.identityKey != row.identityKey ||
              current.createdAt != row.createdAt ||
              current.isPaused) {
            return <String>{};
          }
          if (snapshot != null) await _checkSnapshot(snapshot);
          if (!fetch.notModified && parsed == null) {
            throw const PluginFailure(
              PluginFailureKind.ruleMismatch,
              '没有可读取的内容',
            );
          }
          await (_db.update(
            _db.feeds,
          )..where((t) => t.id.equals(row.id))).write(
            FeedsCompanion(
              title: const Value.absent(),
              siteUrl: parsed?.siteUrl != null
                  ? Value(parsed!.siteUrl)
                  : const Value.absent(),
              lastFetchedAt: Value(now),
              lastSuccessAt: Value(now),
              consecutiveFailures: const Value(0),
              lastErrorMessage: const Value(null),
              runStatus: const Value('ready'),
              etag: fetch.notModified
                  ? const Value.absent()
                  : Value(fetch.etag),
              lastModified: fetch.notModified
                  ? const Value.absent()
                  : Value(fetch.lastModified),
              avgLatencyMs: Value(_ewma(current.avgLatencyMs, latency)),
            ),
          );
          if (parsed == null) return <String>{};
          return _upsertItems(
            feedId: row.id,
            items: parsed.items,
            fetchedAt: now,
            plugin: row.kind == 'plugin',
            missingPublishedAt: missingDates,
          );
        }),
      );
    } catch (e) {
      if (e is PluginFailure &&
          (e.kind == PluginFailureKind.stale ||
              e.kind == PluginFailureKind.waiting)) {
        rethrow;
      }
      final message = e is RssException
          ? e.message
          : e is PluginFailure
          ? (e.retryAt == null
                ? e.message
                : '${e.message}（可于 ${e.retryAt!.toLocal().toIso8601String().split('.').first.replaceFirst('T', ' ')} 重试）')
          : row.kind == 'plugin'
          ? '插件规则或响应无法解析'
          : '订阅刷新失败';
      final status = e is PluginFailure
          ? switch (e.kind) {
              PluginFailureKind.missingPlugin => 'missingPlugin',
              PluginFailureKind.needsAction => 'needsAction',
              PluginFailureKind.network ||
              PluginFailureKind.offline => 'offline',
              PluginFailureKind.cooldown => 'cooldown',
              PluginFailureKind.blocked =>
                {'needsApproval', 'permissionPending'}.contains(row.runStatus)
                    ? row.runStatus
                    : 'blocked',
              PluginFailureKind.unavailable when e.message.startsWith('此平台') =>
                'unsupported',
              _ => 'error',
            }
          : 'error';
      try {
        await _serializedWrite(
          () => _db.transaction(() async {
            final current = await _readFeed(row.id);
            if (current == null ||
                current.identityKey != row.identityKey ||
                current.createdAt != row.createdAt) {
              return;
            }
            if (snapshot != null) {
              try {
                await _checkSnapshot(snapshot);
              } catch (_) {
                return;
              }
            }
            await (_db.update(
              _db.feeds,
            )..where((t) => t.id.equals(row.id))).write(
              FeedsCompanion(
                lastErrorAt: Value(_now()),
                runStatus: Value(status),
                lastErrorMessage: Value(
                  message.length > 240 ? message.substring(0, 240) : message,
                ),
                consecutiveFailures: Value(
                  status == 'offline' || status == 'cooldown'
                      ? current.consecutiveFailures
                      : current.consecutiveFailures + 1,
                ),
                avgLatencyMs: Value(
                  _ewma(current.avgLatencyMs, sw.elapsedMilliseconds),
                ),
              ),
            );
          }),
        );
      } catch (_) {}
      if (row.kind == 'plugin' && e is! PluginFailure) {
        throw const PluginFailure(
          PluginFailureKind.ruleMismatch,
          '插件规则或响应无法解析',
        );
      }
      rethrow;
    }
  }

  Future<int> loadMoreHistory(String feedId) {
    if (_history.containsKey(feedId)) return _history[feedId]!;
    final future = _loadHistory(feedId);
    _history[feedId] = future;
    return future.whenComplete(() => _history.remove(feedId));
  }

  Future<int> _loadHistory(String feedId) async {
    final row = await _readFeed(feedId);
    if (row == null ||
        row.kind != 'plugin' ||
        row.historyExhausted ||
        row.isPaused) {
      return 0;
    }
    final manifest = await _manifestForFeed(row);
    if (!manifest.hasPagination) return 0;
    final page = row.historyPage + 1;
    final res = await _execute(
      manifest,
      manifest.list,
      _params(row, manifest),
      page: page,
      taskKey: 'history:$feedId',
      sourceSnapshot: row,
      timeout: RssRefreshLimits.singleFeedTimeout,
    );
    final parsed = await parsePluginList(
      manifest,
      res.body!,
      res.finalUrl,
      discoveredAt: _now(),
    );
    return _serializedWrite(
      () => _db.transaction(() async {
        final current = await _readFeed(feedId);
        if (current == null ||
            current.createdAt != row.createdAt ||
            current.historyPage != row.historyPage ||
            current.historyExhausted) {
          return 0;
        }
        await _checkSnapshot(manifest);
        final added = await _upsertItems(
          feedId: feedId,
          items: parsed.feed.items,
          fetchedAt: _now(),
          plugin: true,
          missingPublishedAt: parsed.missingPublishedAt,
        );
        await (_db.update(_db.feeds)..where((t) => t.id.equals(feedId))).write(
          FeedsCompanion(
            historyPage: Value(added.isEmpty ? current.historyPage : page),
            historyExhausted: Value(added.isEmpty),
          ),
        );
        return added.length;
      }),
    );
  }

  Future<ArticleRow?> _article(String id) => (_db.select(
    _db.articles,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  static bool _hasBody(ArticleRow row) =>
      (row.contentHtml?.trim().isNotEmpty ?? false) ||
      row.contentText.trim().isNotEmpty;
  Future<void> loadDetail(String articleId) {
    if (_details.containsKey(articleId)) return _details[articleId]!;
    final future = _loadDetail(articleId);
    _details[articleId] = future;
    return future.whenComplete(() => _details.remove(articleId));
  }

  Future<void> _loadDetail(String articleId) async {
    final article = await _article(articleId);
    if (article == null || _hasBody(article)) return;
    final feed = await _readFeed(article.feedId);
    if (feed == null || feed.kind != 'plugin') return;
    final manifest = await _manifestForFeed(feed);
    final endpoint = manifest.detail;
    if (endpoint == null) return;
    final res = await _execute(
      manifest,
      endpoint,
      _params(feed, manifest),
      guid: article.guid,
      link: article.link,
      taskKey: 'detail:$articleId',
      sourceSnapshot: feed,
      timeout: RssRefreshLimits.singleFeedTimeout,
    );
    final detail = await parsePluginDetail(manifest, res.body!, res.finalUrl);
    if ((detail.contentHtml?.trim().isEmpty ?? true) &&
        detail.contentText.trim().isEmpty) {
      throw const PluginFailure(PluginFailureKind.ruleMismatch, '未找到正文');
    }
    await _serializedWrite(
      () => _db.transaction(() async {
        final current = await _article(articleId);
        if (current == null ||
            _hasBody(current) ||
            await _readFeed(article.feedId) == null) {
          return;
        }
        await _checkSnapshot(manifest);
        await (_db.update(
          _db.articles,
        )..where((t) => t.id.equals(articleId))).write(
          ArticlesCompanion(
            contentHtml: Value(detail.contentHtml),
            contentText: Value(detail.contentText),
            bodyOrigin: const Value('detail'),
          ),
        );
      }),
    );
  }

  /// Count or clear only recoverable detail bytes. Query compact metadata in
  /// small cursor pages; do not retain the entire offline library in memory.
  Future<int> _scanDetailCache(
    Set<String> excludeArticleIds, {
    required bool clear,
  }) async {
    final allowed =
        <
          String,
          ({PluginManifest manifest, Map<String, String> parameters})?
        >{};
    var cursor = '';
    var bytes = 0;
    while (true) {
      final rows = await _db
          .customSelect(
            "SELECT id,feed_id,guid,link,coalesce(length(cast(content_html AS BLOB)),0)+"
            "length(cast(content_text AS BLOB)) AS body_bytes FROM articles "
            "WHERE body_origin='detail' AND id>? ORDER BY id LIMIT 128",
            variables: [Variable.withString(cursor)],
          )
          .get();
      if (rows.isEmpty) break;
      for (final row in rows) {
        final articleId = row.read<String>('id');
        cursor = articleId;
        final size = row.read<int>('body_bytes');
        if (size <= 0 ||
            excludeArticleIds.contains(articleId) ||
            _details.containsKey(articleId)) {
          continue;
        }
        final feedId = row.read<String>('feed_id');
        if (!allowed.containsKey(feedId)) {
          try {
            final f = await _readFeed(feedId);
            final m = f == null ? null : await _manifestForFeed(f);
            allowed[feedId] =
                m != null &&
                    m.detail != null &&
                    (m.detail!.request.engine == 'http' || browser != null)
                ? (manifest: m, parameters: _params(f!, m))
                : null;
          } catch (_) {
            allowed[feedId] = null;
          }
        }
        final pair = allowed[feedId];
        if (pair == null) continue;
        try {
          expandPluginUrl(
            pair.manifest,
            pair.manifest.detail!,
            pair.parameters,
            guid: row.read<String>('guid'),
            link: row.readNullable<String>('link'),
          );
        } catch (_) {
          continue;
        }
        if (clear) {
          if (_details.containsKey(articleId)) continue;
          final changed =
              await (_db.update(_db.articles)..where(
                    (t) =>
                        t.id.equals(articleId) & t.bodyOrigin.equals('detail'),
                  ))
                  .write(
                    const ArticlesCompanion(
                      contentHtml: Value(null),
                      contentText: Value(''),
                      bodyOrigin: Value('unknown'),
                    ),
                  );
          if (changed != 1) continue;
        }
        bytes += size;
      }
    }
    return bytes;
  }

  Future<int> detailCacheBytes({Set<String> excludeArticleIds = const {}}) =>
      _scanDetailCache(excludeArticleIds, clear: false);

  Future<int> clearDetailCache({Set<String> excludeArticleIds = const {}}) =>
      _serializedWrite(
        () => _db.transaction(
          () => _scanDetailCache(excludeArticleIds, clear: true),
        ),
      );

  Future<Set<String>> _upsertItems({
    required String feedId,
    required List<ParsedItem> items,
    required DateTime fetchedAt,
    bool plugin = false,
    Set<String> missingPublishedAt = const {},
  }) async {
    if (items.isEmpty) return {};
    final unique = <String, ParsedItem>{};
    for (final item in items) {
      unique.putIfAbsent(item.guid, () => item);
    }
    final added = <String>{};
    // Stay below SQLite's bound variable limit regardless of list size.
    final values = unique.values.toList();
    for (var start = 0; start < values.length; start += 200) {
      final chunk = values.skip(start).take(200).toList();
      final existingRows =
          await (_db.select(_db.articles)..where(
                (t) =>
                    t.feedId.equals(feedId) &
                    t.guid.isIn(chunk.map((i) => i.guid)),
              ))
              .get();
      final byGuid = {for (final r in existingRows) r.guid: r};
      final newIds = chunk
          .where((i) => !byGuid.containsKey(i.guid))
          .map((i) => articleIdForGuid(feedId, i.guid))
          .toList();
      final reads = newIds.isEmpty
          ? <SyncedArticleRead>[]
          : await (_db.select(
              _db.syncedArticleReads,
            )..where((t) => t.id.isIn(newIds))).get();
      final byRead = {for (final r in reads) r.id: r.readAt};
      await _db.batch((batch) {
        for (final item in chunk) {
          final existing = byGuid[item.guid];
          final newBody =
              (item.contentHtml?.trim().isNotEmpty ?? false) ||
              item.contentText.trim().isNotEmpty;
          if (existing != null) {
            final replaceBody = newBody && existing.bodyOrigin != 'detail';
            batch.update(
              _db.articles,
              ArticlesCompanion(
                link: Value(item.link ?? existing.link),
                title: Value(item.title),
                author: Value(item.author),
                summary: Value(item.summary),
                contentHtml: replaceBody
                    ? Value(item.contentHtml)
                    : const Value.absent(),
                contentText: replaceBody
                    ? Value(item.contentText)
                    : const Value.absent(),
                bodyOrigin: replaceBody && plugin
                    ? const Value('list')
                    : const Value.absent(),
                imageUrl: Value(item.imageUrl ?? existing.imageUrl),
                mediaType: Value(articleMediaTypeToDb(item.mediaType)),
                enclosureUrl: Value(item.enclosureUrl),
                enclosureMime: Value(item.enclosureMime),
                enclosureLength: Value(item.enclosureLength),
                durationSeconds: Value(item.durationSeconds),
                publishedAt: Value(
                  plugin && missingPublishedAt.contains(item.guid)
                      ? existing.publishedAt
                      : item.publishedAt,
                ),
                fetchedAt: Value(fetchedAt),
              ),
              where: (t) => t.id.equals(existing.id),
            );
          } else {
            final id = articleIdForGuid(feedId, item.guid);
            final read = byRead[id];
            batch.insert(
              _db.articles,
              ArticlesCompanion.insert(
                id: id,
                feedId: feedId,
                guid: item.guid,
                link: Value(item.link),
                title: item.title,
                author: Value(item.author),
                summary: Value(item.summary),
                contentHtml: Value(item.contentHtml),
                contentText: Value(item.contentText),
                bodyOrigin: Value(plugin && newBody ? 'list' : 'unknown'),
                imageUrl: Value(item.imageUrl),
                mediaType: Value(articleMediaTypeToDb(item.mediaType)),
                enclosureUrl: Value(item.enclosureUrl),
                enclosureMime: Value(item.enclosureMime),
                enclosureLength: Value(item.enclosureLength),
                durationSeconds: Value(item.durationSeconds),
                publishedAt: item.publishedAt,
                fetchedAt: fetchedAt,
                isRead: Value(read != null),
                readAt: Value(read),
              ),
            );
            added.add(id);
          }
        }
      });
      if (reads.isNotEmpty) {
        await (_db.delete(
          _db.syncedArticleReads,
        )..where((t) => t.id.isIn(byRead.keys))).go();
      }
    }
    return added;
  }

  static List<FeedRow> _interleaveHosts(List<FeedRow> rows) {
    final hosts = <String, List<FeedRow>>{};
    for (final row in rows) {
      final host = Uri.tryParse(row.url)?.host.toLowerCase() ?? row.id;
      (hosts[host] ??= []).add(row);
    }
    final result = <FeedRow>[];
    var index = 0;
    while (result.length < rows.length) {
      for (final group in hosts.values) {
        if (index < group.length) result.add(group[index]);
      }
      index++;
    }
    return result;
  }

  static Future<void> _runPool<T>(
    List<T> items,
    int concurrency,
    Future<void> Function(T) work,
  ) async {
    if (items.isEmpty) return;
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= items.length) return;
        await work(items[i]);
      }
    }

    await Future.wait(
      List.generate(
        math.max(1, math.min(concurrency, items.length)),
        (_) => worker(),
      ),
    );
  }

  static bool _shouldSkipUnhealthy(FeedRow row, int round) =>
      row.consecutiveFailures >= RssRefreshLimits.unhealthyFailureThreshold &&
      round.isEven;
  static int _compareByHealth(FeedRow a, FeedRow b) {
    final result = a.consecutiveFailures.compareTo(b.consecutiveFailures);
    return result != 0
        ? result
        : (a.avgLatencyMs ?? 1 << 30).compareTo(b.avgLatencyMs ?? 1 << 30);
  }

  static int _ewma(int? previous, int sampleMs) =>
      previous == null || previous <= 0
      ? sampleMs
      : ((previous * 7) + (sampleMs * 3)) ~/ 10;
  static FeedSource _mapFeed(FeedRow r) => FeedSource(
    id: r.id,
    name: r.title,
    domain: _domainOf(r.siteUrl ?? r.url),
    url: r.url,
    siteUrl: r.siteUrl,
    isPaused: r.isPaused,
    kind: r.kind,
    identityKey: r.identityKey,
    pluginId: r.pluginId,
    paramsJson: r.paramsJson,
    runStatus: r.runStatus,
    historyPage: r.historyPage,
    historyExhausted: r.historyExhausted,
    lastErrorMessage: r.lastErrorMessage,
  );
  static String _normalizeUrl(String raw) {
    var s = raw.trim();
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || !{'http', 'https'}.contains(u.scheme) || u.host.isEmpty) {
      throw RssException('请输入有效的 http(s) 订阅地址');
    }
    return u.toString();
  }

  static String _domainOf(String url) {
    final u = Uri.tryParse(url);
    return u == null || u.host.isEmpty
        ? url
        : u.host.replaceFirst(RegExp(r'^www\.'), '');
  }

  static String? _origin(String url) {
    final u = Uri.tryParse(url);
    return u == null || u.host.isEmpty ? null : '${u.scheme}://${u.host}';
  }
}

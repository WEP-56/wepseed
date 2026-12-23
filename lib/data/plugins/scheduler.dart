import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../rss/rss_refresh_config.dart';

enum PluginFailureKind {
  invalid,
  blocked,
  waiting,
  cooldown,
  network,
  offline,
  timeout,
  unavailable,
  needsAction,
  ruleMismatch,
  missingPlugin,
  stale,
}

class PluginFailure implements Exception {
  const PluginFailure(this.kind, this.message, {this.retryAt});
  final PluginFailureKind kind;
  final String message;
  final DateTime? retryAt;
  @override
  String toString() => message;
}

/// Shared persistent scheduler. DB leases protect requests across isolates.
/// Queue wait is outside the HTTP deadline; cooldown jobs never hold a slot.
class PluginScheduler {
  PluginScheduler(
    this.db, {
    DateTime Function()? clock,
    Future<void> Function(Duration)? sleep,
  }) : now = clock ?? DateTime.now,
       sleep = sleep ?? ((duration) => Future<void>.delayed(duration));
  final AppDatabase db;
  final DateTime Function() now;
  final Future<void> Function(Duration) sleep;
  static const hostGap = Duration(seconds: 3);
  final _random = Random.secure();
  // Only the head of each per-host queue needs to compete for a DB lease.
  // The DB remains authoritative across processes and WorkManager isolates.
  static final _lanes = Expando<Map<String, Future<void>>>();
  static final _keys = Expando<Set<String>>();

  Future<T> _dbRetry<T>(Future<T> Function() op) async {
    for (var i = 0; ; i++) {
      try {
        return await op();
      } catch (e) {
        final text = e.toString().toLowerCase();
        if (i >= 15 ||
            !(text.contains('database is locked') ||
                text.contains('sqlite_busy') ||
                text.contains('sqlite_locked'))) {
          rethrow;
        }
        await sleep(const Duration(milliseconds: 50));
      }
    }
  }

  Future<T> run<T>(
    String host,
    RssRefreshMode mode,
    Future<T> Function() work, {
    String? taskKey,
    bool Function()? cancelled,
  }) async {
    final lanes = _lanes[db] ??= {};
    final keys = _keys[db] ??= {};
    if (taskKey != null && taskKey.isNotEmpty && !keys.add(taskKey)) {
      throw const PluginFailure(PluginFailureKind.waiting, '该任务正在执行');
    }
    final domain = host.toLowerCase();
    final before = lanes[domain];
    final next = Completer<void>();
    lanes[domain] = next.future;
    try {
      if (before != null) await before;
      final lease = await _acquire(domain, mode, taskKey ?? '', cancelled);
      try {
        return await work();
      } finally {
        await _dbRetry(
          () => db.customStatement('DELETE FROM plugin_leases WHERE id=?', [
            lease,
          ]),
        );
      }
    } finally {
      if (taskKey != null) keys.remove(taskKey);
      if (identical(lanes[domain], next.future)) lanes.remove(domain);
      next.complete();
    }
  }

  Future<String> _acquire(
    String host,
    RssRefreshMode mode,
    String taskKey,
    bool Function()? cancelled,
  ) async {
    final queued = now();
    int waitMs = 200;
    while (true) {
      if (cancelled?.call() == true) {
        throw const PluginFailure(PluginFailureKind.stale, '任务已取消');
      }
      final result = await _dbRetry(
        () => db.transaction(() async {
          final tick = now().millisecondsSinceEpoch;
          // Take the writer lock *before* reading the cross-isolate counters.
          await db.customStatement(
            'DELETE FROM plugin_leases WHERE expires_at<=?',
            [tick],
          );
          await db.customStatement(
            'INSERT OR IGNORE INTO plugin_hosts(host) VALUES (?)',
            [host],
          );
          final state = await db
              .customSelect(
                'SELECT next_allowed_at,cooldown_until FROM plugin_hosts WHERE host=?',
                variables: [Variable.withString(host)],
              )
              .getSingle();
          final cooldown = state.read<int>('cooldown_until');
          if (cooldown > tick) {
            throw PluginFailure(
              PluginFailureKind.cooldown,
              '站点暂时冷却，请稍后重试',
              retryAt: DateTime.fromMillisecondsSinceEpoch(
                cooldown,
                isUtc: true,
              ),
            );
          }
          final counts = await db
              .customSelect(
                "SELECT count(*) AS total,"
                "coalesce(sum(CASE WHEN mode='background' THEN 1 ELSE 0 END),0) AS bg,"
                "coalesce(sum(CASE WHEN host=? THEN 1 ELSE 0 END),0) AS same_host,"
                "coalesce(sum(CASE WHEN task_key=? AND task_key!='' THEN 1 ELSE 0 END),0) AS same_task "
                "FROM plugin_leases",
                variables: [
                  Variable.withString(host),
                  Variable.withString(taskKey),
                ],
              )
              .getSingle();
          if (counts.read<int>('same_task') != 0) {
            throw const PluginFailure(PluginFailureKind.waiting, '该任务正在执行');
          }
          final next = state.read<int>('next_allowed_at');
          if (next > tick) waitMs = (next - tick).clamp(200, 3000);
          if (next > tick ||
              counts.read<int>('same_host') > 0 ||
              counts.read<int>('total') >= 6 ||
              (mode == RssRefreshMode.background &&
                  counts.read<int>('bg') >= 3)) {
            return null;
          }
          final id = List.generate(
            24,
            (_) => _random.nextInt(16).toRadixString(16),
          ).join();
          // Network work is bounded by <=30 s; expiry also covers cleanup after
          // app crash. Only active work holds the lease.
          await db.customStatement(
            'INSERT INTO plugin_leases(id,host,mode,expires_at,task_key) VALUES (?,?,?,?,?)',
            [
              id,
              host,
              mode.name,
              tick + const Duration(seconds: 90).inMilliseconds,
              taskKey,
            ],
          );
          await db.customStatement(
            'UPDATE plugin_hosts SET next_allowed_at=? WHERE host=?',
            [tick + hostGap.inMilliseconds, host],
          );
          return id;
        }),
      );
      if (result != null) return result;
      if (now().difference(queued) >= const Duration(minutes: 3)) {
        throw const PluginFailure(PluginFailureKind.waiting, '请求排队中，请稍后重试');
      }
      await sleep(Duration(milliseconds: waitMs));
      waitMs = (waitMs * 2).clamp(200, 1000);
    }
  }

  Future<void> recordSuccess(String host) async {
    await db.customStatement(
      'UPDATE plugin_hosts SET failure_count=0,cooldown_until=0,reason=NULL WHERE host=? AND cooldown_until<=?',
      [host.toLowerCase(), now().millisecondsSinceEpoch],
    );
  }

  /// Use server Retry-After or a longer local exponential delay; never cap a
  /// legitimate server Retry-After at the local maximum.
  Future<DateTime> recordFailure(
    String host, {
    required bool rateLimited,
    String? retryAfter,
    String? reason,
  }) async {
    return _dbRetry(
      () => db.transaction(() async {
        final key = host.toLowerCase();
        await db.customStatement(
          'INSERT OR IGNORE INTO plugin_hosts(host) VALUES (?)',
          [key],
        );
        final state = await db
            .customSelect(
              'SELECT failure_count,cooldown_until FROM plugin_hosts WHERE host=?',
              variables: [Variable.withString(key)],
            )
            .getSingle();
        final count = min(state.read<int>('failure_count') + 1, 30);
        final initial = rateLimited ? 15 : 1;
        final cap = rateLimited ? 24 * 60 : 60;
        var until = now().add(
          Duration(minutes: min(cap, initial * (1 << min(count - 1, 20)))),
        );
        final retry = parseRetryAfter(retryAfter, now());
        if (retry != null && retry.isAfter(until)) until = retry;
        final existing = DateTime.fromMillisecondsSinceEpoch(
          state.read<int>('cooldown_until'),
          isUtc: true,
        );
        if (existing.isAfter(until)) until = existing;
        await db.customStatement(
          'UPDATE plugin_hosts SET failure_count=?,cooldown_until=?,reason=? WHERE host=?',
          [
            count,
            until.millisecondsSinceEpoch,
            reason ?? (rateLimited ? 'rateLimited' : 'network'),
            key,
          ],
        );
        return until;
      }),
    );
  }

  static DateTime? parseRetryAfter(String? value, DateTime now) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (RegExp(r'^[0-9]+$').hasMatch(trimmed)) {
      // Keep arbitrary valid server delays. Saturate only at DateTime's
      // representational limit (far beyond any practical refresh lifetime).
      final significant = trimmed.replaceFirst(RegExp(r'^0+'), '');
      if (significant.isEmpty) return null;
      const maxEpochMs = 8640000000000000;
      if (significant.length > 16) {
        return DateTime.fromMillisecondsSinceEpoch(maxEpochMs, isUtc: true);
      }
      final ms =
          BigInt.parse(significant) * BigInt.from(1000) +
          BigInt.from(now.millisecondsSinceEpoch);
      final until = ms > BigInt.from(maxEpochMs) ? maxEpochMs : ms.toInt();
      return DateTime.fromMillisecondsSinceEpoch(until, isUtc: true);
    }
    try {
      final date = HttpDate.parse(value).toUtc();
      return date.isAfter(now) ? date : null;
    } catch (_) {
      return null;
    }
  }
}

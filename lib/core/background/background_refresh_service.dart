import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../../data/db/app_database.dart';
import '../../data/models/models.dart';
import '../../data/repositories/drift_feed_repository.dart';
import '../../data/repositories/settings_repository_impl.dart';
import '../../data/repositories/scene_repository.dart';
import '../../data/plugins/registry.dart';
import '../../data/rss/rss_refresh_config.dart';
import 'comment_job_worker.dart';
import 'notification_service.dart';

/// Unique name for [Workmanager.registerPeriodicTask] (enqueue identity).
const kRssRefreshUniqueName = 'wepseed.periodic-rss-refresh';

/// Value delivered as `taskName` inside [backgroundCallbackDispatcher].
const kRssRefreshTaskName = 'wepseed.refresh-feeds';

const _rssTag = 'wepseed.rss';

/// Top-level entry for Android WorkManager isolate.
///
/// Survives app swipe-away / process death **when the OS still runs WM**
/// (force-stop and some OEM killers still require user to reopen once).
@pragma('vm:entry-point')
void backgroundCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    // Unknown tasks must not fail the worker.
    if (taskName != kRssRefreshTaskName && taskName != kCommentJobTaskName) {
      return true;
    }

    // executeTask already ensures binding; still register plugins so
    // path_provider / sqlite / notifications / secure_storage work here.
    DartPluginRegistrant.ensureInitialized();

    try {
      if (taskName == kCommentJobTaskName) {
        return await runCommentJobsDrain();
      }
      await NotificationService.instance.initialize();
      return await runRssRefreshJob(
        unmeteredConfirmed: inputData?['wifiOnly'] == true,
      );
    } catch (e, st) {
      debugPrint('wepseed background task ($taskName) failed: $e\n$st');
      return false;
    }
  });
}

/// Shared due-refresh policy for foreground, Windows timer and WorkManager.
/// The OS's unmetered constraint is only trusted in its own worker; callers
/// must otherwise defer automatic traffic when the Wi-Fi preference is set.
Future<Set<String>> refreshScheduledSources(
  AppDatabase db,
  DriftFeedRepository feeds,
  AppSettings settings, {
  RssRefreshMode mode = RssRefreshMode.background,
  bool unmeteredConfirmed = false,
}) async {
  if (settings.wifiOnly && !unmeteredConfirmed) return {};
  final scenes = SceneRepository(db);
  Future<Set<String>?> active() async => (await scenes.getScope()).feedIds;
  final fresh = settings.autoRefresh
      ? await feeds.refreshDue(
          wifiOnly: settings.wifiOnly,
          refreshMinutes: settings.refreshMinutes,
          activeFeedIds: await active(),
          mode: mode,
          currentActiveFeedIds: active,
        )
      : <String>{};
  // Publication update checks are metadata-only; no off-scene article
  // request is made by checking a plugin version.
  try {
    await PluginRegistry(db).checkDue(mode: mode);
  } catch (error) {
    debugPrint('Plugin update check failed: ${error.runtimeType}');
  }
  return fresh;
}

/// Recheck the persisted current scene immediately before each notification.
/// The fresh IDs belong to this refresh, never a whole-library before/after
/// diff that can accidentally count pages or another isolate's results.
Future<void> notifyFreshArticles(
  AppDatabase db,
  Set<String> ids, {
  required Future<void> Function(String id, String name, String title) show,
}) async {
  if (ids.isEmpty) return;
  final scenes = SceneRepository(db);
  final candidates = <({String id, String feedId, int date})>[];
  final all = ids.toList(growable: false);
  for (var start = 0; start < all.length; start += 500) {
    final batch = all.skip(start).take(500).toList(growable: false);
    final placeholders = List.filled(batch.length, '?').join(',');
    final rows = await db
        .customSelect(
          'SELECT id, feed_id, published_at FROM articles WHERE is_read = 0 '
          'AND id IN ($placeholders)',
          variables: batch.map(Variable<String>.new).toList(),
          readsFrom: {db.articles},
        )
        .get();
    candidates.addAll(
      rows.map(
        (r) => (
          id: r.read<String>('id'),
          feedId: r.read<String>('feed_id'),
          date: r.read<int>('published_at'),
        ),
      ),
    );
  }
  candidates.sort((a, b) => b.date.compareTo(a.date));
  var posted = 0;
  for (final candidate in candidates) {
    final row = await db
        .customSelect(
          'SELECT a.title AS title, f.title AS source_name '
          'FROM articles a INNER JOIN feeds f ON a.feed_id = f.id '
          'WHERE a.id = ? AND a.is_read = 0',
          variables: [Variable(candidate.id)],
          readsFrom: {db.articles, db.feeds},
        )
        .getSingleOrNull();
    if (row == null) continue;
    final active = await scenes.getScope();
    if (active.feedIds != null && !active.feedIds!.contains(candidate.feedId)) {
      continue;
    }
    await show(
      candidate.id,
      row.read<String>('source_name'),
      row.read<String>('title'),
    );
    if (++posted >= 3) break;
  }
}

/// Opens a separate connection for Android WorkManager.
Future<bool> runRssRefreshJob({bool unmeteredConfirmed = false}) async {
  final db = AppDatabase();
  final feeds = DriftFeedRepository(db);
  try {
    final settings = await SettingsRepositoryImpl(db).get();
    final fresh = await refreshScheduledSources(
      db,
      feeds,
      settings,
      unmeteredConfirmed: unmeteredConfirmed,
    );
    if (settings.notificationsEnabled && settings.autoRefresh) {
      await notifyFreshArticles(
        db,
        fresh,
        show: (id, name, title) => NotificationService.instance.showArticle(
          articleId: id,
          sourceName: name,
          title: title,
        ),
      );
    }
    return true;
  } catch (error) {
    debugPrint('wepseed background refresh failed: ${error.runtimeType}');
    return false;
  } finally {
    feeds.dispose();
    await db.close();
  }
}

class BackgroundRefreshService {
  BackgroundRefreshService._();

  static bool _initialized = false;

  /// Register the Dart callback handle with the platform plugin.
  static Future<void> initialize() async {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    await Workmanager().initialize(backgroundCallbackDispatcher);
  }

  /// Cold-start: load settings from disk and (re)enqueue periodic work.
  ///
  /// Call after [initialize] so force-stop / first-launch still get a schedule
  /// even if the settings stream has not emitted yet.
  static Future<void> scheduleFromDatabase() async {
    if (!Platform.isAndroid) return;
    await initialize();
    final db = AppDatabase();
    try {
      final settings = await SettingsRepositoryImpl(db).get();
      await configure(settings);
    } catch (e, st) {
      debugPrint('wepseed scheduleFromDatabase failed: $e\n$st');
    } finally {
      await db.close();
    }
  }

  /// Apply settings to WorkManager constraints + notification permission.
  ///
  /// Always re-registers with [ExistingPeriodicWorkPolicy.update] so frequency
  /// / Wi‑Fi constraints stay in sync. Work keeps running when the process is
  /// dead; [notificationsEnabled] only gates posting, not the pull itself.
  static Future<void> configure(AppSettings settings) async {
    if (!Platform.isAndroid) return;
    await initialize();
    if (settings.notificationsEnabled && settings.autoRefresh) {
      await NotificationService.instance.requestPermission();
    }

    final minutes = settings.refreshMinutes.clamp(15, 24 * 60);
    await Workmanager().registerPeriodicTask(
      kRssRefreshUniqueName,
      kRssRefreshTaskName,
      frequency: Duration(minutes: minutes),
      inputData: {'wifiOnly': settings.wifiOnly},
      // Do not set requiresBatteryNotLow — OEM power savers already throttle;
      // adding this constraint often skips refresh when the user most needs it.
      constraints: Constraints(
        networkType: settings.wifiOnly
            ? NetworkType.unmetered
            : NetworkType.connected,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 15),
      tag: _rssTag,
    );
  }

  /// Dev / support: whether the periodic job is still enqueued.
  static Future<bool> isRssRefreshScheduled() async {
    if (!Platform.isAndroid) return false;
    await initialize();
    return Workmanager().isScheduledByUniqueName(kRssRefreshUniqueName);
  }
}

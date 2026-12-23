import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../models/models.dart';

const allSceneId = 'all';
const unclassifiedSceneId = 'unclassified';
const _settingsId = 'local';

class SceneScope {
  const SceneScope({
    required this.id,
    required this.feedIds,
    required this.scenes,
    required this.unclassifiedCount,
    this.preferences = const {},
  });

  /// Virtual ids are never inserted in Scenes or SceneFeeds.
  final String id;
  final Set<String>? feedIds; // null only when there are no user scenes
  final List<SceneRow> scenes;
  final int unclassifiedCount;
  final Map<String, dynamic> preferences;
  bool get isAll => id == allSceneId;
  bool get isUnclassified => id == unclassifiedSceneId;
  bool get hasScenes => scenes.isNotEmpty;
  bool get hasUnclassified => scenes.isNotEmpty && unclassifiedCount > 0;

  String get name => isAll
      ? '全部'
      : isUnclassified
      ? '未分类'
      : scenes.firstWhere((s) => s.id == id).name;
}

/// SQL membership predicate shared by the scene feed and article readers.
/// The caller must first resolve a valid scope; [allSceneId] is accepted only
/// after confirming there are zero actual user scenes.
Expression<bool> sceneFeedPredicate(
  AppDatabase db,
  String sceneId,
  Expression<String> feedId,
) {
  if (sceneId == allSceneId) {
    // Defense in depth against a stale all scope after the first scene appears.
    return notExistsQuery(db.selectOnly(db.scenes)..addColumns([db.scenes.id]));
  }
  final memberships = db.selectOnly(db.sceneFeeds)
    ..addColumns([db.sceneFeeds.feedId]);
  if (sceneId == unclassifiedSceneId) {
    memberships.where(db.sceneFeeds.feedId.equalsExp(feedId));
    return notExistsQuery(memberships) &
        existsQuery(db.selectOnly(db.scenes)..addColumns([db.scenes.id]));
  }
  // IN (indexed membership keys) allows SQLite to seek the feed/published
  // article index instead of scanning the entire library for a sparse scene.
  memberships.where(db.sceneFeeds.sceneId.equals(sceneId));
  return feedId.isInQuery(memberships);
}

FeedSource feedSourceFromRow(FeedRow row) {
  final site = row.siteUrl ?? row.url;
  final uri = Uri.tryParse(site);
  final domain = uri == null || uri.host.isEmpty
      ? site
      : uri.host.replaceFirst(RegExp(r'^www\.'), '');
  return FeedSource(
    id: row.id,
    name: row.title,
    domain: domain,
    url: row.url,
    siteUrl: row.siteUrl,
    isPaused: row.isPaused,
    kind: row.kind,
    identityKey: row.identityKey,
    pluginId: row.pluginId,
    paramsJson: row.paramsJson,
    runStatus: row.runStatus,
    historyPage: row.historyPage,
    historyExhausted: row.historyExhausted,
    lastErrorMessage: row.lastErrorMessage,
  );
}

class SceneRepository {
  SceneRepository(this.db);
  final AppDatabase db;

  Stream<List<SceneRow>> watchScenes() => _orderedScenes().watch();
  SimpleSelectStatement<$ScenesTable, SceneRow> _orderedScenes() =>
      db.select(db.scenes)..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.id),
      ]);

  Future<Set<String>> members(String sceneId) async {
    final ids = db.selectOnly(db.feeds)
      ..addColumns([db.feeds.id])
      ..where(sceneFeedPredicate(db, sceneId, db.feeds.id));
    return (await ids.get()).map((row) => row.read(db.feeds.id)!).toSet();
  }

  Stream<List<FeedSource>> watchFeeds(String sceneId) {
    return (db.select(db.feeds)
          ..where((t) => sceneFeedPredicate(db, sceneId, t.id))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch()
        .map((rows) => rows.map(feedSourceFromRow).toList(growable: false));
  }

  Future<SceneScope> getScope() => db.transaction(() async {
    final scenes = await _orderedScenes().get();
    final settings = await _settings();
    final preferences = _decode(settings?.preferencesJson);
    if (scenes.isEmpty) {
      if (settings?.activeSceneId != null) await _persistSelection(null);
      return SceneScope(
        id: allSceneId,
        feedIds: null,
        scenes: const [],
        unclassifiedCount: 0,
        preferences: _decode(preferences[allSceneId]),
      );
    }
    final unclassifiedCount = await _countUnclassified();
    var active = settings?.activeSceneId;
    if (active != unclassifiedSceneId || unclassifiedCount == 0) {
      if (!scenes.any((s) => s.id == active)) active = scenes.first.id;
    }
    if (settings?.activeSceneId != active) await _persistSelection(active);
    return SceneScope(
      id: active!,
      feedIds: Set.unmodifiable(await members(active)),
      scenes: List.unmodifiable(scenes),
      unclassifiedCount: unclassifiedCount,
      preferences: Map.unmodifiable(_decode(preferences[active])),
    );
  });

  // Invalidations cover memberships, source deletes/imports, ordering,
  // selection and preference edits. getScope reads an atomic SQL snapshot.
  Stream<SceneScope> watchScope() => db
      .customSelect(
        'SELECT 1',
        readsFrom: {db.scenes, db.sceneFeeds, db.sceneSettings, db.feeds},
      )
      .watch()
      .asyncMap((_) => getScope())
      .distinct(
        (a, b) =>
            a.id == b.id &&
            a.unclassifiedCount == b.unclassifiedCount &&
            _sameMembers(a.feedIds, b.feedIds) &&
            a.scenes.length == b.scenes.length &&
            List.generate(
              a.scenes.length,
              (i) => a.scenes[i] == b.scenes[i],
            ).every((v) => v) &&
            jsonEncode(a.preferences) == jsonEncode(b.preferences),
      );

  static bool _sameMembers(Set<String>? a, Set<String>? b) => a == null
      ? b == null
      : b != null && a.length == b.length && a.containsAll(b);

  Future<int> _countUnclassified() async {
    final result = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM feeds f WHERE NOT EXISTS '
          '(SELECT 1 FROM scene_feeds sf WHERE sf.feed_id = f.id)',
          readsFrom: {db.feeds, db.sceneFeeds},
        )
        .getSingle();
    return result.read<int>('n');
  }

  Future<SceneSetting?> _settings() => (db.select(
    db.sceneSettings,
  )..where((t) => t.id.equals(_settingsId))).getSingleOrNull();

  Future<void> _persistSelection(String? id) async {
    final old = await _settings();
    if (old?.activeSceneId == id) return;
    await db
        .into(db.sceneSettings)
        .insertOnConflictUpdate(
          SceneSettingsCompanion(
            id: const Value(_settingsId),
            activeSceneId: Value(id),
          ),
        );
  }

  Future<void> _normalizeSelection({String? receivingScene}) async {
    final rows = await _orderedScenes().get();
    if (rows.isEmpty) {
      await _persistSelection(null);
      return;
    }
    final current = (await _settings())?.activeSceneId;
    if (rows.any((row) => row.id == current)) return;
    if (current == unclassifiedSceneId && await _countUnclassified() > 0) {
      return;
    }
    final chosen = rows.any((r) => r.id == receivingScene)
        ? receivingScene!
        : rows.first.id;
    await _persistSelection(chosen);
  }

  Future<String> create(
    String name,
    Iterable<String> feedIds,
  ) => db.transaction(() async {
    final trimmed = _validName(name);
    final scenes = await _orderedScenes().get();
    final rng = Random.secure();
    final id =
        's_${List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final order = scenes.isEmpty ? 0 : scenes.last.sortOrder + 1;
    await db
        .into(db.scenes)
        .insert(
          ScenesCompanion.insert(
            id: id,
            name: trimmed,
            sortOrder: Value(order),
          ),
        );
    await _add(id, feedIds);
    await _persistSelection(id);
    return id;
  });

  Future<void> select(String sceneId) => db.transaction(() async {
    final scenes = await _orderedScenes().get();
    final valid = sceneId == allSceneId
        ? scenes.isEmpty
        : sceneId == unclassifiedSceneId
        ? scenes.isNotEmpty && await _countUnclassified() > 0
        : scenes.any((s) => s.id == sceneId);
    if (!valid) throw ArgumentError('该场景不存在或已清空');
    await _persistSelection(sceneId == allSceneId ? null : sceneId);
  });

  Future<void> rename(String id, String name) async {
    await _requireUserScene(id);
    await (db.update(db.scenes)..where((t) => t.id.equals(id))).write(
      ScenesCompanion(name: Value(_validName(name))),
    );
  }

  Future<void> reorder(List<String> ids) => db.transaction(() async {
    final existing = (await _orderedScenes().get()).map((s) => s.id).toSet();
    if (ids.length != existing.length ||
        !existing.containsAll(ids) ||
        ids.toSet().length != ids.length) {
      throw ArgumentError('场景排序已变化，请重试');
    }
    await db.batch((batch) {
      for (var i = 0; i < ids.length; i++) {
        batch.update(
          db.scenes,
          ScenesCompanion(sortOrder: Value(i)),
          where: (t) => t.id.equals(ids[i]),
        );
      }
    });
  });

  Future<void> delete(String id) => db.transaction(() async {
    await _requireUserScene(id);
    await (db.delete(db.sceneFeeds)..where((t) => t.sceneId.equals(id))).go();
    await (db.delete(db.scenes)..where((t) => t.id.equals(id))).go();
    final prefs = _decode((await _settings())?.preferencesJson)..remove(id);
    await _writePreferences(prefs);
    await _normalizeSelection();
  });

  Future<void> setMembers(String sceneId, Iterable<String> feedIds) =>
      db.transaction(() async {
        await _requireUserScene(sceneId);
        await (db.delete(
          db.sceneFeeds,
        )..where((t) => t.sceneId.equals(sceneId))).go();
        await _add(sceneId, feedIds);
        await _normalizeSelection(receivingScene: sceneId);
      });

  Future<void> addMembers(String sceneId, Iterable<String> feedIds) =>
      db.transaction(() async {
        await _requireUserScene(sceneId);
        await _add(sceneId, feedIds);
        await _normalizeSelection(receivingScene: sceneId);
      });

  Future<void> _add(String sceneId, Iterable<String> feedIds) async {
    final ids = feedIds.toSet();
    if (ids.isEmpty) return;
    await db.batch((batch) {
      for (final id in ids) {
        batch.insert(
          db.sceneFeeds,
          SceneFeedsCompanion.insert(sceneId: sceneId, feedId: id),
          mode: InsertMode.insertOrIgnore,
        );
      }
    });
  }

  Future<void> _requireUserScene(String id) async {
    if (id == allSceneId ||
        id == unclassifiedSceneId ||
        (await (db.select(
              db.scenes,
            )..where((t) => t.id.equals(id))).getSingleOrNull()) ==
            null) {
      throw ArgumentError('该场景不存在');
    }
  }

  /// Updates one scene's local preferences, merging keys so scroll writes
  /// cannot overwrite concurrent filter choices.
  Future<void> savePreferences(String id, Map<String, dynamic> patch) =>
      db.transaction(() async {
        if (id != allSceneId && id != unclassifiedSceneId) {
          await _requireUserScene(id);
        }
        final all = _decode((await _settings())?.preferencesJson);
        all[id] = {..._decode(all[id]), ...patch};
        await _writePreferences(all);
      });

  Future<void> _writePreferences(Map<String, dynamic> all) => db
      .into(db.sceneSettings)
      .insertOnConflictUpdate(
        SceneSettingsCompanion(
          id: const Value(_settingsId),
          preferencesJson: Value(jsonEncode(all)),
        ),
      )
      .then((_) {});

  static String _validName(String value) {
    final name = value.trim();
    if (name.isEmpty || name.length > 80) throw ArgumentError('场景名称长度应为 1–80');
    return name;
  }

  static Map<String, dynamic> _decode(Object? value) {
    try {
      final decoded = value is String ? jsonDecode(value) : value;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      /* local malformed preferences can be reset safely */
    }
    return {};
  }
}

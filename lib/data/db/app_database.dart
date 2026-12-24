import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Feeds,
    Articles,
    ChatSessions,
    ChatMessages,
    MediaChatMessages,
    Companions,
    UserProfiles,
    WarmEvents,
    AppSettingsRows,
    LlmProviders,
    LlmModels,
    TranslationPreferences,
    TranslationCache,
    Netizens,
    Comments,
    CommentJobs,
    CommentJobItems,
    Plugins,
    PluginIndexes,
    Scenes,
    SceneFeeds,
    SceneSettings,
    SyncedArticleReads,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 12;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createV10Support();
      await _seedDefaults();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(appSettingsRows, appSettingsRows.commentTrigger);
        await m.createTable(llmProviders);
        await m.createTable(llmModels);
        await m.createTable(netizens);
        await m.createTable(comments);
        await _seedDefaults();
      }
      // A v1 database creates the latest provider table above, so only
      // existing v2 tables need the two additive columns.
      if (from == 2) {
        await m.addColumn(llmProviders, llmProviders.maxConcurrent);
        await m.addColumn(llmProviders, llmProviders.requestsPerMinute);
      }
      if (from < 4) {
        await m.addColumn(appSettingsRows, appSettingsRows.feedFilterJson);
      }
      if (from < 5) {
        await m.createTable(commentJobs);
        await m.createTable(commentJobItems);
      }
      if (from < 6) {
        await m.addColumn(articles, articles.mediaType);
        await m.addColumn(articles, articles.enclosureUrl);
        await m.addColumn(articles, articles.enclosureMime);
        await m.addColumn(articles, articles.enclosureLength);
        await m.addColumn(articles, articles.durationSeconds);
      }
      if (from < 7) {
        await m.createTable(mediaChatMessages);
      }
      if (from < 8) {
        await m.addColumn(appSettingsRows, appSettingsRows.browserIncognito);
      }
      if (from < 9) {
        await m.addColumn(feeds, feeds.lastSuccessAt);
        await m.addColumn(feeds, feeds.lastErrorAt);
        await m.addColumn(feeds, feeds.lastErrorMessage);
        await m.addColumn(feeds, feeds.consecutiveFailures);
        await m.addColumn(feeds, feeds.avgLatencyMs);
      }
      if (from < 10) {
        // Drift reconstructs just the feeds table to remove the old url UNIQUE
        // constraint, preserving feed ids and every existing field.
        final fk = (await customSelect(
          'PRAGMA foreign_keys',
        ).getSingle()).read<bool>('foreign_keys');
        if (fk) await customStatement('PRAGMA foreign_keys = OFF');
        try {
          await transaction(() async {
            await m.alterTable(
              TableMigration(
                feeds,
                newColumns: [
                  feeds.kind,
                  feeds.identityKey,
                  feeds.pluginId,
                  feeds.paramsJson,
                  feeds.runStatus,
                  feeds.historyPage,
                  feeds.historyExhausted,
                ],
                columnTransformer: {
                  feeds.identityKey: const CustomExpression<String>(
                    "'standard:' || url",
                  ),
                },
              ),
            );
            if (!await _hasColumn('articles', 'body_origin')) {
              await m.addColumn(articles, articles.bodyOrigin);
            }
            if (!await _hasColumn('app_settings', 'auto_refresh')) {
              await m.addColumn(appSettingsRows, appSettingsRows.autoRefresh);
            }
            await m.createTable(plugins);
            await m.createTable(pluginIndexes);
            await m.createTable(scenes);
            await m.createTable(sceneFeeds);
            await m.createTable(sceneSettings);
            await m.createTable(syncedArticleReads);
            await _createV10Support();
            if ((await customSelect(
              'PRAGMA foreign_key_check(articles)',
            ).get()).isNotEmpty) {
              throw StateError(
                'Article/feed integrity check failed; migration rolled back.',
              );
            }
          });
        } finally {
          if (fk) await customStatement('PRAGMA foreign_keys = ON');
        }
      }
      if (from == 11) {
        await m.addColumn(translationPreferences, translationPreferences.requestFormat);
      }
      if (from < 11) {
        await transaction(() async {
          await m.createTable(translationPreferences);
          await m.createTable(translationCache);
          if (from >= 2) {
            if (await _hasColumn('llm_models', 'id')) {
              await m.addColumn(llmModels, llmModels.contextTokens);
              await m.addColumn(llmModels, llmModels.outputTokens);
              await m.addColumn(llmModels, llmModels.vision);
            } else {
              await m.createTable(llmModels);
            }
          }
        });
      }
    },
  );

  Future<bool> _hasColumn(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info("$table")').get();
    return rows.any((row) => row.read<String>('name') == column);
  }

  Future<void> _createV10Support() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS articles_recent ON articles(published_at DESC, id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS articles_feed_published ON articles(feed_id, published_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS scene_feeds_by_feed ON scene_feeds(feed_id, scene_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS feeds_by_plugin ON feeds(plugin_id)',
    );
    // Store persistent scheduler deadlines in Unix milliseconds, independently
    // of Drift DateTime's seconds representation.
    await customStatement(
      'CREATE TABLE IF NOT EXISTS plugin_hosts(host TEXT PRIMARY KEY, next_allowed_at INTEGER NOT NULL DEFAULT 0, cooldown_until INTEGER NOT NULL DEFAULT 0, failure_count INTEGER NOT NULL DEFAULT 0, reason TEXT)',
    );
    await customStatement(
      'CREATE TABLE IF NOT EXISTS plugin_leases(id TEXT PRIMARY KEY, host TEXT NOT NULL, mode TEXT NOT NULL, expires_at INTEGER NOT NULL, task_key TEXT NOT NULL)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS plugin_leases_by_host ON plugin_leases(host)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS plugin_leases_by_task ON plugin_leases(task_key)',
    );
    // Older writers omit the new key. Normalize standard subscriptions at
    // insertion; uniqueness applies to the resulting identity, not the URL.
    await customStatement(
      "CREATE TRIGGER IF NOT EXISTS standard_feed_identity AFTER INSERT ON feeds WHEN NEW.kind = 'standard' AND NEW.identity_key = '' BEGIN UPDATE feeds SET identity_key = 'standard:' || NEW.url WHERE id = NEW.id; END",
    );
    await customStatement(
      "CREATE TRIGGER IF NOT EXISTS require_plugin_identity BEFORE INSERT ON feeds WHEN NEW.kind = 'plugin' AND (NEW.identity_key = '' OR NEW.plugin_id IS NULL) BEGIN SELECT RAISE(ABORT, 'Plugin identity required'); END",
    );
    // The legacy database does not enable SQLite foreign keys by default.
    // Keep membership integrity even on those connections.
    await customStatement(
      'CREATE TRIGGER IF NOT EXISTS scene_membership_guard BEFORE INSERT ON scene_feeds WHEN NOT EXISTS (SELECT 1 FROM scenes WHERE id=NEW.scene_id) OR NOT EXISTS (SELECT 1 FROM feeds WHERE id=NEW.feed_id) BEGIN SELECT RAISE(ABORT, \'Missing scene or feed\'); END',
    );
    await customStatement(
      'CREATE TRIGGER IF NOT EXISTS scene_membership_delete AFTER DELETE ON scenes BEGIN DELETE FROM scene_feeds WHERE scene_id=OLD.id; END',
    );
    await customStatement(
      'CREATE TRIGGER IF NOT EXISTS feed_membership_delete AFTER DELETE ON feeds BEGIN DELETE FROM scene_feeds WHERE feed_id=OLD.id; END',
    );
  }

  Future<void> _seedDefaults() async {
    final now = DateTime.now();
    final existing = await select(netizens).get();
    if (existing.isNotEmpty) return;

    // Persona-only hints; product scene is injected in llm_prompt.dart.
    final seeds = <NetizensCompanion>[
      NetizensCompanion.insert(
        id: 'n_summary',
        name: '总结君',
        styleLabel: const Value('干货摘要'),
        systemHint: '说话像爱记笔记的读者：用不超过三条的短要点概括「这篇文章在说什么、值不值得细读」。干净、实用、不废话、不卖萌。',
        weight: const Value(1.0),
        sortOrder: const Value(0),
        createdAt: now,
        updatedAt: now,
      ),
      NetizensCompanion.insert(
        id: 'n_spicy',
        name: '辣评姐',
        styleLabel: const Value('锋利吐槽'),
        systemHint: '说话像嘴硬心明的网友：敢点标题党、注水、套路，锋利短句，带一点刺，但不人身攻击、不阴阳整篇文章作者私德。',
        weight: const Value(0.7),
        sortOrder: const Value(1),
        createdAt: now,
        updatedAt: now,
      ),
      NetizensCompanion.insert(
        id: 'n_cool',
        name: '冷淡叔',
        styleLabel: const Value('克制旁观'),
        systemHint: '说话极简：一两句就够，留白、克制、不热脸。宁可寡淡，也不展开长评。像路过扫了一眼标题的人。',
        weight: const Value(0.5),
        sortOrder: const Value(2),
        createdAt: now,
        updatedAt: now,
      ),
      NetizensCompanion.insert(
        id: 'n_neutral',
        name: '中立菌',
        styleLabel: const Value('两边看'),
        systemHint: '说话像爱平衡的读者：各给一句优点与顾虑，不站队、不煽情，语气平稳，结论可「看你需要什么」。',
        weight: const Value(0.6),
        sortOrder: const Value(3),
        createdAt: now,
        updatedAt: now,
      ),
    ];
    for (final s in seeds) {
      await into(netizens).insertOnConflictUpdate(s);
    }
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'wepseed');
  }
}

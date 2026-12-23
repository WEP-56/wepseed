import 'dart:convert';
import 'package:crypto/crypto.dart';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../rss/rss_refresh_config.dart';
import 'manifest.dart';
import 'plugin_rules.dart' show decodePluginObject;
import 'transport.dart';

/// A download is only data. It never executes the plugin or grants permissions.
class SourceDocument {
  const SourceDocument(this.requestedUrl, this.response);
  final Uri requestedUrl;
  final PluginHttpResult response;
  String get body => response.body ?? (throw const FormatException('没有收到文件内容'));
  Map<String, dynamic> get decoded => decodePluginObject(body, allowNull: true);
  String get kind {
    final value = decoded;
    final plugin =
        value.containsKey('schemaVersion') ||
        value.containsKey('origins') ||
        value.containsKey('list');
    final index = value['type'] == 'wepseed-plugin-index';
    final feed =
        value['version'] is String &&
        (value['version'] as String).startsWith(
          'https://jsonfeed.org/version/',
        );
    if (feed && (plugin || index)) throw const FormatException('文件类型冲突');
    if (index) return 'index';
    if (plugin) return 'plugin';
    if (feed) return 'feed';
    return 'unknown';
  }
}

enum PluginUpdateResult { unchanged, updated, requiresApproval, blocked }

/// Registry changes are atomic. All automatic activation decisions use this
/// exact stored manifest and compare against the version checked by the caller.
class PluginRegistry {
  PluginRegistry(
    this.db, {
    PluginTransport? transport,
    DateTime Function()? clock,
  }) : _transport = transport ?? PluginTransport(db),
       _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final PluginTransport _transport;
  final DateTime Function() _clock;
  final Map<String, Future<PluginUpdateResult>> _checks = {};
  final Map<String, Future<PluginRepositoryIndex>> _indexChecks = {};

  static Uri documentUrl(String value, {bool index = false}) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (index
            ? !uri.path.endsWith('/index.json')
            : !uri.path.toLowerCase().endsWith('.json'))) {
      throw FormatException(
        index
            ? '请输入 HTTPS /index.json 直链'
            : '请输入 HTTPS .json 直链（GitHub 请复制 Raw 链接）',
      );
    }
    PluginTransport.validateUri(uri);
    return uri;
  }

  static String displayUrl(Uri url) =>
      url.replace(query: '', fragment: '').toString();
  static PluginManifest manifestOf(PluginRow row) =>
      PluginManifest.parse(row.manifestJson);
  Stream<List<PluginRow>> watchPlugins() => db.select(db.plugins).watch();
  Stream<List<PluginIndexRow>> watchIndexes() =>
      db.select(db.pluginIndexes).watch();
  Future<PluginRow?> plugin(String id) =>
      (db.select(db.plugins)..where((p) => p.id.equals(id))).getSingleOrNull();
  Future<List<FeedRow>> related(String id) =>
      (db.select(db.feeds)..where((f) => f.pluginId.equals(id))).get();

  Future<SourceDocument> download(String value) async {
    final uri = documentUrl(value);
    final result = await _transport.get(
      uri,
      maxBytes: 1024 * 1024,
      format: 'json',
    );
    if (result.body == null) throw const FormatException('文件为空');
    return SourceDocument(uri, result);
  }

  Future<void> install(
    PluginManifest manifest, {
    required String sourceType,
    Uri? updateUrl,
    bool autoUpdate = false,
    bool shareUpdateUrl = false,
    String? etag,
    String? lastModified,
  }) async {
    if (updateUrl != null) documentUrl(updateUrl.toString());
    if (shareUpdateUrl &&
        (updateUrl == null ||
            updateUrl.hasQuery ||
            updateUrl.userInfo.isNotEmpty ||
            updateUrl.hasFragment)) {
      throw const FormatException('仅允许同步明确公开且无凭据的安装链接');
    }
    await db.transaction(() async {
      final old = await plugin(manifest.id);
      if (old != null) {
        if (old.updateUrl != null &&
            updateUrl != null &&
            old.updateUrl != updateUrl.toString()) {
          throw const FormatException('已安装同 ID 插件，发布地址不同。请先解除绑定。');
        }
        final comparison = compareVersions(manifest.version, old.version);
        if (comparison < 0) throw const FormatException('不能安装较旧版本');
        if (comparison == 0 &&
            !sameManifest(old.manifestJson, manifest.rawJson)) {
          throw const FormatException('同版本内容不同，请联系发布者');
        }
        if (comparison > 0) {
          await _checkParameters(old, manifest);
          await _switch(old, manifest, etag: etag, lastModified: lastModified);
        }
        await (db.update(
          db.plugins,
        )..where((p) => p.id.equals(manifest.id))).write(
          PluginsCompanion(
            enabled: const Value(true),
            manifestJson: Value(manifest.rawJson),
            shareUpdateUrl: updateUrl != null
                ? Value(shareUpdateUrl)
                : const Value.absent(),
            updateUrl: updateUrl != null
                ? Value(updateUrl.toString())
                : const Value.absent(),
            autoUpdate: updateUrl != null
                ? Value(autoUpdate)
                : const Value.absent(),
            sourceType: updateUrl != null
                ? Value(sourceType)
                : const Value.absent(),
            etag: updateUrl != null ? Value(etag) : const Value.absent(),
            lastModified: updateUrl != null
                ? Value(lastModified)
                : const Value.absent(),
          ),
        );
      } else {
        // Uninstalled plugin references may remain in the database.
        await _checkSavedValues(manifest);
        await db
            .into(db.plugins)
            .insert(
              PluginsCompanion.insert(
                id: manifest.id,
                manifestJson: manifest.rawJson,
                version: manifest.version,
                sourceType: sourceType,
                enabled: const Value(true),
                updateUrl: Value(updateUrl?.toString()),
                autoUpdate: Value(updateUrl != null && autoUpdate),
                shareUpdateUrl: Value(shareUpdateUrl),
                etag: Value(etag),
                lastModified: Value(lastModified),
                lastCheckedAt: Value(_clock().toUtc()),
              ),
            );
      }
      await (db.update(db.feeds)..where(
            (f) =>
                f.pluginId.equals(manifest.id) &
                (f.runStatus.equals('missingPlugin') |
                    f.runStatus.equals('needsApproval') |
                    f.runStatus.equals('permissionPending')),
          ))
          .write(const FeedsCompanion(runStatus: Value('ready')));
    });
  }

  Future<void> enable(PluginRow confirmed) async {
    await db.transaction(() async {
      final current = await plugin(confirmed.id);
      if (current == null ||
          current.manifestJson != confirmed.manifestJson ||
          current.updateUrl != confirmed.updateUrl ||
          current.candidateManifestJson != null) {
        throw const FormatException('插件已变更，请重新确认权限');
      }
      await _checkSavedValues(manifestOf(current));
      await (db.update(db.plugins)..where((p) => p.id.equals(confirmed.id)))
          .write(const PluginsCompanion(enabled: Value(true)));
      await (db.update(db.feeds)..where(
            (f) =>
                f.pluginId.equals(confirmed.id) &
                (f.runStatus.equals('missingPlugin') |
                    f.runStatus.equals('permissionPending') |
                    f.runStatus.equals('needsApproval')),
          ))
          .write(const FeedsCompanion(runStatus: Value('ready')));
    });
  }

  Future<void> setAutomatic(String id, bool enabled) async {
    final row = await plugin(id);
    if (row == null || !row.enabled || (enabled && row.updateUrl == null)) {
      throw const FormatException('请先确认权限并绑定更新地址');
    }
    await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
      PluginsCompanion(autoUpdate: Value(enabled)),
    );
  }

  Future<void> unbind(String id) async {
    await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
      const PluginsCompanion(
        updateUrl: Value(null),
        autoUpdate: Value(false),
        shareUpdateUrl: Value(false),
        etag: Value(null),
        lastModified: Value(null),
        candidateManifestJson: Value(null),
        candidateEtag: Value(null),
        candidateLastModified: Value(null),
        candidateUpdateUrl: Value(null),
      ),
    );
  }

  Future<void> uninstall(String id) async {
    await db.transaction(() async {
      await (db.update(db.feeds)..where((f) => f.pluginId.equals(id))).write(
        const FeedsCompanion(
          runStatus: Value('missingPlugin'),
          etag: Value(null),
          lastModified: Value(null),
        ),
      );
      await (db.delete(db.plugins)..where((p) => p.id.equals(id))).go();
    });
  }

  Future<void> _checkSavedValues(PluginManifest candidate) async {
    for (final feed in await related(candidate.id)) {
      final params = Map<String, String>.from(
        jsonDecode(feed.paramsJson) as Map,
      );
      final effective = candidate.effectiveParameters(params);
      if (effective.length != params.length ||
          effective.entries.any((e) => params[e.key] != e.value)) {
        throw const FormatException('新版本与已保存参数不兼容');
      }
    }
  }

  Future<void> _checkParameters(PluginRow old, PluginManifest candidate) async {
    final previous = manifestOf(old);
    final oldTypes = {for (final p in previous.parameters) p.key: p.type};
    final newTypes = {for (final p in candidate.parameters) p.key: p.type};
    if (oldTypes.length != newTypes.length ||
        oldTypes.entries.any((e) => newTypes[e.key] != e.value)) {
      throw const FormatException('更新改变参数定义，须使用新插件 ID');
    }
    await _checkSavedValues(candidate);
  }

  static int compareVersions(String left, String right) {
    final a = left.split('.').map(BigInt.parse).toList();
    final b = right.split('.').map(BigInt.parse).toList();
    for (var i = 0; i < 3; i++) {
      final n = a[i].compareTo(b[i]);
      if (n != 0) return n;
    }
    return 0;
  }

  static Object? _canonical(Object? value) {
    if (value is Map) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    if (value is List) return value.map(_canonical).toList();
    return value;
  }

  static bool sameManifest(String a, String b) =>
      jsonEncode(_canonical(jsonDecode(a))) ==
      jsonEncode(_canonical(jsonDecode(b)));

  /// Permissions are scoped to each endpoint, not just global WebView flag.
  static bool permissionsExpanded(
    PluginManifest previous,
    PluginManifest next,
  ) => next.hasExpandedPermissionsFrom(previous);

  Future<void> _switch(
    PluginRow old,
    PluginManifest next, {
    String? etag,
    String? lastModified,
  }) async {
    await (db.update(db.plugins)..where((p) => p.id.equals(old.id))).write(
      PluginsCompanion(
        manifestJson: Value(next.rawJson),
        version: Value(next.version),
        previousManifestJson: Value(old.manifestJson),
        previousVersion: Value(old.version),
        etag: Value(etag),
        lastModified: Value(lastModified),
        lastCheckedAt: Value(_clock().toUtc()),
        candidateManifestJson: const Value(null),
        candidateEtag: const Value(null),
        candidateLastModified: const Value(null),
        candidateUpdateUrl: const Value(null),
        lastError: const Value(null),
        blockedVersion: const Value(null),
      ),
    );
    await (db.update(db.feeds)..where((f) => f.pluginId.equals(old.id))).write(
      const FeedsCompanion(etag: Value(null), lastModified: Value(null)),
    );
  }

  Future<PluginUpdateResult> check(
    String id, {
    RssRefreshMode mode = RssRefreshMode.foreground,
    bool automatic = false,
  }) => _checks[id] ??= _check(id, mode, automatic).whenComplete(() {
    _checks.remove(id);
  });

  Future<PluginUpdateResult> _check(
    String id,
    RssRefreshMode mode,
    bool automatic,
  ) async {
    final old = await plugin(id);
    if (old == null ||
        !old.enabled ||
        old.updateUrl == null ||
        (automatic && !old.autoUpdate)) {
      return PluginUpdateResult.blocked;
    }
    if (old.candidateManifestJson != null) {
      return PluginUpdateResult.requiresApproval;
    }
    // Exact compare prevents an unbound/disabled/changed plugin's queued
    // operation and discarded candidate from mutating the new row.
    Future<bool> stillAuthorized() async => await plugin(id) == old;
    try {
      final url = documentUrl(old.updateUrl!);
      final fetched = await _transport.get(
        url,
        maxBytes: 1024 * 1024,
        mode: mode,
        allowedOrigins: {PluginTransport.origin(url)},
        etag: old.etag,
        lastModified: old.lastModified,
        taskKey: 'plugin-update:$id',
        authorize: stillAuthorized,
      );
      if (url.host != fetched.finalUrl.host ||
          url.port != fetched.finalUrl.port) {
        throw const FormatException('发布地址跳转到新来源，请手动重新绑定');
      }
      if (fetched.notModified) {
        if (!await stillAuthorized()) return PluginUpdateResult.blocked;
        await _recordCheck(old, null);
        return PluginUpdateResult.unchanged;
      }
      final candidate = PluginManifest.parse(fetched.body ?? '');
      if (candidate.id != old.id) throw const FormatException('插件 ID 不匹配');
      final comparison = compareVersions(candidate.version, old.version);
      if (comparison < 0) throw const FormatException('发布版本低于已安装版本');
      if (comparison == 0 &&
          !sameManifest(old.manifestJson, candidate.rawJson)) {
        throw const FormatException('同版本内容发生变化');
      }
      return await db.transaction(() async {
        if (!await stillAuthorized()) return PluginUpdateResult.blocked;
        if (comparison == 0) {
          await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
            PluginsCompanion(
              etag: Value(fetched.etag),
              lastModified: Value(fetched.lastModified),
              lastCheckedAt: Value(_clock().toUtc()),
              lastError: const Value(null),
            ),
          );
          return PluginUpdateResult.unchanged;
        }
        if (candidate.version == old.blockedVersion) {
          await (db.update(
            db.plugins,
          )..where((p) => p.id.equals(old.id))).write(
            PluginsCompanion(
              lastCheckedAt: Value(_clock().toUtc()),
              lastError: const Value('已回滚此版本，暂停自动安装'),
            ),
          );
          return PluginUpdateResult.blocked;
        }
        await _checkParameters(old, candidate);
        if (permissionsExpanded(manifestOf(old), candidate)) {
          await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
            PluginsCompanion(
              candidateManifestJson: Value(candidate.rawJson),
              candidateEtag: Value(fetched.etag),
              candidateLastModified: Value(fetched.lastModified),
              candidateUpdateUrl: Value(old.updateUrl),
              lastCheckedAt: Value(_clock().toUtc()),
              lastError: const Value('新版需要权限确认'),
            ),
          );
          return PluginUpdateResult.requiresApproval;
        }
        await _switch(
          old,
          candidate,
          etag: fetched.etag,
          lastModified: fetched.lastModified,
        );
        return PluginUpdateResult.updated;
      });
    } catch (error) {
      if (!await stillAuthorized()) return PluginUpdateResult.blocked;
      await _recordCheck(
        old,
        error is FormatException ? error.message : '检查失败，请稍后重试',
      );
      rethrow;
    }
  }

  Future<void> _recordCheck(PluginRow old, String? error) async {
    await db.transaction(() async {
      if (await plugin(old.id) != old) return;
      await (db.update(db.plugins)..where((p) => p.id.equals(old.id))).write(
        PluginsCompanion(
          lastCheckedAt: Value(_clock().toUtc()),
          lastError: Value(error),
        ),
      );
    });
  }

  Future<void> approveCandidate(PluginRow confirmed) async {
    final raw = confirmed.candidateManifestJson;
    if (raw == null) return;
    final next = PluginManifest.parse(raw);
    await db.transaction(() async {
      final old = await plugin(confirmed.id);
      if (old == null ||
          old.manifestJson != confirmed.manifestJson ||
          old.candidateManifestJson != raw ||
          old.updateUrl != confirmed.updateUrl ||
          old.candidateUpdateUrl != confirmed.candidateUpdateUrl) {
        throw const FormatException('更新已变更，请重新确认');
      }
      await _checkParameters(old, next);
      if (next.id != old.id || compareVersions(next.version, old.version) < 0) {
        throw const FormatException('候选版本不可用');
      }
      if (old.candidateUpdateUrl != null) documentUrl(old.candidateUpdateUrl!);
      await _switch(
        old,
        next,
        etag: old.candidateEtag,
        lastModified: old.candidateLastModified,
      );
      await (db.update(db.plugins)..where((p) => p.id.equals(old.id))).write(
        PluginsCompanion(
          enabled: const Value(true),
          shareUpdateUrl: old.updateUrl == old.candidateUpdateUrl
              ? const Value.absent()
              : const Value(false),
          updateUrl: old.candidateUpdateUrl == null
              ? const Value.absent()
              : Value(old.candidateUpdateUrl),
          autoUpdate: old.enabled && old.candidateUpdateUrl == old.updateUrl
              ? Value(old.autoUpdate)
              : const Value(false),
        ),
      );
      await (db.update(db.feeds)..where(
            (f) =>
                f.pluginId.equals(old.id) &
                (f.runStatus.equals('needsApproval') |
                    f.runStatus.equals('permissionPending') |
                    f.runStatus.equals('missingPlugin')),
          ))
          .write(const FeedsCompanion(runStatus: Value('ready')));
    });
  }

  Future<void> rollback(String id) async {
    await db.transaction(() async {
      final current = await plugin(id);
      if (current == null || current.previousManifestJson == null) {
        throw const FormatException('没有可回滚版本');
      }
      final previous = PluginManifest.parse(current.previousManifestJson!);
      await _checkParameters(current, previous);
      await _switch(current, previous);
      await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
        PluginsCompanion(
          blockedVersion: Value(current.version),
          previousManifestJson: const Value(null),
          previousVersion: const Value(null),
        ),
      );
    });
  }

  Future<PluginRepositoryIndex> refreshIndex(
    String value, {
    RssRefreshMode mode = RssRefreshMode.foreground,
    bool automatic = false,
  }) {
    final url = documentUrl(value, index: true).toString();
    return _indexChecks[url] ??= _refreshIndex(url, mode, automatic)
        .whenComplete(() {
          _indexChecks.remove(url);
        });
  }

  Future<PluginIndexRow?> _indexRow(String url) => (db.select(
    db.pluginIndexes,
  )..where((i) => i.url.equals(url))).getSingleOrNull();

  Future<PluginRepositoryIndex> _refreshIndex(
    String url,
    RssRefreshMode mode,
    bool automatic,
  ) async {
    final old = await _indexRow(url);
    if (automatic && old == null) throw const FormatException('仓库已移除');
    Future<bool> stillAuthorized() async => await _indexRow(url) == old;
    try {
      final response = await _transport.get(
        Uri.parse(url),
        maxBytes: 1024 * 1024,
        mode: mode,
        etag: old?.etag,
        lastModified: old?.lastModified,
        taskKey: 'plugin-index:${sha256.convert(utf8.encode(url))}',
        authorize: stillAuthorized,
      );
      return await db.transaction(() async {
        if (!await stillAuthorized()) throw const FormatException('仓库已变更或移除');
        if (response.notModified && old != null) {
          await (db.update(
            db.pluginIndexes,
          )..where((i) => i.url.equals(url))).write(
            PluginIndexesCompanion(
              lastCheckedAt: Value(_clock().toUtc()),
              lastError: const Value(null),
            ),
          );
          return parseIndex(old);
        }
        return saveDownloadedIndex(SourceDocument(Uri.parse(url), response));
      });
    } catch (_) {
      if (old != null) {
        await db.transaction(() async {
          if (!await stillAuthorized()) return;
          await (db.update(
            db.pluginIndexes,
          )..where((i) => i.url.equals(url))).write(
            PluginIndexesCompanion(
              lastCheckedAt: Value(_clock().toUtc()),
              lastError: const Value('目录检查失败'),
            ),
          );
        });
      }
      rethrow;
    }
  }

  static PluginRepositoryIndex parseIndex(PluginIndexRow row) =>
      PluginRepositoryIndex.parse(row.manifestJson, Uri.parse(row.url));

  Future<PluginRepositoryIndex> saveDownloadedIndex(
    SourceDocument document,
  ) async {
    final url = documentUrl(
      document.requestedUrl.toString(),
      index: true,
    ).toString();
    final response = document.response;
    final index = PluginRepositoryIndex.parse(document.body, response.finalUrl);
    final normalized = jsonEncode({
      'schemaVersion': 1,
      'type': 'wepseed-plugin-index',
      'name': index.name,
      'plugins': [
        for (final p in index.plugins)
          {'id': p.id, 'name': p.name, 'url': p.url.toString()},
      ],
    });
    await db
        .into(db.pluginIndexes)
        .insertOnConflictUpdate(
          PluginIndexesCompanion.insert(
            url: url,
            manifestJson: normalized,
            etag: Value(response.etag),
            lastModified: Value(response.lastModified),
            lastCheckedAt: Value(_clock().toUtc()),
            lastError: const Value(null),
          ),
        );
    return index;
  }

  Future<void> removeIndex(String url) =>
      (db.delete(db.pluginIndexes)..where((i) => i.url.equals(url))).go();

  /// Daily checks run only when the caller's network preferences allow it.
  Future<void> checkDue({
    RssRefreshMode mode = RssRefreshMode.background,
  }) async {
    final now = _clock().toUtc();
    bool due(DateTime? date, String key) {
      // Stable positive jitter (0-10%) spreads updates across publishers.
      final minutes = key.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) % 145);
      return date == null ||
          !now.isBefore(
            date.toUtc().add(Duration(hours: 24, minutes: minutes)),
          );
    }

    for (final row in await db.select(db.plugins).get()) {
      if (row.enabled &&
          row.autoUpdate &&
          row.updateUrl != null &&
          row.candidateManifestJson == null &&
          due(row.lastCheckedAt, row.id)) {
        try {
          await check(row.id, mode: mode, automatic: true);
        } catch (_) {
          /* keep last valid version */
        }
      }
    }
    for (final row in await db.select(db.pluginIndexes).get()) {
      if (due(row.lastCheckedAt, row.url)) {
        try {
          await refreshIndex(row.url, mode: mode, automatic: true);
        } catch (_) {
          /* keep last valid index */
        }
      }
    }
  }
}

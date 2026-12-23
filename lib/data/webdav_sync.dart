import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'db/app_database.dart';
import 'plugins/manifest.dart';
import 'plugins/parser.dart';
import 'plugins/plugin_rules.dart' show decodePluginObject;
import 'rss/feed_identity.dart';

const _snapshotLimit = 64 * 1024 * 1024;

class SyncError implements Exception {
  const SyncError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A portable subscription contains identity, not execution or device state.
class SnapshotFeed {
  SnapshotFeed({
    required this.id,
    required this.url,
    required this.title,
    this.pluginId,
    this.parameters = const {},
  });

  final String id, url, title;
  final String? pluginId;
  final Map<String, String> parameters;
  String get kind => pluginId == null ? 'standard' : 'plugin';
  String get identity => pluginId == null
      ? feedIdentityForUrl(url)
      : pluginIdentityKey(pluginId!, parameters);

  factory SnapshotFeed.fromRow(FeedRow row) => SnapshotFeed(
    id: row.id,
    url: row.url,
    title: row.title,
    pluginId: row.kind == 'plugin' ? row.pluginId : null,
    parameters: row.kind == 'plugin'
        ? Map<String, String>.from(jsonDecode(row.paramsJson) as Map)
        : const {},
  );

  factory SnapshotFeed.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'];
    if (kind != 'standard' && kind != 'plugin') {
      throw const SyncError('订阅类型无效');
    }
    final row = SnapshotFeed(
      id: json['id'] as String,
      url: json['url'] as String,
      title: json['title'] as String,
      pluginId: kind == 'plugin' ? json['pluginId'] as String : null,
      parameters: kind == 'plugin'
          ? Map<String, String>.from(json['parameters'] as Map)
          : const {},
    );
    if (json['identityKey'] != row.identity) {
      throw const SyncError('订阅身份不匹配');
    }
    return row;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'identityKey': identity,
    'url': url,
    'title': title,
    if (pluginId != null) 'pluginId': pluginId,
    if (pluginId != null) 'parameters': parameters,
  };
}

class SnapshotPlugin {
  SnapshotPlugin(this.manifest, this.updateUrl);
  final PluginManifest manifest;

  /// User-declared public metadata, excluding query strings, user info, and fragments.
  final String? updateUrl;
  static String? publicUpdateUrl(String? raw) {
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !isPluginHttpsUri(uri) ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.endsWith('.json')) {
      return null;
    }
    return uri.toString();
  }

  factory SnapshotPlugin.fromJson(Map<String, dynamic> json) {
    final manifest = PluginManifest.parse(json['manifestJson'] as String);
    final url = json['updateUrl'] as String?;
    if (url != null && publicUpdateUrl(url) != url) {
      throw const SyncError('同步插件发布地址包含私密信息或无效');
    }
    return SnapshotPlugin(manifest, url);
  }

  factory SnapshotPlugin.fromRow(PluginRow row) => SnapshotPlugin(
    PluginManifest.parse(row.manifestJson),
    row.shareUpdateUrl ? publicUpdateUrl(row.updateUrl) : null,
  );

  Map<String, dynamic> toJson() => {
    'manifestJson': manifest.rawJson,
    if (updateUrl != null) 'updateUrl': updateUrl,
  };
}

class SnapshotScene {
  const SnapshotScene(this.id, this.name, this.sortOrder, this.feedIds);
  final String id, name;
  final int sortOrder;
  final Set<String> feedIds;

  factory SnapshotScene.fromJson(Map<String, dynamic> json) {
    final members = List<String>.from(json['feedIds'] as List);
    if (members.toSet().length != members.length) {
      throw const SyncError('场景成员重复');
    }
    return SnapshotScene(
      json['id'] as String,
      json['name'] as String,
      json['sortOrder'] as int,
      members.toSet(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sortOrder': sortOrder,
    'feedIds': feedIds.toList()..sort(),
  };
}

/// Permission summaries are device-local and are presented before activation.
class SyncPluginReview {
  const SyncPluginReview({
    required this.plugin,
    this.previous,
    required this.reason,
    this.canActivate = true,
  });

  final SnapshotPlugin plugin;
  final SnapshotPlugin? previous;
  final String reason;
  final bool canActivate;
}

/// A malformed or future format must never look like an empty library when
/// we write back. Keep the same DAV file name for v1 migration.
class LibrarySnapshot {
  LibrarySnapshot({
    Map<String, SnapshotFeed>? feeds,
    Map<String, int>? read,
    Map<String, ArticleRow>? saved,
    Map<String, SnapshotPlugin>? plugins,
    Map<String, SnapshotScene>? scenes,
  }) : feeds = feeds ?? {},
       read = read ?? {},
       saved = saved ?? {},
       plugins = plugins ?? {},
       scenes = scenes ?? {};

  /// Indexed by stable identity, never by raw URL for plugin subscriptions.
  final Map<String, SnapshotFeed> feeds;
  final Map<String, int> read;
  final Map<String, ArticleRow> saved;
  final Map<String, SnapshotPlugin> plugins;
  final Map<String, SnapshotScene> scenes;

  factory LibrarySnapshot.decode(String source) {
    try {
      final data = decodePluginObject(
        source,
        maxBytes: _snapshotLimit,
        allowNull: true,
      );
      final version = data['version'];
      if (version != 1 && version != 2) {
        throw const SyncError('同步文件版本不兼容');
      }
      final result = LibrarySnapshot();
      if (version == 1) {
        final legacy = Map<String, String>.from(data['feeds'] as Map);
        for (final entry in legacy.entries) {
          final f = SnapshotFeed(
            id: feedIdForUrl(entry.key),
            url: entry.key,
            title: entry.value,
          );
          result.feeds[f.identity] = f;
        }
      } else {
        for (final entry in (data['feeds'] as Map<String, dynamic>).entries) {
          final f = SnapshotFeed.fromJson(entry.value as Map<String, dynamic>);
          if (entry.key != f.identity) {
            throw const SyncError('订阅索引无效');
          }
          result.feeds[entry.key] = f;
        }
        for (final entry in (data['plugins'] as Map<String, dynamic>).entries) {
          final p = SnapshotPlugin.fromJson(
            entry.value as Map<String, dynamic>,
          );
          if (entry.key != p.manifest.id) {
            throw const SyncError('插件身份不匹配');
          }
          result.plugins[entry.key] = p;
        }
        for (final value in data['scenes'] as List) {
          final s = SnapshotScene.fromJson(value as Map<String, dynamic>);
          if (result.scenes.containsKey(s.id)) {
            throw const SyncError('场景身份重复');
          }
          result.scenes[s.id] = s;
        }
      }
      result.read.addAll(Map<String, int>.from(data['read'] as Map));
      for (final item in data['saved'] as List) {
        final record = Map<String, dynamic>.from(item as Map);
        // v1 ArticleRow predates the body-origin marker.
        record.putIfAbsent('bodyOrigin', () => 'unknown');
        final article = ArticleRow.fromJson(record);
        if (result.saved.containsKey(article.id)) {
          throw const SyncError('收藏数据重复');
        }
        result.saved[article.id] = article;
      }
      result.validate();
      return result;
    } on SyncError {
      rethrow;
    } catch (_) {
      throw const SyncError('同步文件格式无效，未覆盖现有书架');
    }
  }

  void validate() {
    final byId = <String, SnapshotFeed>{};
    final pluginPattern = RegExp(r'^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$');
    for (final f in feeds.values) {
      final uri = Uri.tryParse(f.url);
      if (uri == null || uri.host.isEmpty || f.title.trim().isEmpty) {
        throw const SyncError('订阅地址或名称无效');
      }
      if (f.pluginId == null) {
        if (!{'http', 'https'}.contains(uri.scheme) ||
            f.id != feedIdForUrl(f.url)) {
          throw const SyncError('标准订阅身份无效');
        }
      } else {
        if (!pluginPattern.hasMatch(f.pluginId!) ||
            f.pluginId!.length > 128 ||
            !isPluginHttpsUri(uri) ||
            f.id != pluginFeedId(f.pluginId!, f.parameters) ||
            f.parameters.entries.any(
              (e) =>
                  !RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(e.key) ||
                  e.value.isEmpty ||
                  e.value != e.value.trim(),
            )) {
          throw const SyncError('插件订阅身份或参数无效');
        }
        final p = plugins[f.pluginId];
        if (p != null) {
          final effective = p.manifest.effectiveParameters(f.parameters);
          if (effective.length != f.parameters.length ||
              effective.entries.any((e) => f.parameters[e.key] != e.value)) {
            throw const SyncError('插件订阅参数不完整');
          }
        }
      }
      if (byId.containsKey(f.id)) {
        throw const SyncError('订阅身份重复');
      }
      byId[f.id] = f;
    }
    for (final s in scenes.values) {
      if (s.id.trim().isEmpty ||
          s.id == 'all' ||
          s.id == 'unclassified' ||
          s.name.trim().isEmpty ||
          s.sortOrder < 0 ||
          !s.feedIds.every(byId.containsKey)) {
        throw const SyncError('场景或订阅关系无效');
      }
    }
    for (final entry in read.entries) {
      if (!RegExp(r'^a_[0-9a-f]{20}$').hasMatch(entry.key) ||
          entry.value < 0 ||
          entry.value > 253402300799) {
        throw const SyncError('已读记录无效');
      }
    }
    for (final article in saved.values) {
      if (!byId.containsKey(article.feedId) ||
          article.guid.isEmpty ||
          article.id != articleIdForGuid(article.feedId, article.guid) ||
          !article.isBookmarked) {
        throw const SyncError('收藏数据不完整');
      }
    }
  }

  String encode() => jsonEncode({
    'version': 2,
    'feeds': {for (final e in feeds.entries) e.key: e.value.toJson()},
    'plugins': {for (final e in plugins.entries) e.key: e.value.toJson()},
    'scenes': [for (final s in scenes.values) s.toJson()],
    'read': read,
    // Existing bookmark snapshots remain portable. Other bodies are not sent.
    'saved': [for (final a in saved.values) a.toJson()],
  });

  /// Previous bookmark membership distinguishes an explicit unsave from a new
  /// device. Scenes merge as a union so old v1/partial device state can't
  /// silently remove relations.
  void mergeLibrary(LibrarySnapshot local, Set<String> previous) {
    feeds.addAll(local.feeds);
    for (final s in local.scenes.values) {
      final old = scenes[s.id];
      scenes[s.id] = SnapshotScene(s.id, s.name, s.sortOrder, {
        ...?old?.feedIds,
        ...s.feedIds,
      });
    }
    for (final entry in local.read.entries) {
      read.update(
        entry.key,
        (v) => v > entry.value ? v : entry.value,
        ifAbsent: () => entry.value,
      );
    }
    saved.removeWhere(
      (id, _) => previous.contains(id) && !local.saved.containsKey(id),
    );
    for (final entry in local.saved.entries) {
      if (!previous.contains(entry.key) || saved.containsKey(entry.key)) {
        saved[entry.key] = entry.value;
      }
    }
  }
}

bool _sameManifest(SnapshotPlugin a, SnapshotPlugin b) =>
    canonicalPluginJson(a.manifest.rawJson) ==
    canonicalPluginJson(b.manifest.rawJson);

// null means the deletion history is damaged, never a first sync.
Future<Set<String>?> _readBookmarks(File file) async {
  var found = false;
  for (final candidate in [file, File('${file.path}.bak')]) {
    if (!await candidate.exists()) continue;
    found = true;
    try {
      final ids = jsonDecode(utf8.decode(await candidate.readAsBytes()));
      if (ids is List && ids.every((id) => id is String && id.isNotEmpty)) {
        return ids.cast<String>().toSet();
      }
    } on FormatException {
      continue;
    }
  }
  return found ? null : <String>{};
}

Future<void> _writeBookmarks(File file, Iterable<String> ids) async {
  final data = jsonEncode(ids.toList());
  // Mirror the same completed sync. An older generation can replay unsaves.
  for (final path in ['${file.path}.bak', file.path]) {
    final temp = File('$path.tmp');
    await temp.writeAsString(data, flush: true);
    await temp.rename(path);
  }
}

class WebDavSync {
  WebDavSync(this.db, this.client);
  final AppDatabase db;
  final http.Client client;

  Future<String> run(
    String folder,
    String user,
    String password, {
    Directory? directory,
    Future<void> Function()? refresh,
    Future<bool> Function(List<SyncPluginReview>)? confirmPlugins,
    Future<bool> Function()? confirmBookmarkRecovery,
  }) async {
    final base = Uri.tryParse(folder.trim());
    if (base == null ||
        base.scheme != 'https' ||
        base.host.isEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        base.userInfo.isNotEmpty) {
      throw const SyncError('请填写已有的 HTTPS WebDAV 目录');
    }
    final uri = base.replace(
      pathSegments: [
        ...base.pathSegments.where((s) => s.isNotEmpty),
        'wepseed-v1.json',
      ],
    );
    final key = sha256.convert(utf8.encode('$uri\n$user'));
    final dir = directory ?? await getApplicationSupportDirectory();
    final file = File('${dir.path}/wepseed-$key.json');
    final previous = await _readBookmarks(file);
    if (previous == null && await confirmBookmarkRecovery?.call() != true) {
      throw const SyncError('本机收藏同步记录损坏，已停止同步，未修改两端收藏');
    }

    Future<http.Response> request(
      String method, {
      String? body,
      String? tag,
    }) async {
      final req = http.Request(method, uri)..followRedirects = false;
      req.headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode('$user:$password'))}';
      if (body != null) {
        req.headers[tag == null ? 'If-None-Match' : 'If-Match'] = tag ?? '*';
        req.headers['Content-Type'] = 'application/json; charset=utf-8';
        req.bodyBytes = utf8.encode(body);
      }
      Future<http.Response> receive() async {
        final incoming = await client.send(req);
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in incoming.stream) {
          if (bytes.length + chunk.length > _snapshotLimit) {
            throw const SyncError('同步快照超过 64 MiB，未覆盖书架');
          }
          bytes.add(chunk);
        }
        return http.Response.bytes(
          bytes.takeBytes(),
          incoming.statusCode,
          headers: incoming.headers,
        );
      }

      final response = await receive().timeout(const Duration(seconds: 45));
      if (response.statusCode == 412) {
        throw const SyncError('另一台设备刚刚更新了书架，请重新同步');
      }
      if (!(method == 'GET' ? {200, 404} : {200, 201, 204}).contains(
        response.statusCode,
      )) {
        throw SyncError('WebDAV 请求失败 (HTTP ${response.statusCode})');
      }
      return response;
    }

    final res = await request('GET');
    final tag = res.headers['etag'];
    if (res.statusCode == 200 && (tag == null || tag.startsWith('W/'))) {
      throw const SyncError('服务器缺少强 ETag，无法安全合并');
    }
    final remote = res.statusCode == 404
        ? LibrarySnapshot()
        : LibrarySnapshot.decode(utf8.decode(res.bodyBytes));

    final feeds = await db.select(db.feeds).get();
    final plugins = await db.select(db.plugins).get();
    final scenes = await db.select(db.scenes).get();
    final memberships = await db.select(db.sceneFeeds).get();
    final articles = await (db.select(
      db.articles,
    )..where((a) => a.isBookmarked)).get();
    final reads = await db
        .customSelect('SELECT id, read_at FROM articles WHERE is_read = 1')
        .get();
    final persistentReads = await db.select(db.syncedArticleReads).get();
    final local = LibrarySnapshot(
      feeds: {
        for (final r in feeds)
          SnapshotFeed.fromRow(r).identity: SnapshotFeed.fromRow(r),
      },
      plugins: {for (final p in plugins) p.id: SnapshotPlugin.fromRow(p)},
      scenes: {
        for (final s in scenes)
          s.id: SnapshotScene(s.id, s.name, s.sortOrder, {
            for (final m in memberships.where((m) => m.sceneId == s.id))
              m.feedId,
          }),
      },
      read: {
        for (final r in persistentReads)
          r.id: r.readAt.millisecondsSinceEpoch ~/ 1000,
        for (final r in reads)
          r.read<String>('id'): r.readNullable<int>('read_at') ?? 0,
      },
      saved: {for (final a in articles) a.id: a},
    );
    for (final r in persistentReads) {
      final seconds = r.readAt.millisecondsSinceEpoch ~/ 1000;
      if ((local.read[r.id] ?? 0) < seconds) local.read[r.id] = seconds;
    }

    // Plan all changes before network writes or database mutation.
    // Keep conflict candidates rather than swapping an authorised manifest.
    final localRows = {for (final p in plugins) p.id: p};
    final reviews = <SyncPluginReview>[];
    final silent = <String>{};
    final incoming = Map<String, SnapshotPlugin>.from(remote.plugins);
    // Only an explicitly approved recovery may discard deletion history.
    remote.mergeLibrary(local, res.statusCode == 404 ? {} : previous ?? {});

    Iterable<Map<String, String>> valuesFor(String id) => remote.feeds.values
        .where((f) => f.pluginId == id)
        .map((f) => f.parameters);

    // Local-only manifests (including disabled and zero-feed installs) travel
    // without carrying their device-local enable state.
    for (final entry in local.plugins.entries) {
      remote.plugins.putIfAbsent(entry.key, () => entry.value);
    }
    for (final entry in incoming.entries) {
      final id = entry.key;
      final candidate = entry.value;
      final current = local.plugins[id];
      final row = localRows[id];
      if (current == null) {
        reviews.add(SyncPluginReview(plugin: candidate, reason: '新设备授权'));
        continue;
      }
      final version = comparePluginVersions(
        candidate.manifest.version,
        current.manifest.version,
      );
      final same = _sameManifest(candidate, current);
      final bindingAlreadyLocal =
          candidate.updateUrl != null && candidate.updateUrl == row?.updateUrl;
      final optedOut = bindingAlreadyLocal && row?.shareUpdateUrl != true;
      final sameBinding =
          candidate.updateUrl == current.updateUrl ||
          bindingAlreadyLocal ||
          (same && candidate.updateUrl == null);
      if (optedOut) {
        // A previously exported link must not be copied back after this
        // device explicitly turns sharing off, even though it remains bound.
        remote.plugins[id] = SnapshotPlugin(candidate.manifest, null);
      }
      if (same && sameBinding) {
        if (row?.enabled != true) {
          reviews.add(
            SyncPluginReview(
              plugin: candidate,
              previous: current,
              reason: '尚未授权',
            ),
          );
        }
        // Preserve public metadata when either device lacks a link.
        remote.plugins[id] = SnapshotPlugin(
          current.manifest,
          optedOut ? null : current.updateUrl ?? candidate.updateUrl,
        );
        continue;
      }

      if (version < 0) {
        // Never downgrade local software, even after confirmation.
        final compatible = candidate.manifest.isParameterCompatibleWith(
          current.manifest,
          valuesFor(id),
        );
        if (sameBinding &&
            compatible &&
            !current.manifest.hasExpandedPermissionsFrom(candidate.manifest)) {
          remote.plugins[id] = current;
        } else {
          reviews.add(
            SyncPluginReview(
              plugin: candidate,
              previous: current,
              reason: '服务器版本较旧且内容或发布地址冲突，不会降级',
              canActivate: false,
            ),
          );
        }
        continue;
      }
      final compatible = current.manifest.isParameterCompatibleWith(
        candidate.manifest,
        valuesFor(id),
      );
      if (version > 0 &&
          compatible &&
          sameBinding &&
          !candidate.manifest.hasExpandedPermissionsFrom(current.manifest) &&
          row?.enabled == true &&
          row?.blockedVersion != candidate.manifest.version) {
        silent.add(id);
      } else {
        reviews.add(
          SyncPluginReview(
            plugin: candidate,
            previous: current,
            reason: !compatible
                ? '已有参数不兼容'
                : !sameBinding
                ? '发布地址变更'
                : version == 0 && !same
                ? '同版本内容不一致'
                : '权限或授权状态变更',
            canActivate: compatible,
          ),
        );
      }
    }

    // This rejects inconsistent parameter/relationship data before any write,
    // including a conflict whose manifest cannot describe the combined feeds.
    try {
      remote.validate();
    } catch (_) {
      throw const SyncError('合并后插件参数或场景关系冲突，未覆盖两端数据');
    }
    final approved =
        reviews.isNotEmpty &&
        (await confirmPlugins?.call(List.unmodifiable(reviews)) ?? false);
    final reviewById = {for (final r in reviews) r.plugin.manifest.id: r};

    final body = remote.encode();
    if (body.length > _snapshotLimit ||
        utf8.encode(body).length > _snapshotLimit) {
      throw const SyncError('同步快照超过 64 MiB，未覆盖书架');
    }
    if (res.statusCode == 404 || body != utf8.decode(res.bodyBytes)) {
      await request('PUT', body: body, tag: res.statusCode == 404 ? null : tag);
    }

    final added = remote.feeds.length - feeds.length;
    final now = DateTime.now();
    final byId = {for (final f in remote.feeds.values) f.id: f};
    final disabled = <String>{};
    await db.transaction(() async {
      for (final entry in incoming.entries) {
        final id = entry.key;
        final incomingPlugin = entry.value;
        final row = localRows[id];
        final review = reviewById[id];
        final activate =
            silent.contains(id) || (approved && review?.canActivate == true);
        final existing = await (db.select(
          db.plugins,
        )..where((p) => p.id.equals(id))).getSingleOrNull();
        if (existing != row) {
          throw const SyncError('同步时插件已被修改，请重新同步');
        }
        // A deferred restore is persisted but cannot run or auto-update.
        if (row == null) {
          await db
              .into(db.plugins)
              .insert(
                PluginsCompanion.insert(
                  id: id,
                  version: incomingPlugin.manifest.version,
                  manifestJson: incomingPlugin.manifest.rawJson,
                  sourceType: 'sync',
                  updateUrl: Value(incomingPlugin.updateUrl),
                  shareUpdateUrl: Value(incomingPlugin.updateUrl != null),
                  enabled: Value(activate),
                  autoUpdate: const Value(false),
                ),
              );
          if (!activate) disabled.add(id);
          continue;
        }
        if (review != null && !activate) {
          disabled.add(id);
          await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
            PluginsCompanion(
              enabled: const Value(false),
              autoUpdate: const Value(false),
              candidateManifestJson: Value(incomingPlugin.manifest.rawJson),
              candidateUpdateUrl: Value(incomingPlugin.updateUrl),
              lastError: const Value('同步插件等待授权'),
            ),
          );
        } else if (activate) {
          final nextManifest = incomingPlugin.manifest;
          final same = _sameManifest(incomingPlugin, local.plugins[id]!);
          await (db.update(db.plugins)..where((p) => p.id.equals(id))).write(
            PluginsCompanion(
              manifestJson: Value(nextManifest.rawJson),
              version: Value(nextManifest.version),
              previousManifestJson: same
                  ? const Value.absent()
                  : Value(row.manifestJson),
              previousVersion: same ? const Value.absent() : Value(row.version),
              updateUrl: incomingPlugin.updateUrl == null
                  ? const Value.absent()
                  : Value(incomingPlugin.updateUrl),
              shareUpdateUrl:
                  incomingPlugin.updateUrl == null ||
                      incomingPlugin.updateUrl == row.updateUrl
                  ? const Value.absent()
                  : const Value(true),
              enabled: const Value(true),
              autoUpdate: review == null
                  ? const Value.absent()
                  : const Value(false),
              etag: same ? const Value.absent() : const Value(null),
              lastModified: same ? const Value.absent() : const Value(null),
              candidateManifestJson: const Value(null),
              candidateUpdateUrl: const Value(null),
              candidateEtag: const Value(null),
              candidateLastModified: const Value(null),
              lastError: const Value(null),
            ),
          );
          if (!same) {
            await (db.update(
              db.feeds,
            )..where((f) => f.pluginId.equals(id))).write(
              const FeedsCompanion(
                etag: Value(null),
                lastModified: Value(null),
              ),
            );
          }
          await (db.update(db.feeds)..where(
                (f) =>
                    f.pluginId.equals(id) &
                    f.runStatus.isIn(['needsApproval', 'missingPlugin']),
              ))
              .write(const FeedsCompanion(runStatus: Value('ready')));
        }
      }
      // Existing local-only plugins may already be disabled.
      final available = await db.select(db.plugins).get();
      final installed = {for (final p in available) p.id: p};
      for (final p in available) {
        if (!p.enabled) disabled.add(p.id);
      }

      await db.batch((b) {
        for (final f in remote.feeds.values) {
          final status = f.pluginId == null
              ? 'ready'
              : !installed.containsKey(f.pluginId)
              ? 'missingPlugin'
              : disabled.contains(f.pluginId)
              ? 'needsApproval'
              : 'ready';
          if (!local.feeds.containsKey(f.identity)) {
            b.insert(
              db.feeds,
              FeedsCompanion.insert(
                id: f.id,
                title: f.title,
                url: f.url,
                kind: Value(f.kind),
                identityKey: Value(f.identity),
                pluginId: Value(f.pluginId),
                paramsJson: Value(jsonEncode(f.parameters)),
                runStatus: Value(status),
                createdAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
          } else if (status != 'ready') {
            b.update(
              db.feeds,
              FeedsCompanion(runStatus: Value(status)),
              where: (t) => t.id.equals(f.id),
            );
          }
        }
        for (final s in remote.scenes.values) {
          b.insert(
            db.scenes,
            ScenesCompanion.insert(
              id: s.id,
              name: s.name,
              sortOrder: Value(s.sortOrder),
            ),
            mode: InsertMode.insertOrIgnore,
          );
          for (final id in s.feedIds) {
            b.insert(
              db.sceneFeeds,
              SceneFeedsCompanion.insert(sceneId: s.id, feedId: id),
              mode: InsertMode.insertOrIgnore,
            );
          }
        }
        for (final article in remote.saved.values) {
          if (local.saved.containsKey(article.id)) continue;
          var a = article;
          final feed = byId[a.feedId]!;
          if (feed.pluginId != null) {
            final p = installed[feed.pluginId];
            final manifest = p == null
                ? null
                : PluginManifest.parse(p.manifestJson);
            // A restored plugin's cached text remains readable without
            // creating requests to unapproved media or embedded resources.
            final base = Uri.parse(feed.url);
            final html = manifest != null && manifest.permits(base)
                ? sanitizePluginHtml(manifest, a.contentHtml ?? '', base)
                : sanitizePluginHtmlForDisplay(a.contentHtml ?? '');
            final link = Uri.tryParse(a.link ?? '');
            a = a.copyWithCompanion(
              ArticlesCompanion(
                contentHtml: Value(html),
                imageUrl: const Value(null),
                enclosureUrl: const Value(null),
                enclosureMime: const Value(null),
                enclosureLength: const Value(null),
                link: Value(
                  link != null && manifest?.permits(link) == true
                      ? a.link
                      : null,
                ),
                bodyOrigin: const Value('unknown'),
              ),
            );
          }
          b.insert(db.articles, a, mode: InsertMode.insertOrIgnore);
          b.update(
            db.articles,
            ArticlesCompanion(
              isBookmarked: const Value(true),
              bookmarkedAt: Value(a.bookmarkedAt ?? now),
            ),
            where: (t) => t.id.equals(a.id),
          );
        }
        for (final id in local.saved.keys.where(
          (id) => !remote.saved.containsKey(id),
        )) {
          b.update(
            db.articles,
            const ArticlesCompanion(
              isBookmarked: Value(false),
              bookmarkedAt: Value(null),
            ),
            where: (t) => t.id.equals(id),
          );
        }
      });
      // Persist not-yet-fetched IDs; scoped or disabled feeds may only pull
      // later, even after a restart.
      for (final entry in remote.read.entries) {
        final date = DateTime.fromMillisecondsSinceEpoch(
          entry.value * 1000,
          isUtc: true,
        );
        final old = await (db.select(
          db.syncedArticleReads,
        )..where((r) => r.id.equals(entry.key))).getSingleOrNull();
        if (old == null || old.readAt.isBefore(date)) {
          await db
              .into(db.syncedArticleReads)
              .insertOnConflictUpdate(
                SyncedArticleReadsCompanion.insert(id: entry.key, readAt: date),
              );
        }
        await (db.update(db.articles)..where(
              (a) =>
                  a.id.equals(entry.key) &
                  (a.isRead.equals(false) |
                      a.readAt.isNull() |
                      a.readAt.isSmallerThanValue(date)),
            ))
            .write(
              ArticlesCompanion(isRead: const Value(true), readAt: Value(date)),
            );
      }
    });
    await _writeBookmarks(file, remote.saved.keys);
    var refreshed = true;
    try {
      await refresh?.call();
    } catch (_) {
      refreshed = false;
    }
    final deferred = reviews.where((r) => !approved || !r.canActivate).length;
    return '${refreshed ? '' : '刷新失败 · '}已合并 ${remote.feeds.length} 个订阅 · '
        '${remote.saved.length} 篇收藏${added > 0 ? '，新增 $added 个源' : ''}'
        '${deferred > 0 ? ' · $deferred 个插件待授权' : ''}';
  }
}

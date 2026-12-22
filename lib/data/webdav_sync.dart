import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'db/app_database.dart';
import 'rss/feed_identity.dart';

class SyncError implements Exception {
  const SyncError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Accept only a complete snapshot. A malformed or future format must never
/// look like an empty library when we write back.
class LibrarySnapshot {
  LibrarySnapshot(this.feeds, this.read, this.saved);
  final Map<String, String> feeds;
  final Map<String, int> read;
  final Map<String, ArticleRow> saved;

  factory LibrarySnapshot.decode(String source) {
    final data = jsonDecode(source) as Map;
    if (data['version'] != 1) throw const SyncError('同步文件版本不兼容');
    final feeds = Map<String, String>.from(data['feeds'] as Map);
    final read = Map<String, int>.from(data['read'] as Map);
    final saved = <String, ArticleRow>{};
    final ids = <String>{};
    for (final url in feeds.keys) {
      final uri = Uri.parse(url);
      if (!{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
        throw const SyncError('订阅地址无效');
      }
      ids.add(feedIdForUrl(url));
    }
    for (final item in data['saved'] as List) {
      final article = ArticleRow.fromJson(item as Map<String, dynamic>);
      if (!ids.contains(article.feedId) ||
          article.id != articleIdForGuid(article.feedId, article.guid) ||
          !article.isBookmarked) {
        throw const SyncError('收藏数据不完整');
      }
      saved[article.id] = article;
    }
    return LibrarySnapshot(feeds, read, saved);
  }
  String encode() => jsonEncode({
    'version': 1,
    'feeds': feeds,
    'read': read,
    'saved': [for (final a in saved.values) a.toJson()],
  });

  // Previous membership distinguishes an explicit unsave from a new device.
  void merge(LibrarySnapshot local, Set<String> previous) {
    feeds.addAll(local.feeds);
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
    final previous = await file.exists()
        ? Set<String>.from(jsonDecode(await file.readAsString()) as List)
        : <String>{};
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
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 45));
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
        ? LibrarySnapshot({}, {}, {})
        : LibrarySnapshot.decode(utf8.decode(res.bodyBytes));
    final feeds = await db.select(db.feeds).get();
    final articles = await (db.select(
      db.articles,
    )..where((a) => a.isBookmarked)).get();
    final reads = await db
        .customSelect('SELECT id, read_at FROM articles WHERE is_read = 1')
        .get();
    final local = LibrarySnapshot(
      {for (final f in feeds) f.url: f.title},
      {
        for (final r in reads)
          r.read<String>('id'): r.readNullable<int>('read_at') ?? 0,
      },
      {for (final a in articles) a.id: a},
    );
    remote.merge(local, res.statusCode == 404 ? {} : previous);
    final body = remote.encode();
    if (res.statusCode == 404 || body != utf8.decode(res.bodyBytes)) {
      await request('PUT', body: body, tag: res.statusCode == 404 ? null : tag);
    }
    final added = remote.feeds.length - feeds.length;
    await db.transaction(() async {
      final now = DateTime.now();
      await db.batch((b) {
        for (final f in remote.feeds.entries) {
          if (local.feeds.containsKey(f.key)) continue;
          b.insert(
            db.feeds,
            FeedsCompanion.insert(
              id: feedIdForUrl(f.key),
              title: f.value,
              url: f.key,
              createdAt: now,
            ),
            mode: InsertMode.insertOrIgnore,
          );
        }
        for (final a in remote.saved.values) {
          if (local.saved.containsKey(a.id)) continue;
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
    });
    await file.writeAsString(
      jsonEncode(remote.saved.keys.toList()),
      flush: true,
    );
    var refreshed = true;
    try {
      await refresh?.call();
    } catch (_) {
      refreshed = false;
    }
    // A new device only has article IDs after its first successful pull.
    await db.batch((b) {
      for (final r in remote.read.entries) {
        if (local.read.containsKey(r.key)) continue;
        b.update(
          db.articles,
          ArticlesCompanion(
            isRead: const Value(true),
            readAt: Value(DateTime.fromMillisecondsSinceEpoch(r.value * 1000)),
          ),
          where: (t) => t.id.equals(r.key),
        );
      }
    });
    return '${refreshed ? '' : '刷新失败 · '}已合并 ${remote.feeds.length} 个订阅 · ${remote.saved.length} 篇收藏${added > 0 ? '，新增 $added 个源' : ''}';
  }
}

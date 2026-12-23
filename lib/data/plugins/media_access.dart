import 'dart:async';
import 'dart:io';
import 'dart:math';
import '../rss/rss_refresh_config.dart';
import 'scheduler.dart';

import '../db/app_database.dart';
import '../models/models.dart';
import 'manifest.dart';
import 'transport.dart';

/// Only a DB-backed enclosure belonging to the currently accepted manifest
/// may be fetched. The Article object itself is UI data, not authorization.
class PluginMediaAccess {
  PluginMediaAccess._(
    this.db,
    this.articleId,
    this.feed,
    this.plugin,
    this.uri,
    this.mediaType,
    this.enclosureMime,
    this.enclosureLength,
    this.manifest,
  );
  final AppDatabase db;
  final String articleId;
  final FeedRow feed;
  final PluginRow plugin;
  final Uri uri;
  final String mediaType;
  final String? enclosureMime;
  final int? enclosureLength;
  final PluginManifest manifest;

  static const _blockedStatuses = {
    'missingPlugin',
    'needsApproval',
    'permissionPending',
  };
  static Future<PluginMediaAccess> authorize(
    AppDatabase db,
    Article article,
  ) async {
    if (article.source.kind != 'plugin' || !article.hasPlayableMedia) _denied();
    final feed = await (db.select(
      db.feeds,
    )..where((t) => t.id.equals(article.source.id))).getSingleOrNull();
    if (feed == null ||
        feed.kind != 'plugin' ||
        feed.pluginId == null ||
        feed.pluginId != article.source.pluginId ||
        _blockedStatuses.contains(feed.runStatus)) {
      _denied();
    }
    final plugin = await (db.select(
      db.plugins,
    )..where((t) => t.id.equals(feed.pluginId!))).getSingleOrNull();
    if (plugin == null || !plugin.enabled) _denied();
    final row = await (db.select(
      db.articles,
    )..where((t) => t.id.equals(article.id))).getSingleOrNull();
    if (row == null ||
        row.feedId != feed.id ||
        row.enclosureUrl != article.enclosureUrl ||
        row.enclosureMime != article.enclosureMime ||
        row.enclosureLength != article.enclosureLength ||
        !{'audio', 'video'}.contains(row.mediaType) ||
        row.mediaType != articleMediaTypeToDb(article.mediaType)) {
      _denied();
    }
    final manifest = PluginManifest.parse(plugin.manifestJson);
    final url = Uri.tryParse(row.enclosureUrl ?? '');
    if (url == null ||
        !manifest.permits(url) ||
        manifest.id != plugin.id ||
        manifest.version != plugin.version) {
      _denied();
    }
    PluginTransport.validateUri(url, allowedOrigins: manifest.origins.toSet());
    return PluginMediaAccess._(
      db,
      row.id,
      feed,
      plugin,
      url,
      row.mediaType,
      row.enclosureMime,
      row.enclosureLength,
      manifest,
    );
  }

  Future<bool> stillAuthorized() async {
    try {
      final currentFeed = await (db.select(
        db.feeds,
      )..where((t) => t.id.equals(feed.id))).getSingleOrNull();
      if (currentFeed == null ||
          currentFeed.kind != 'plugin' ||
          currentFeed.pluginId != plugin.id ||
          _blockedStatuses.contains(currentFeed.runStatus) ||
          currentFeed.createdAt != feed.createdAt ||
          currentFeed.identityKey != feed.identityKey ||
          currentFeed.paramsJson != feed.paramsJson) {
        return false;
      }
      final currentPlugin = await (db.select(
        db.plugins,
      )..where((t) => t.id.equals(plugin.id))).getSingleOrNull();
      if (currentPlugin == null ||
          !currentPlugin.enabled ||
          currentPlugin.version != plugin.version ||
          currentPlugin.manifestJson != plugin.manifestJson) {
        return false;
      }
      final currentArticle = await (db.select(
        db.articles,
      )..where((t) => t.id.equals(articleId))).getSingleOrNull();
      return currentArticle != null &&
          currentArticle.feedId == feed.id &&
          currentArticle.enclosureUrl == uri.toString() &&
          currentArticle.enclosureMime == enclosureMime &&
          currentArticle.enclosureLength == enclosureLength &&
          currentArticle.mediaType == mediaType;
    } catch (_) {
      return false;
    }
  }

  /// Scoped change watchers; only changes that revoke the exact permission
  /// tuple stop playback. Refreshes of title/read state do not interrupt audio.
  List<StreamSubscription<dynamic>> watchRevocation(void Function() revoke) {
    var fired = false;
    Future<void> check() async {
      if (fired) return;
      if (!await stillAuthorized() && !fired) {
        fired = true;
        revoke();
      }
    }

    void error(Object _, StackTrace _) {
      if (!fired) {
        fired = true;
        revoke();
      }
    }

    return [
      (db.select(db.feeds)..where((t) => t.id.equals(feed.id)))
          .watchSingleOrNull()
          .listen((_) => unawaited(check()), onError: error),
      (db.select(db.plugins)..where((t) => t.id.equals(plugin.id)))
          .watchSingleOrNull()
          .listen((_) => unawaited(check()), onError: error),
      (db.select(db.articles)..where((t) => t.id.equals(articleId)))
          .watchSingleOrNull()
          .listen((_) => unawaited(check()), onError: error),
    ];
  }

  static Never _denied() =>
      throw const PluginFailure(PluginFailureKind.blocked, '插件媒体尚未获授权或来源已变化');
}

/// The player sees one session URL. Range reads stream directly without
/// downloading the entire enclosure or passing origin credentials to it.
class PluginMediaStream {
  PluginMediaStream._(this.access, this.server);
  final PluginMediaAccess access;
  final HttpServer server;
  final _clients = <PinnedHttpClient>{};
  bool _closed = false;
  late final uri = Uri.http(
    '127.0.0.1:${server.port}',
    '/${List.generate(4, (_) => Random.secure().nextInt(1 << 31)).join('-')}',
  );
  static Future<PluginMediaStream> open(PluginMediaAccess access) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final stream = PluginMediaStream._(access, server);
    server.listen(stream._serve);
    return stream;
  }

  Future<void> _serve(HttpRequest call) async {
    final output = call.response;
    try {
      if (_closed ||
          call.uri.path != uri.path ||
          !{'HEAD', 'GET'}.contains(call.method) ||
          !await access.stillAuthorized()) {
        output.statusCode = 403;
        return;
      }
      final scheduler = PluginScheduler(access.db);
      var target = access.uri;
      for (int hop = 0; hop <= 5; hop++) {
        PluginTransport.validateUri(
          target,
          allowedOrigins: access.manifest.origins.toSet(),
        );
        if (_closed) return;
        final client = PinnedHttpClient(
          target,
          const Duration(seconds: 15),
          autoUncompress: false,
        );
        _clients.add(client);
        try {
          final response = await scheduler.run(
            target.host,
            RssRefreshMode.foreground,
            () async {
              final request = await client.client.openUrl(call.method, target);
              request.followRedirects = false;
              request.headers.set('Accept-Encoding', 'identity');
              final range = call.headers.value('range');
              if (range != null) request.headers.set('range', range);
              final res = await request.close().timeout(
                const Duration(seconds: 20),
              );
              if (res.statusCode == 429 || res.statusCode == 503) {
                await scheduler.recordFailure(
                  target.host,
                  rateLimited: res.statusCode == 429,
                  retryAfter: res.headers.value('retry-after'),
                );
              }
              return res;
            },
            cancelled: () => _closed,
          );
          if (response.isRedirect) {
            target = target.resolve(response.headers.value('location')!);
            continue;
          }
          final mime = response.headers.contentType?.mimeType ?? '';
          if (!{200, 206}.contains(response.statusCode) ||
              !(mime.startsWith('audio/') ||
                  mime.startsWith('video/') ||
                  mime == 'application/octet-stream') ||
              mime.contains('mpegurl')) {
            output.statusCode = 502;
            return;
          }
          output.statusCode = response.statusCode;
          for (final key in [
            'content-type',
            'accept-ranges',
            'content-range',
            'content-length',
          ]) {
            final value = response.headers.value(key);
            if (value != null) output.headers.set(key, value);
          }
          if (call.method != 'HEAD') {
            await output.addStream(
              response.timeout(const Duration(seconds: 30)),
            );
          }
          return;
        } finally {
          _clients.remove(client);
          client.close();
        }
      }
      output.statusCode = 502;
    } catch (_) {
      try {
        output.statusCode = 502;
      } catch (_) {}
    } finally {
      try {
        await output.close();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    for (final client in _clients) {
      client.close();
    }
    await server.close(force: true);
  }
}

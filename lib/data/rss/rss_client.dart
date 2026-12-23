import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;

import '../plugins/scheduler.dart';
import 'rss_models.dart';
import 'rss_refresh_config.dart';

/// HTTP wrapper for feed GETs, conditional requests, and common feed aliases.
class RssClient {
  RssClient({http.Client? client, PluginScheduler? scheduler})
    : _client = client ?? http.Client(),
      _injectedClient = client,
      _scheduler = scheduler;

  final http.Client _client;
  final http.Client? _injectedClient;
  final PluginScheduler? _scheduler;

  /// Fallback when callers omit [timeout] (prefer mode-specific limits).
  static const defaultTimeout = Duration(seconds: 20);
  static const _userAgent = 'WEPSEED/1.0 (local-first RSS reader)';

  Future<FeedFetchResult> fetch(
    String url, {
    String? etag,
    String? lastModified,
    Duration? timeout,
    RssRefreshMode mode = RssRefreshMode.foreground,
    Future<bool> Function()? authorize,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw RssException('请输入有效的 http(s) 订阅地址');
    }
    final effectiveTimeout = timeout ?? defaultTimeout;

    final youtubeChannelId = _youtubeChannelIdFromUri(uri);
    if (youtubeChannelId != null) {
      return _fetchUri(
        _youtubeFeedUri(youtubeChannelId),
        etag: etag,
        lastModified: lastModified,
        timeout: effectiveTimeout,
        mode: mode,
        authorize: authorize,
      );
    }

    // YouTube's channel pages are HTML, but contain the UC... id required by
    // its official Atom endpoint. Do not send page validators: a 304 page has
    // no body from which to recover the canonical feed URL.
    if (_isYouTubeChannelPage(uri)) {
      final page = await _fetchUri(
        uri,
        timeout: effectiveTimeout,
        mode: mode,
        authorize: authorize,
      );
      if (page.notModified || page.body == null) return page;
      final channelId = _youtubeChannelIdFromHtml(page.body!);
      if (channelId != null) {
        return _fetchUri(
          _youtubeFeedUri(channelId),
          timeout: effectiveTimeout,
          mode: mode,
          authorize: authorize,
        );
      }
      return page;
    }

    final result = await _fetchUri(
      uri,
      etag: etag,
      lastModified: lastModified,
      timeout: effectiveTimeout,
      mode: mode,
      authorize: authorize,
    );
    final body = result.body;
    if (body == null ||
        !RegExp(
          r'^\s*(?:<!doctype\s+html|<html\b|<head\b)',
          caseSensitive: false,
        ).hasMatch(body)) {
      return result;
    }
    final doc = html.parse(body);
    final base = Uri.parse(result.resolvedUrl ?? url);
    for (final link in doc.querySelectorAll('link[href]')) {
      final attr = link.attributes;
      if (!(attr['rel'] ?? '')
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .contains('alternate')) {
        continue;
      }
      final type = attr['type']?.split(';').first.trim().toLowerCase();
      if (!const {
        'application/rss+xml',
        'application/atom+xml',
        'application/feed+json',
        'application/rdf+xml',
      }.contains(type)) {
        continue;
      }
      final href = Uri.tryParse(attr['href']!.trim());
      if (href == null) continue;
      final target = base.resolveUri(href);
      if (target.host.isEmpty ||
          target.userInfo.isNotEmpty ||
          !{'http', 'https'}.contains(target.scheme) ||
          target == base) {
        continue;
      }
      return _fetchUri(
        target,
        timeout: effectiveTimeout,
        mode: mode,
        authorize: authorize,
      );
    }
    throw RssException('这是网页，未发现订阅链接，请粘贴源地址');
  }

  Future<FeedFetchResult> _fetchUri(
    Uri uri, {
    String? etag,
    String? lastModified,
    required Duration timeout,
    required RssRefreshMode mode,
    Future<bool> Function()? authorize,
  }) async {
    final headers = <String, String>{
      'User-Agent': _userAgent,
      'Accept':
          'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
    };
    if (etag != null && etag.isNotEmpty) headers['If-None-Match'] = etag;
    if (lastModified != null && lastModified.isNotEmpty) {
      headers['If-Modified-Since'] = lastModified;
    }

    late http.Response response;
    try {
      if (_scheduler == null) {
        if (authorize != null && !await authorize()) {
          throw const PluginFailure(PluginFailureKind.waiting, '订阅刷新范围已变化');
        }
        response = await _client.get(uri, headers: headers).timeout(timeout);
      } else {
        response = await _scheduledGet(uri, headers, timeout, mode, authorize);
      }
    } on PluginFailure {
      rethrow;
    } on Exception catch (e) {
      throw RssException(_networkMessage(e));
    }

    final resolvedUrl = response.request?.url.toString() ?? uri.toString();
    if (response.statusCode == 304) {
      return FeedFetchResult(
        body: null,
        etag: etag,
        lastModified: lastModified,
        resolvedUrl: resolvedUrl,
        notModified: true,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RssException('拉取失败 (HTTP ${response.statusCode})');
    }

    final body = _decodeXmlBody(response);
    if (body.trim().isEmpty) throw RssException('源返回了空内容');

    return FeedFetchResult(
      body: body,
      etag: response.headers['etag'],
      lastModified: response.headers['last-modified'],
      resolvedUrl: resolvedUrl,
    );
  }

  /// Only user-supplied standard feeds keep their existing HTTP/LAN access.
  /// All production requests nevertheless use the same persisted leases and
  /// host cooldown as plugins; each redirect obtains the new host's lease.
  Future<http.Response> _scheduledGet(
    Uri initial,
    Map<String, String> headers,
    Duration timeout,
    RssRefreshMode mode,
    Future<bool> Function()? authorize,
  ) async {
    final scheduler = _scheduler!;
    var target = initial.removeFragment();
    Stopwatch? elapsed;
    const redirectCodes = {301, 302, 303, 307, 308};
    for (var hop = 0; hop <= 5; hop++) {
      final current = target;
      if (!{'http', 'https'}.contains(current.scheme) ||
          !current.hasAuthority ||
          current.host.isEmpty ||
          current.userInfo.isNotEmpty ||
          current.authority.contains('@')) {
        throw const PluginFailure(PluginFailureKind.blocked, '订阅地址无效');
      }
      final response = await scheduler.run(current.host, mode, () async {
        if (authorize != null && !await authorize()) {
          throw const PluginFailure(PluginFailureKind.waiting, '订阅刷新范围已变化');
        }
        elapsed ??= Stopwatch()..start();
        final remaining = timeout - elapsed!.elapsed;
        if (remaining <= Duration.zero) {
          throw const PluginFailure(PluginFailureKind.timeout, '连接超时');
        }
        // A fresh owned HTTP client can be closed immediately on timeout;
        // this prevents a live socket from escaping the released lease.
        final client = _injectedClient ?? http.Client();
        try {
          Future<http.Response> get() async {
            final request = http.Request('GET', current)
              ..followRedirects = false
              ..headers.addAll(headers);
            if (hop != 0) {
              request.headers.removeWhere(
                (key, _) =>
                    key.toLowerCase() == 'if-none-match' ||
                    key.toLowerCase() == 'if-modified-since',
              );
            }
            final streamed = await client.send(request);
            final bytes = BytesBuilder(copy: false);
            if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
              await for (final chunk in streamed.stream) {
                if (bytes.length + chunk.length > 5 * 1024 * 1024) {
                  throw const PluginFailure(
                    PluginFailureKind.invalid,
                    '订阅响应超过 5 MiB',
                  );
                }
                bytes.add(chunk);
              }
            } else {
              // Status and Retry-After govern cooldown, independent of the
              // size or availability of a non-success body.
              await streamed.stream.listen(null).cancel();
            }
            return http.Response.bytes(
              bytes.takeBytes(),
              streamed.statusCode,
              headers: streamed.headers,
              request: request,
            );
          }

          final result = await get().timeout(remaining);
          final status = result.statusCode;
          if (status == 429 ||
              (status == 503 && result.headers['retry-after'] != null)) {
            final until = await scheduler.recordFailure(
              current.host,
              rateLimited: true,
              retryAfter: result.headers['retry-after'],
              reason: 'HTTP $status',
            );
            throw PluginFailure(
              PluginFailureKind.cooldown,
              '站点暂时限流，请稍后重试',
              retryAt: until,
            );
          }
          if (status >= 500) {
            await scheduler.recordFailure(
              current.host,
              rateLimited: false,
              reason: 'HTTP $status',
            );
            throw PluginFailure(
              PluginFailureKind.unavailable,
              '站点服务暂不可用 (HTTP $status)',
            );
          }
          if (status == 401 || status == 403) {
            throw const PluginFailure(
              PluginFailureKind.needsAction,
              '订阅源需要登录或验证',
            );
          }
          if (status == 304 ||
              redirectCodes.contains(status) ||
              (status >= 200 && status < 300)) {
            await scheduler.recordSuccess(current.host);
            return result;
          }
          throw PluginFailure(
            PluginFailureKind.unavailable,
            '拉取失败 (HTTP $status)',
          );
        } on TimeoutException {
          await scheduler.recordFailure(
            current.host,
            rateLimited: false,
            reason: 'timeout',
          );
          throw const PluginFailure(PluginFailureKind.timeout, '连接超时');
        } on http.ClientException catch (error) {
          // Offline failures do not trigger the site cooldown.
          throw PluginFailure(
            PluginFailureKind.network,
            _networkMessage(error),
          );
        } finally {
          if (_injectedClient == null) client.close();
        }
      });
      if (!redirectCodes.contains(response.statusCode)) return response;
      final location = response.headers['location'];
      if (hop == 5 || location == null || location.isEmpty) {
        throw const PluginFailure(PluginFailureKind.blocked, '重定向过多或地址无效');
      }
      try {
        target = current.resolve(location).removeFragment();
      } catch (_) {
        throw const PluginFailure(PluginFailureKind.blocked, '重定向地址无效');
      }
    }
    throw const PluginFailure(PluginFailureKind.blocked, '重定向过多');
  }

  void close() => _client.close();

  String _decodeXmlBody(http.Response response) {
    final bytes = response.bodyBytes;
    if (bytes.length >= 3 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }

    final declared = _declaredCharset(response);
    final encoding = declared == null ? null : Encoding.getByName(declared);
    if (encoding != null) return encoding.decode(bytes);

    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  String? _declaredCharset(http.Response response) {
    final fromHeader = RegExp(
      r'''charset\s*=\s*["']?([^;"'\s]+)''',
      caseSensitive: false,
    ).firstMatch(response.headers['content-type'] ?? '')?.group(1);
    if (fromHeader != null) return fromHeader.toLowerCase();

    // XML declarations are ASCII-compatible, so this can inspect the header
    // before choosing the decoder for the complete response body.
    final prefix = latin1.decode(
      response.bodyBytes.take(512).toList(growable: false),
    );
    return RegExp(
      r'''<\?xml[^>]*encoding\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(prefix)?.group(1)?.toLowerCase();
  }

  bool _isYouTubeChannelPage(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host != 'youtube.com' && host != 'www.youtube.com') return false;
    return uri.path.startsWith('/@') ||
        uri.path.startsWith('/user/') ||
        uri.path.startsWith('/c/');
  }

  String? _youtubeChannelIdFromUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host != 'youtube.com' && host != 'www.youtube.com') return null;
    final segments = uri.pathSegments;
    if (segments.length < 2 || segments.first != 'channel') return null;
    final id = segments[1];
    return RegExp(r'^UC[\w-]{20,}$').hasMatch(id) ? id : null;
  }

  String? _youtubeChannelIdFromHtml(String html) {
    return RegExp(
      r'''["'](?:channelId|externalId)["']\s*:\s*["'](UC[\w-]{20,})["']''',
    ).firstMatch(html)?.group(1);
  }

  Uri _youtubeFeedUri(String channelId) => Uri.https(
    'www.youtube.com',
    '/feeds/videos.xml',
    {'channel_id': channelId},
  );

  String _networkMessage(Object e) {
    final s = e.toString();
    if (s.contains('TimeoutException') || s.contains('timed out')) {
      return '连接超时，请稍后重试';
    }
    if (s.contains('SocketException') || s.contains('Failed host lookup')) {
      return '网络不可用或域名无法解析';
    }
    if (s.contains('HandshakeException') || s.contains('CERTIFICATE')) {
      return '安全连接失败（证书问题）';
    }
    return '网络请求失败';
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../db/app_database.dart';
import '../rss/rss_refresh_config.dart';
import 'scheduler.dart';
import 'manifest.dart';
import 'image_validation.dart';

export 'scheduler.dart' show PluginFailure, PluginFailureKind;

class PluginHttpResult {
  const PluginHttpResult({
    required this.body,
    required this.finalUrl,
    this.etag,
    this.lastModified,
    this.notModified = false,
    this.bytes,
    this.contentType,
  });
  final String? body;
  final Uint8List? bytes;
  final String? contentType;
  final Uri finalUrl;
  final String? etag;
  final String? lastModified;
  final bool notModified;
}

/// No cached browser credentials, no proxies, manual redirects, and a pinned
/// numeric connect target so DNS rebinding cannot redirect TLS to a private IP.
class PluginTransport {
  PluginTransport(AppDatabase db, {PluginScheduler? scheduler})
    : scheduler = scheduler ?? PluginScheduler(db);
  final PluginScheduler scheduler;
  static const manifestMaxBytes = 1024 * 1024;
  static const pageMaxBytes = 5 * 1024 * 1024;
  static const imageMaxBytes = 2 * 1024 * 1024;

  static String origin(Uri uri) =>
      'https://${uri.host.contains(':') ? '[${uri.host.toLowerCase()}]' : uri.host.toLowerCase()}${uri.port == 443 ? '' : ':${uri.port}'}';

  static void validateUri(Uri uri, {Set<String>? allowedOrigins}) {
    if (uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.host.endsWith('.') ||
        uri.host.toLowerCase() == 'localhost' ||
        uri.host.toLowerCase().endsWith('.localhost') ||
        uri.host.toLowerCase().endsWith('.local')) {
      throw const PluginFailure(PluginFailureKind.blocked, '仅允许公网 HTTPS 地址');
    }
    final literal = InternetAddress.tryParse(uri.host);
    if (literal != null && !isPublicAddress(literal)) {
      throw const PluginFailure(PluginFailureKind.blocked, '地址不属于公开网络');
    }
    if (allowedOrigins != null && !allowedOrigins.contains(origin(uri))) {
      throw const PluginFailure(PluginFailureKind.blocked, '目标来源未获授权');
    }
  }

  /// Conservative global-unicast ranges, reject mapped/tunneled/private/special
  /// address families rather than depending on DNS implementation semantics.
  static bool isPublicAddress(InternetAddress address) {
    final b = address.rawAddress;
    if (b.length == 4) {
      final a = b[0], c = b[1], d = b[2];
      if (a == 0 ||
          a == 10 ||
          a == 127 ||
          a >= 224 ||
          (a == 100 && c >= 64 && c <= 127) ||
          (a == 169 && c == 254) ||
          (a == 172 && c >= 16 && c <= 31) ||
          (a == 192 && (c == 168 || c == 0 || (c == 88 && d == 99))) ||
          (a == 198 && (c == 18 || c == 19 || (c == 51 && d == 100))) ||
          (a == 203 && c == 0 && d == 113)) {
        return false;
      }
      return true;
    }
    if (b.length != 16 || (b[0] & 0xe0) != 0x20) return false;
    // IETF protocol assignments 2001:0000/23, docs and 6to4.
    if (b[0] == 0x20 &&
        b[1] == 0x01 &&
        (b[2] < 2 || (b[2] == 0x0d && b[3] == 0xb8))) {
      return false;
    }
    if (b[0] == 0x20 && b[1] == 0x02) return false;
    if (b[0] == 0x3f && b[1] == 0xff) return false;
    return true;
  }

  Future<PluginHttpResult> get(
    Uri uri, {
    Set<String>? allowedOrigins,
    int maxBytes = pageMaxBytes,
    Duration timeout = const Duration(seconds: 20),
    RssRefreshMode mode = RssRefreshMode.foreground,
    Map<String, String> headers = const {},
    String? etag,
    String? lastModified,
    ResponsePolicy? responsePolicy,
    String format = 'json',
    String? taskKey,
    Future<bool> Function()? authorize,
  }) async {
    if (maxBytes <= 0 ||
        maxBytes > pageMaxBytes ||
        timeout <= Duration.zero ||
        timeout > const Duration(seconds: 30) ||
        !{'json', 'html', 'image'}.contains(format) ||
        (format == 'image' &&
            (maxBytes > imageMaxBytes ||
                allowedOrigins == null ||
                allowedOrigins.isEmpty))) {
      throw const PluginFailure(PluginFailureKind.invalid, '请求参数无效');
    }
    final requestHeaders = <String, String>{};
    for (final e in headers.entries) {
      final name = e.key.toLowerCase();
      if (!{'accept', 'accept-language'}.contains(name) ||
          e.value.contains(RegExp(r'[\r\n]')) ||
          requestHeaders.containsKey(name)) {
        throw const PluginFailure(PluginFailureKind.invalid, '请求头不受支持');
      }
      requestHeaders[name] = e.value;
    }
    for (final value in [etag, lastModified]) {
      if (value != null && value.contains(RegExp(r'[\r\n]'))) {
        throw const PluginFailure(PluginFailureKind.invalid, '条件请求标记无效');
      }
    }
    if (format == 'image') {
      requestHeaders.putIfAbsent(
        'accept',
        () => 'image/png,image/jpeg,image/webp,image/gif',
      );
    }
    var target = uri.removeFragment();
    Stopwatch? elapsed;
    for (var hops = 0; hops <= 5; hops++) {
      validateUri(target, allowedOrigins: allowedOrigins);
      final current = target;
      final result = await scheduler.run(current.host, mode, () async {
        if (authorize != null && !await authorize()) {
          throw const PluginFailure(PluginFailureKind.stale, '插件授权已变化，请重试');
        }
        elapsed ??= Stopwatch()..start();
        final remaining = timeout - elapsed!.elapsed;
        if (remaining <= Duration.zero) {
          throw const PluginFailure(PluginFailureKind.timeout, '请求超时');
        }
        try {
          final response = await _hop(
            current,
            requestHeaders,
            etag: hops == 0 ? etag : null,
            lastModified: hops == 0 ? lastModified : null,
            maxBytes: maxBytes,
            remaining: remaining,
          );
          if (response.code == 200 &&
              format == 'json' &&
              responsePolicy != null) {
            final value = jsonDecode(utf8.decode(response.bytes));
            final appCode = value is Map ? value[responsePolicy.field] : null;
            if (responsePolicy.limits.contains(appCode)) {
              final until = await scheduler.recordFailure(
                current.host,
                rateLimited: true,
                reason: 'API $appCode',
              );
              throw PluginFailure(
                PluginFailureKind.cooldown,
                '站点请求暂时限流，请稍后重试',
                retryAt: until,
              );
            }
            if (responsePolicy.interactions.contains(appCode)) {
              throw const PluginFailure(
                PluginFailureKind.needsAction,
                '站点当前限制公开访问，请稍后手动重试',
              );
            }
          }
          if (response.code == 429 ||
              (response.code == 503 && response.retryAfter != null)) {
            final until = await scheduler.recordFailure(
              current.host,
              rateLimited: true,
              retryAfter: response.retryAfter,
              reason: 'HTTP ${response.code}',
            );
            throw PluginFailure(
              PluginFailureKind.cooldown,
              '站点暂时限流，请稍后重试',
              retryAt: until,
            );
          }
          if (response.code >= 500) {
            await scheduler.recordFailure(
              current.host,
              rateLimited: false,
              reason: 'HTTP ${response.code}',
            );
            throw PluginFailure(
              PluginFailureKind.unavailable,
              '站点服务暂不可用 (HTTP ${response.code})',
            );
          }
          if (response.code == 401 || response.code == 403) {
            await scheduler.recordSuccess(current.host);
            throw const PluginFailure(
              PluginFailureKind.needsAction,
              'HTTP 端点需要登录或验证，请联系插件作者',
            );
          }
          if (response.code == 304 ||
              (response.code >= 200 && response.code < 300) ||
              {301, 302, 303, 307, 308}.contains(response.code)) {
            await scheduler.recordSuccess(current.host);
            return response;
          }
          await scheduler.recordSuccess(current.host);
          throw PluginFailure(
            PluginFailureKind.unavailable,
            '请求失败 (HTTP ${response.code})',
          );
        } on TimeoutException {
          await scheduler.recordFailure(
            current.host,
            rateLimited: false,
            reason: 'timeout',
          );
          throw const PluginFailure(PluginFailureKind.timeout, '请求超时');
        } on SocketException catch (e) {
          if (e.message.toLowerCase().contains('timed out') ||
              e.message.toLowerCase().contains('timeout')) {
            await scheduler.recordFailure(
              current.host,
              rateLimited: false,
              reason: 'timeout',
            );
            throw const PluginFailure(PluginFailureKind.timeout, '请求超时');
          }
          // DNS/network errors are intentionally not promoted to a host
          // failure: an offline device must not poison the host's health.
          throw const PluginFailure(PluginFailureKind.network, '网络不可用或域名无法解析');
        } on HandshakeException {
          throw const PluginFailure(PluginFailureKind.blocked, '安全连接失败');
        } on HttpException {
          throw const PluginFailure(PluginFailureKind.network, '网络请求失败');
        }
      }, taskKey: taskKey);
      if ({301, 302, 303, 307, 308}.contains(result.code)) {
        if (hops == 5 || result.location == null) {
          throw const PluginFailure(PluginFailureKind.blocked, '重定向过多或地址无效');
        }
        try {
          target = current.resolve(result.location!).removeFragment();
        } catch (_) {
          throw const PluginFailure(PluginFailureKind.blocked, '重定向地址无效');
        }
        continue;
      }
      if (result.code == 304) {
        if (hops != 0 || (etag == null && lastModified == null)) {
          throw const PluginFailure(PluginFailureKind.invalid, '缺少对应的条件请求缓存');
        }
        return PluginHttpResult(
          body: null,
          finalUrl: current,
          etag: etag,
          lastModified: lastModified,
          notModified: true,
        );
      }
      if (format == 'image') {
        validatePluginImage(result.bytes, result.contentType);
      }
      return PluginHttpResult(
        body: format == 'image'
            ? null
            : _decode(result.bytes, format, result.contentType),
        bytes: format == 'image' ? result.bytes : null,
        contentType: result.contentType,
        finalUrl: current,
        // A validator belongs to the exact request. Do not inadvertently
        // forward validators obtained on a redirected target.
        etag: hops == 0 ? result.etag : null,
        lastModified: hops == 0 ? result.lastModified : null,
      );
    }
    throw const PluginFailure(PluginFailureKind.blocked, '重定向过多');
  }

  Future<_PluginHop> _hop(
    Uri uri,
    Map<String, String> headers, {
    required String? etag,
    required String? lastModified,
    required int maxBytes,
    required Duration remaining,
  }) async {
    final pinned = PinnedHttpClient(uri, remaining);
    final client = pinned.client;
    Future<_PluginHop> run() async {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      req.persistentConnection = false;
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'WEPSEED/1.0 (local-first RSS reader)',
      );
      for (final e in headers.entries) {
        req.headers.set(e.key, e.value);
      }
      if (etag != null) req.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      if (lastModified != null) {
        req.headers.set(HttpHeaders.ifModifiedSinceHeader, lastModified);
      }
      final res = await req.close();
      final status = res.statusCode;
      final bytes = BytesBuilder(copy: false);
      if (status >= 200 && status < 300) {
        await for (final chunk in res) {
          if (bytes.length + chunk.length > maxBytes) {
            throw const PluginFailure(PluginFailureKind.invalid, '响应内容超过大小限制');
          }
          bytes.add(chunk);
        }
      }
      return _PluginHop(
        code: status,
        bytes: bytes.takeBytes(),
        location: res.headers.value(HttpHeaders.locationHeader),
        retryAfter: res.headers.value('retry-after'),
        etag: res.headers.value(HttpHeaders.etagHeader),
        lastModified: res.headers.value(HttpHeaders.lastModifiedHeader),
        contentType: res.headers.value(HttpHeaders.contentTypeHeader),
      );
    }

    try {
      return await run().timeout(remaining);
    } finally {
      pinned.close();
    }
  }

  static String _decode(Uint8List bytes, String format, String? contentType) {
    try {
      var offset = 0;
      if (bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf) {
        offset = 3;
      }
      final content = bytes.sublist(offset);
      if (format == 'json') return utf8.decode(content);
      var declared = RegExp(
        r'''charset\s*=\s*["']?([^;'"\s]+)''',
        caseSensitive: false,
      ).firstMatch(contentType ?? '')?.group(1);
      declared ??= RegExp(
        r'''<meta[^>]*charset\s*=\s*["']?([^;'"\s>]+)''',
        caseSensitive: false,
      ).firstMatch(latin1.decode(content.take(2048).toList()))?.group(1);
      final encoding = declared == null ? utf8 : Encoding.getByName(declared);
      if (encoding == null) {
        throw const PluginFailure(PluginFailureKind.invalid, 'HTML 声明了不支持的字符集');
      }
      return encoding.decode(content);
    } on FormatException {
      throw const PluginFailure(PluginFailureKind.invalid, '响应字符编码无效');
    }
  }
}

class _PluginHop {
  const _PluginHop({
    required this.code,
    required this.bytes,
    this.location,
    this.retryAfter,
    this.etag,
    this.lastModified,
    this.contentType,
  });
  final int code;
  final Uint8List bytes;
  final String? location, retryAfter, etag, lastModified, contentType;
}

class PinnedHttpClient {
  late final HttpClient client;
  bool active = true;
  PinnedHttpClient(Uri uri, Duration remaining, {bool autoUncompress = true}) {
    client = HttpClient()
      ..autoUncompress = autoUncompress
      ..connectionTimeout = remaining
      ..findProxy = ((_) => 'DIRECT')
      ..maxConnectionsPerHost = 1;

    client.connectionFactory = (target, proxyHost, proxyPort) async {
      if (proxyHost != null ||
          PluginTransport.origin(target) != PluginTransport.origin(uri)) {
        throw const PluginFailure(PluginFailureKind.blocked, '连接目标发生变更');
      }
      final literal = InternetAddress.tryParse(target.host);
      final ips = literal == null
          ? await InternetAddress.lookup(target.host)
          : [literal];
      if (ips.isEmpty ||
          ips.any((ip) => !PluginTransport.isPublicAddress(ip))) {
        throw const PluginFailure(PluginFailureKind.blocked, '目标解析到非公网地址');
      }
      if (!active) throw TimeoutException('request ended');
      // A custom HttpClient.connectionFactory must supply its own TLS
      // handshake. Retain the *original hostname* for SNI and verification;
      // the actual TCP destination is the checked numeric DNS answer.
      final tcp = await Socket.startConnect(ips.first, target.port);
      Socket? raw;
      SecureSocket? secure;
      var cancelled = false;
      final socket = tcp.socket.then<Socket>((s) async {
        raw = s;
        if (cancelled || !active) {
          s.destroy();
          throw const SocketException('request ended');
        }
        try {
          final tls = await SecureSocket.secure(s, host: target.host);
          secure = tls;
          if (cancelled || !active) {
            tls.destroy();
            throw const SocketException('request ended');
          }
          return tls;
        } catch (_) {
          s.destroy();
          rethrow;
        }
      });
      return ConnectionTask.fromSocket(socket, () {
        cancelled = true;
        tcp.cancel();
        secure?.destroy();
        raw?.destroy();
      });
    };
  }
  void close() {
    if (!active) return;
    active = false;
    client.close(force: true);
  }
}

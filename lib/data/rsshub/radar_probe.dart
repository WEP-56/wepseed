import 'package:http/http.dart' as http;

import 'radar_models.dart';

/// Whether the RSSHub instance behind a probe URL answered its `healthz` check.
///
/// Only filled in when the feed request itself failed: a successful feed needs
/// no second request, so a passing probe reports [notChecked].
enum RadarInstanceStatus { notChecked, online, offline }

class RadarProbeResult {
  const RadarProbeResult({
    required this.ok,
    required this.message,
    this.statusCode,
    this.instanceStatus = RadarInstanceStatus.notChecked,
  });

  final bool ok;

  /// Technical detail, e.g. `HTTP 503` or `连接超时`. User-facing wording is
  /// composed by `radarProbeMessage`.
  final String message;
  final int? statusCode;
  final RadarInstanceStatus instanceStatus;
}

/// Lightweight connectivity / feed-ish probe for radar "测试".
///
/// A failing route is ambiguous on public instances: the instance can be down,
/// or just that route (many routes need instance-side configuration, e.g.
/// Twitter needs a login token, and answer 503). So a failure triggers one
/// `{origin}/healthz` check to tell those two apart.
Future<RadarProbeResult> probeRadarUrl(
  String url, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 12),
}) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return const RadarProbeResult(ok: false, message: 'URL 无效');
  }
  if (!radarPathIsComplete(uri.path)) {
    return const RadarProbeResult(ok: false, message: '请先填完必填参数');
  }

  final c = client ?? http.Client();
  final owned = client == null;
  try {
    final response = await c
        .get(
          uri,
          headers: {
            'User-Agent': 'WEPSEED/1.0 (RSSHub radar)',
            'Accept':
                'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
          },
        )
        .timeout(timeout);

    final code = response.statusCode;
    if (code == 304) {
      return RadarProbeResult(ok: true, message: 'HTTP 304 未修改', statusCode: code);
    }
    if (code < 200 || code >= 300) {
      return RadarProbeResult(
        ok: false,
        message: 'HTTP $code',
        statusCode: code,
        instanceStatus: await _probeInstance(uri, c),
      );
    }
    final body = response.body;
    final looksLikeFeed =
        body.contains('<rss') ||
        body.contains('<feed') ||
        body.contains('<channel') ||
        body.contains('<item') ||
        body.contains('<entry');
    if (!looksLikeFeed) {
      return RadarProbeResult(
        ok: false,
        message: 'HTTP $code，但内容不像 RSS/Atom',
        statusCode: code,
      );
    }
    return RadarProbeResult(
      ok: true,
      message: '可用 · HTTP $code · 已识别 feed',
      statusCode: code,
    );
  } on Exception catch (e) {
    final s = e.toString();
    final instanceStatus = await _probeInstance(uri, c);
    if (s.contains('TimeoutException') || s.contains('timed out')) {
      return RadarProbeResult(
        ok: false,
        message: '连接超时',
        instanceStatus: instanceStatus,
      );
    }
    if (s.contains('SocketException') || s.contains('Failed host lookup')) {
      return RadarProbeResult(
        ok: false,
        message: '网络不可用或域名无法解析',
        instanceStatus: instanceStatus,
      );
    }
    return RadarProbeResult(
      ok: false,
      message: '请求失败',
      instanceStatus: instanceStatus,
    );
  } finally {
    if (owned) c.close();
  }
}

Future<RadarInstanceStatus> _probeInstance(Uri feedUri, http.Client client) async {
  try {
    final healthUri = Uri(
      scheme: feedUri.scheme,
      host: feedUri.host,
      port: feedUri.hasPort ? feedUri.port : null,
      path: '/healthz',
    );
    final response = await client
        .get(healthUri)
        .timeout(const Duration(seconds: 6));
    final code = response.statusCode;
    return code >= 200 && code < 300
        ? RadarInstanceStatus.online
        : RadarInstanceStatus.offline;
  } on Exception {
    return RadarInstanceStatus.offline;
  }
}

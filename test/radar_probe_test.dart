import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wepseed/data/rsshub/radar_probe.dart';
import 'package:wepseed/data/rsshub/radar_probe_message.dart';

const _feedUrl = 'https://rsshub.rssforever.com/twitter/user/yetone';
const _healthUrl = 'https://rsshub.rssforever.com/healthz';
const _rssHubErrorPage = '<html><title>Welcome to RSSHub!</title></html>';

void main() {
  test('实例在线、路由 503：判为「路由不可用」并点出需要实例配置', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      if (request.url.path == '/healthz') return http.Response('OK', 200);
      return http.Response(_rssHubErrorPage, 503);
    });

    final result = await probeRadarUrl(_feedUrl, client: client);

    expect(result.ok, isFalse);
    expect(result.statusCode, 503);
    expect(result.instanceStatus, RadarInstanceStatus.online);
    // 只有失败才会多打一次 healthz。
    expect(requested, [_feedUrl, _healthUrl]);

    final message = radarProbeMessage(result, requireConfig: true);
    expect(message, contains('实例在线'));
    expect(message, contains('HTTP 503'));
    expect(message, contains('实例配置'));
  });

  test('实例自己也不健康：判为实例不可用，建议换实例', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/healthz') return http.Response('down', 503);
      return http.Response(_rssHubErrorPage, 503);
    });

    final result = await probeRadarUrl(_feedUrl, client: client);

    expect(result.instanceStatus, RadarInstanceStatus.offline);
    final message = radarProbeMessage(result, requireConfig: true);
    expect(message, contains('实例不可用'));
    expect(message, contains('换一个实例'));
  });

  test('成功拿到 feed 时不额外探测 healthz', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      return http.Response(
        '<rss version="2.0"><channel><item/></channel></rss>',
        200,
      );
    });

    final result = await probeRadarUrl(_feedUrl, client: client);

    expect(result.ok, isTrue);
    expect(result.instanceStatus, RadarInstanceStatus.notChecked);
    expect(requested, [_feedUrl]);
  });

  test('200 但内容不是 feed：保留原样文案', () async {
    final client = MockClient(
      (request) async => http.Response(_rssHubErrorPage, 200),
    );

    final result = await probeRadarUrl(_feedUrl, client: client);

    expect(result.ok, isFalse);
    expect(result.instanceStatus, RadarInstanceStatus.notChecked);
    expect(radarProbeMessage(result), 'HTTP 200，但内容不像 RSS/Atom');
  });

  test('必填参数没填完就不发请求', () async {
    var called = false;
    final client = MockClient((request) async {
      called = true;
      return http.Response('', 200);
    });

    final result = await probeRadarUrl(
      'https://rsshub.app/twitter/user/:id',
      client: client,
    );

    expect(called, isFalse);
    expect(result.ok, isFalse);
    expect(result.message, '请先填完必填参数');
  });

  test('请求超时但实例健康：仍然告诉用户是路由的问题', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/healthz') return http.Response('OK', 200);
      throw TimeoutException('timed out');
    });

    final result = await probeRadarUrl(_feedUrl, client: client);

    expect(result.instanceStatus, RadarInstanceStatus.online);
    final message = radarProbeMessage(result);
    expect(message, contains('实例在线'));
    expect(message, contains('连接超时'));
  });
}

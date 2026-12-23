import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/plugins/executor.dart';
import '../../data/plugins/manifest.dart';
import '../../data/plugins/scheduler.dart';
import '../../data/plugins/transport.dart';
import '../../data/rss/rss_refresh_config.dart';

final pluginBrowser = BrowserQueue();
const _android = MethodChannel('wepseed/plugin-browser');
String _profile(String id) => 'plugin_${sha256.convert(utf8.encode(id))}';
Future<Directory> _folder(String id) async => Directory(
  '${(await getApplicationSupportDirectory()).path}/plugin-browser/${_profile(id)}',
);

class BrowserQueue extends ValueNotifier<_Page?> implements PluginBrowser {
  BrowserQueue() : super(null);
  Future<void> _tail = Future.value();
  bool get visible =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  @override
  bool get minimized =>
      Platform.isWindows &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden;
  Future<void> clear(String id) {
    if (value?.manifest.id == id) value?.cancel();
    final task = _tail.then((_) async {
      if (Platform.isAndroid) {
        await _android.invokeMethod('clear', _profile(id));
      } else if (Platform.isWindows) {
        final dir = await _folder(id);
        // WebView2 releases its file handles asynchronously after dispose.
        for (var attempt = 0; await dir.exists(); attempt++) {
          try {
            await dir.delete(recursive: true);
            break;
          } on FileSystemException catch (e) {
            if (e.osError?.errorCode != 32 || attempt >= 10) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
      }
    });
    _tail = task.catchError((Object _) {});
    return task;
  }

  @override
  Future<PluginHttpResult> load(
    PluginManifest manifest,
    PluginRequest request,
    Uri url, {
    required bool interactive,
    required Future<bool> Function() authorize,
    required PluginScheduler scheduler,
    required RssRefreshMode mode,
    String? taskKey,
  }) {
    final task = _tail.then((_) async {
      if (Platform.isAndroid && !visible) {
        throw const PluginFailure(PluginFailureKind.waiting, '等待返回前台');
      }
      if (Platform.isAndroid &&
          await _android.invokeMethod<bool>('available') != true) {
        throw const PluginFailure(
          PluginFailureKind.unavailable,
          '此平台 WebView 不支持独立会话，请升级系统 WebView',
        );
      }
      final page = _Page(manifest, request, url, interactive);
      try {
        await scheduler.run(url.host, mode, () async {
          if (!await authorize()) {
            throw const PluginFailure(PluginFailureKind.stale, '订阅已变化');
          }
          await Future.wait(
            manifest.origins.map((origin) async {
              final uri = Uri.parse(origin);
              PluginTransport.validateUri(uri);
              final ips = await InternetAddress.lookup(
                uri.host,
              ).timeout(const Duration(seconds: 8));
              if (ips.isEmpty || !ips.every(PluginTransport.isPublicAddress)) {
                throw const PluginFailure(
                  PluginFailureKind.blocked,
                  '网页来源不属于公网',
                );
              }
            }),
          );
          if (Platform.isWindows) {
            final dir = await (await _folder(
              manifest.id,
            )).create(recursive: true);
            page.environment = await WebViewEnvironment.create(
              settings: WebViewEnvironmentSettings(userDataFolder: dir.path),
            );
          }
          value = page;
          await page.released.future.timeout(
            Duration(milliseconds: request.waitFor!.timeoutMs + 5000),
            onTimeout: () => page.fail(PluginFailureKind.timeout, '动态网页加载超时'),
          );
        }, taskKey: taskKey);
        final result = await page.done.future.timeout(
          const Duration(minutes: 3),
          onTimeout: () {
            throw const PluginFailure(PluginFailureKind.needsAction, '验证已超时');
          },
        );
        if (page.status == 429 || page.status >= 500) {
          final until = await scheduler.recordFailure(
            url.host,
            rateLimited: page.status == 429,
            retryAfter: page.retryAfter,
            reason: 'HTTP ${page.status}',
          );
          throw PluginFailure(
            PluginFailureKind.cooldown,
            '站点暂时不可用',
            retryAt: until,
          );
        }
        if (page.error != null) throw page.error!;
        if (!await authorize()) {
          throw const PluginFailure(PluginFailureKind.stale, '订阅已变化');
        }
        if (!page.handedOff) await scheduler.recordSuccess(url.host);
        return result!;
      } finally {
        page.cancel();
        if (value == page) {
          value = null;
          await WidgetsBinding.instance.endOfFrame.timeout(
            const Duration(seconds: 1),
            onTimeout: () {},
          );
        }
        final env = page.environment;
        if (env != null) {
          try {
            await env.dispose();
          } on MissingPluginException {
            // flutter_inappwebview_windows 0.6.0 binds the factory ID on
            // creation. Native disposal expects the instance's actual ID.
            await MethodChannel(
              'com.pichillilorenzo/flutter_webview_environment_${env.id}',
            ).invokeMethod<void>('dispose');
          }
        }
      }
    });
    _tail = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }
}

class _Page {
  _Page(this.manifest, this.request, this.url, this.interactive);
  final PluginManifest manifest;
  final PluginRequest request;
  final Uri url;
  final bool interactive;
  WebViewEnvironment? environment;
  final released = Completer<void>();
  final done = Completer<PluginHttpResult?>();
  PluginFailure? error;
  bool handedOff = false;
  int status = 0;
  String? retryAfter;
  void release() {
    if (!released.isCompleted) released.complete();
  }

  void finish(PluginHttpResult? result) {
    if (!done.isCompleted) done.complete(result);
    release();
  }

  void fail(PluginFailureKind kind, String message) {
    if (done.isCompleted) return;
    error = PluginFailure(kind, message);
    finish(null);
  }

  void cancel() => fail(PluginFailureKind.waiting, '已取消网页加载');
}

class PluginBrowserHost extends StatelessWidget {
  const PluginBrowserHost({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pluginBrowser,
    child: child,
    builder: (context, page, child) => Stack(
      fit: StackFit.expand,
      children: [
        child!,
        // MaterialApp.builder places us above the navigator. The session
        // needs its own overlay for tooltips, even while it is offstage.
        if (page != null)
          Overlay(
            key: ValueKey(page),
            initialEntries: [
              OverlayEntry(
                builder: (_) => _Session(key: ObjectKey(page), page: page),
              ),
            ],
          ),
      ],
    ),
  );
}

// All selectors are serialized data. Only these host-defined actions execute.
String domProbe(PluginRequest request, int index) {
  final action = index < request.actions.length ? request.actions[index] : null;
  final selector = jsonEncode(action?.selector ?? request.waitFor!.selector);
  final op = jsonEncode(action?.type ?? 'snapshot');
  return '''(()=> {
   if(!location.href.startsWith("https:")||!document.body)return null;
   const url=location.href;
   if([...document.querySelectorAll('input[type=password],#challenge-running,#challenge-form,iframe[src*="challenges.cloudflare.com"]')].some(e=>e.getClientRects().length))return {url,step:"manual"};
   const op=$op;
   if(op==="scroll"){window.scrollBy(0,${action?.distance ?? 0});return {url,step:"next"};}
   const nodes=document.querySelectorAll($selector);
   if(!nodes.length)return null;
   if(op==="expand"){
     if(nodes.length!==1||nodes[0].tagName!=="DETAILS")return {url,step:"invalid"};
     nodes[0].open=true;
   }
   if(op!=="snapshot")return {url,step:"next"};
   if(nodes.length<${request.waitFor!.minCount})return null;
   const html=document.documentElement.outerHTML;
   return html.length>5242880?{url,step:"invalid"}:{url,html};
  })()''';
}

class _Session extends StatefulWidget {
  const _Session({super.key, required this.page});
  final _Page page;
  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session> with WidgetsBindingObserver {
  _Page get page => widget.page;
  bool manual = false;
  bool resumed = false;
  late Uri current = page.url;
  Future<Object?> Function(String)? evaluate;
  Future<void> Function()? reload, back;
  MethodChannel? platformChannel;
  void navigation(String? address) {
    final next = Uri.tryParse(address ?? '');
    if (!mounted || next == null || next.scheme != 'https') return;
    if (!page.manifest.permits(next)) {
      page.fail(PluginFailureKind.blocked, '导航地址超出声明的来源');
      return;
    }
    if (manual) {
      setState(() => current = next);
    } else {
      current = next;
    }
  }

  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isAndroid &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      page.cancel();
    }
  }

  @override
  void dispose() {
    generation++;
    platformChannel?.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void interact() {
    if (manual || !mounted || page.done.isCompleted) return;
    if (!page.interactive || !pluginBrowser.visible || resumed) {
      page.fail(PluginFailureKind.needsAction, '需要手动验证，请单独刷新或重试');
      return;
    }
    page.handedOff = true;
    page.release();
    setState(() => manual = true);
  }

  Future<void> probe() async {
    final token = ++generation;
    final deadline = Duration(milliseconds: page.request.waitFor!.timeoutMs);
    final clock = Stopwatch()..start();
    int index = 0;
    while (mounted &&
        generation == token &&
        !page.done.isCompleted &&
        !manual) {
      if (clock.elapsed >= deadline) {
        if (page.request.requiresLogin) {
          interact();
        } else {
          page.fail(PluginFailureKind.timeout, '未等到目标内容');
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted || generation != token || page.done.isCompleted || manual) {
        return;
      }
      try {
        var raw = await evaluate!(domProbe(page.request, index));
        if (!mounted ||
            generation != token ||
            page.done.isCompleted ||
            manual) {
          return;
        }
        if (raw is String) raw = jsonDecode(raw);
        if (raw is! Map) continue;
        final uri = Uri.parse(raw['url'] as String);
        if (!page.manifest.permits(uri)) {
          page.fail(PluginFailureKind.blocked, '页面已离开授权来源');
          return;
        }
        if (current != uri) {
          current = uri;
          if (index > 0) {
            index = 0;
            continue;
          }
        }
        if (raw['step'] == 'manual') {
          interact();
          return;
        }
        if (raw['step'] == 'invalid') {
          page.fail(PluginFailureKind.invalid, '网页动作目标无效或页面过大');
          return;
        }
        if (raw['step'] == 'next') {
          index++;
          continue;
        }
        final html = raw['html'] as String;
        if (utf8.encode(html).length > PluginTransport.pageMaxBytes) {
          page.fail(PluginFailureKind.invalid, '网页过大');
          return;
        }
        page.finish(PluginHttpResult(body: html, finalUrl: uri));
      } on PlatformException {
        continue;
      } catch (_) {
        page.fail(PluginFailureKind.invalid, '无法读取网页内容');
        return;
      }
    }
  }

  void status(int code, String? after) {
    if (page.done.isCompleted) return;
    if (code == 429 || code >= 500) {
      page.status = code;
      page.retryAfter = after;
      page.finish(null);
    } else if (code == 401 || code == 403) {
      interact();
    }
  }

  Widget view() {
    if (Platform.isAndroid) {
      return AndroidView(
        viewType: 'wepseed/plugin-view',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: {
          'url': page.url.toString(),
          'origins': page.manifest.origins,
          'profile': _profile(page.manifest.id),
        },
        onPlatformViewCreated: (id) {
          final channel = MethodChannel('wepseed/plugin-view/$id');
          evaluate = (script) async {
            final result = await channel.invokeMapMethod<String, dynamic>(
              'probe',
              script,
            );
            status(result?['status'] ?? 0, result?['retry']);
            return result?['data'];
          };
          platformChannel = channel;
          channel.setMethodCallHandler((call) async {
            if (call.method == 'navigation') {
              navigation(call.arguments as String?);
            }
          });
          back = () => channel.invokeMethod<void>('back');
          reload = () => channel.invokeMethod<void>('reload');
          unawaited(probe());
        },
      );
    }
    return InAppWebView(
      webViewEnvironment: page.environment,
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        useShouldInterceptRequest: true,
        useShouldOverrideUrlLoading: true,
        supportMultipleWindows: true,
        javaScriptCanOpenWindowsAutomatically: false,
        mediaPlaybackRequiresUserGesture: true,
      ),
      onLoadStart: (_, address) => navigation(address?.toString()),
      onDownloadStartRequest: (_, _) async {},
      onCreateWindow: (_, _) async => false,
      onPermissionRequest: (_, r) async => PermissionResponse(
        resources: r.resources,
        action: PermissionResponseAction.DENY,
      ),
      shouldOverrideUrlLoading: (_, a) async =>
          a.request.url != null && page.manifest.permits(a.request.url!)
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL,
      shouldInterceptRequest: (_, r) async => page.manifest.permits(r.url)
          ? null
          : WebResourceResponse(
              statusCode: 403,
              reasonPhrase: 'Forbidden',
              contentType: 'text/plain',
              data: Uint8List(0),
            ),
      onReceivedHttpError: (_, r, response) {
        if (r.isForMainFrame == true) {
          status(response.statusCode ?? 0, response.headers?['Retry-After']);
        }
      },
      onWebViewCreated: (c) async {
        evaluate = (script) => c.evaluateJavascript(source: script);
        back = c.goBack;
        reload = c.reload;
        try {
          await c.loadUrl(
            urlRequest: URLRequest(url: WebUri(page.url.toString())),
          );
          if (mounted) await probe();
        } catch (_) {
          page.fail(PluginFailureKind.unavailable, '无法加载网页');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !manual,
    child: Material(
      child: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: page.cancel,
                  icon: const Icon(Icons.close),
                ),
                IconButton(
                  tooltip: '返回',
                  onPressed: () => back?.call(),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    '手动验证 · ${current.host}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => reload?.call(),
                  icon: const Icon(Icons.refresh),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      manual = false;
                      resumed = true;
                    });
                    unawaited(probe());
                  },
                  child: const Text('继续'),
                ),
              ],
            ),
            Expanded(child: view()),
          ],
        ),
      ),
    ),
  );
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../data/webdav_sync.dart';
import '../../providers/core_providers.dart';
import '../../providers/feed_providers.dart';
import '../../providers/settings_provider.dart';
import '../../data/repositories/scene_repository.dart';

class WebDavDialog extends ConsumerStatefulWidget {
  const WebDavDialog({super.key});
  @override
  ConsumerState<WebDavDialog> createState() => _WebDavDialogState();
}

class _WebDavDialogState extends ConsumerState<WebDavDialog> {
  static const storage = FlutterSecureStorage();
  static const key = 'wepseed.dav.v1';
  final folder = TextEditingController(),
      user = TextEditingController(),
      password = TextEditingController();
  bool busy = true;
  String status = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await storage.read(key: key);
      if (value != null && mounted) {
        final data = jsonDecode(value);
        folder.text = data['folder'];
        user.text = data['user'];
        password.text = data['password'];
      }
    } catch (_) {
      status = '未能读取本机凭据';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    folder.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> sync() async {
    setState(() {
      busy = true;
      status = '正在合并两端的书架…';
    });
    final client = http.Client();
    try {
      final service = WebDavSync(ref.read(databaseProvider), client);
      final url = folder.text.trim(),
          name = user.text.trim(),
          secret = password.text;
      final result = await service.run(
        url,
        name,
        secret,
        confirmPlugins: _confirmPlugins,
        confirmBookmarkRecovery: _confirmBookmarkRecovery,
        refresh: () async {
          if (!mounted) return;
          final scope = await SceneRepository(
            ref.read(databaseProvider),
          ).getScope();
          if (!mounted) return;
          final settings = ref.read(settingsProvider).value;
          if (settings == null || settings.wifiOnly || !settings.autoRefresh) {
            return;
          }
          await ref
              .read(feedActionsProvider)
              .refreshAll(feedIds: scope.feedIds);
        },
      );
      status = result;
      try {
        await storage.write(
          key: key,
          value: jsonEncode({'folder': url, 'user': name, 'password': secret}),
        );
      } catch (_) {
        status += ' · 本机未能保存凭据';
      }
    } on SyncError catch (e) {
      status = e.message;
    } catch (_) {
      status = '同步未完成，请检查连接和同步文件后重试';
    } finally {
      client.close();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _confirmBookmarkRecovery() async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('重建收藏同步记录？'),
            content: const Text(
              '本机同步记录已损坏，无法判断哪些收藏被取消过。重建会保留两端所有收藏，之前取消的收藏可能重新出现。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('保留两端收藏并重建'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _confirmPlugins(List<SyncPluginReview> reviews) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('授权同步的插件'),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('这些插件可读取以下来源。登录状态和自动更新授权不会同步。'),
                    const SizedBox(height: 12),
                    for (final review in reviews) ...[
                      Text(
                        '${review.plugin.manifest.name} · ${review.plugin.manifest.version}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(review.reason),
                      if (review.previous != null)
                        Text(
                          '本机：${review.previous!.manifest.version} · ${review.previous!.manifest.origins.join('、')}',
                        ),
                      if (review.plugin.updateUrl != null)
                        Text('发布：${Uri.parse(review.plugin.updateUrl!).host}'),
                      Text(review.plugin.manifest.origins.join('、')),
                      if (review.plugin.manifest.usesWebView)
                        Text(
                          'WebView${review.plugin.manifest.requiresLogin ? ' · 人工登录' : ''}（本平台暂不可执行）',
                        ),
                      if (!review.canActivate) const Text('存在冲突，保留原清单，暂不启用。'),
                      const SizedBox(height: 14),
                    ],
                    const Text('暂缓授权仍保留订阅、场景和收藏。冲突插件将暂时停止执行。'),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('暂缓'),
              ),
              FilledButton(
                onPressed: reviews.any((r) => r.canActivate)
                    ? () => Navigator.pop(context, true)
                    : null,
                child: const Text('确认授权'),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('在另一台设备上续读'),
      content: SizedBox(
        width: 390,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('合并订阅、场景、已读和收藏。新设备需要单独授权插件；同步后拉取当前场景。'),
              const SizedBox(height: 12),
              const Text(
                '请使用私有目录。标准订阅地址可能含令牌，收藏含正文，快照为明文 JSON。插件私密安装地址、登录态和 WebDAV 凭据均留在本机。',
                style: TextStyle(fontSize: 12),
              ),
              TextField(
                enabled: !busy,
                controller: folder,
                decoration: const InputDecoration(labelText: 'HTTPS WebDAV 目录'),
              ),
              TextField(
                enabled: !busy,
                controller: user,
                decoration: const InputDecoration(labelText: '账号'),
              ),
              TextField(
                enabled: !busy,
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: '应用密码'),
              ),
              const SizedBox(height: 16),
              if (busy) const LinearProgressIndicator(),
              Text(status),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  try {
                    await storage.delete(key: key);
                    if (mounted) {
                      folder.clear();
                      user.clear();
                      password.clear();
                      setState(() => status = '已移除本机凭据');
                    }
                  } catch (_) {
                    if (mounted) setState(() => status = '清除失败');
                  }
                },
          child: const Text('忘记账号'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(onPressed: busy ? null : sync, child: const Text('立即同步')),
      ],
    ),
  );
}

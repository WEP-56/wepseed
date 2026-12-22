import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../data/webdav_sync.dart';
import '../../providers/core_providers.dart';
import '../../providers/feed_providers.dart';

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
        refresh: () async {
          if (mounted) await ref.read(feedActionsProvider).refreshAll();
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
              const Text('手动合并订阅、已读和收藏。取消收藏会同步，订阅只合并新增。同步后会自动拉取文章。'),
              const SizedBox(height: 12),
              const Text(
                '请使用可信的私有目录。订阅地址可能含令牌，收藏含正文，均以明文 JSON 保存到服务器。凭据仅保存在本机。',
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

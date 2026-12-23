import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/rsshub/radar_models.dart';
import 'package:wepseed/data/rsshub/radar_prefs.dart';
import 'package:wepseed/providers/radar_providers.dart';

/// 订阅添加成功后，雷达草稿应保留当前实例、清掉来源/路由/参数，并落盘；
/// 否则重开应用还会停在上一份已完成的表单上。
Future<void> _waitLoaded(bool Function() ready) async {
  for (var i = 0; i < 200; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('timed out waiting for the persisted draft to load');
}

void main() {
  test('resetAfterAdd 保留实例、清掉来源/路由/参数并落盘', () async {
    final dir = await Directory.systemTemp.createTemp('radar_draft_test');
    addTearDown(() => dir.delete(recursive: true));
    final prefs = RadarPrefs(directory: dir);
    await prefs.saveDraft(
      const RadarDraft(
        instanceId: 'custom',
        customInstanceUrl: 'https://rsshub.example.com',
        namespace: 'twitter',
        routePath: '/twitter/user/:id',
        params: {'id': 'yetone'},
        query: 'twit',
      ),
    );

    final container = ProviderContainer(
      overrides: [radarPrefsProvider.overrideWith((ref) => prefs)],
    );
    addTearDown(container.dispose);

    // 等 build() 里的一次性 _load 把预写草稿读进来。
    await _waitLoaded(
      () => container.read(radarDraftProvider).instanceId == 'custom',
    );

    await container.read(radarDraftProvider.notifier).resetAfterAdd();

    final state = container.read(radarDraftProvider);
    expect(state.instanceId, 'custom');
    expect(state.customInstanceUrl, 'https://rsshub.example.com');
    expect(state.namespace, isEmpty);
    expect(state.routePath, isEmpty);
    expect(state.params, isEmpty);
    expect(state.query, isEmpty);

    // 落盘：重开应用读到的也是重置后的草稿。
    final reloaded = await prefs.loadDraft();
    expect(reloaded.instanceId, 'custom');
    expect(reloaded.customInstanceUrl, 'https://rsshub.example.com');
    expect(reloaded.namespace, isEmpty);
    expect(reloaded.routePath, isEmpty);
    expect(reloaded.params, isEmpty);
  });

  test('非自定义实例也保留所选实例', () async {
    final dir = await Directory.systemTemp.createTemp('radar_draft_test');
    addTearDown(() => dir.delete(recursive: true));
    final prefs = RadarPrefs(directory: dir);
    await prefs.saveDraft(
      const RadarDraft(
        instanceId: 'ktachibana',
        namespace: 'bilibili',
        routePath: '/bilibili/user/video/:uid',
        params: {'uid': '2267573'},
      ),
    );

    final container = ProviderContainer(
      overrides: [radarPrefsProvider.overrideWith((ref) => prefs)],
    );
    addTearDown(container.dispose);

    await _waitLoaded(
      () => container.read(radarDraftProvider).instanceId == 'ktachibana',
    );

    await container.read(radarDraftProvider.notifier).resetAfterAdd();

    final state = container.read(radarDraftProvider);
    expect(state.instanceId, 'ktachibana');
    expect(state.namespace, isEmpty);
    expect(state.params, isEmpty);
  });
}

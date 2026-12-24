import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/db/app_database.dart';
import '../../data/models/models.dart';
import '../../data/translation/document.dart';
import '../../providers/core_providers.dart';
import '../../providers/llm_providers.dart';
import '../../providers/translation_provider.dart';

String translationLabel(TranslationPreference p) =>
    '${languages[p.source]} → ${languages[p.target]} · ${p.automatic ? "打开时翻译" : "点击翻译"}';

class TranslationSettings extends ConsumerWidget {
  const TranslationSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(translationPreferencesProvider).value;
    final providers = ref.watch(llmProvidersListProvider).value ?? [];
    final names = {
      for (final item in providers.where((e) => e.isEnabled))
        item.id: item.name,
    };
    final models = <String, String>{
      for (final m
          in ref.watch(allLlmModelsProvider).value ?? const <LlmModel>[])
        if (names.containsKey(m.providerId))
          m.id: '${names[m.providerId]} · ${m.displayName}',
    };
    final db = ref.watch(databaseProvider);
    Future<void> save(TranslationPreference row) async {
      try {
        await db.into(db.translationPreferences).insertOnConflictUpdate(row);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('无法保存翻译设置')));
        }
      }
    }

    Widget choice(
      String title,
      String? value,
      Map<String, String> choices,
      void Function(String) change,
    ) => DropdownButtonFormField<String>(
      key: ValueKey((title, value)),
      initialValue: choices.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: title),
      hint: const Text('请选择'),
      items: [
        for (final item in choices.entries)
          DropdownMenuItem(
            value: item.key,
            child: Text(item.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) change(v);
      },
    );
    return AlertDialog(
      title: const Text('文章翻译'),
      content: SizedBox(
        width: 390,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p == null)
                const LinearProgressIndicator()
              else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用翻译'),
                  value: p.enabled,
                  onChanged: (v) => save(p.copyWith(enabled: v)),
                ),
                choice(
                  '使用模型',
                  p.model,
                  models,
                  (v) => save(p.copyWith(model: Value(v))),
                ),
                if (!models.containsKey(p.model))
                  Text(
                    models.isEmpty ? '请先在提供商中添加模型并启用提供商' : '请选择可用的翻译模型',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: choice(
                        '原文语言',
                        p.source,
                        languages,
                        (v) => save(
                          p.copyWith(
                            source: v,
                            target: v == p.target ? p.source : p.target,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '交换语言',
                      onPressed: () =>
                          save(p.copyWith(source: p.target, target: p.source)),
                      icon: const Icon(Icons.swap_horiz_rounded),
                    ),
                    Expanded(
                      child: choice(
                        '译文语言',
                        p.target,
                        languages,
                        (v) => save(
                          p.copyWith(
                            target: v,
                            source: v == p.source ? p.target : p.source,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                choice('请求格式', p.requestFormat, const {
                  'auto': '自动选择',
                  'json': '通用模型 · JSON',
                  'plain': '翻译专用模型 · 纯文本',
                }, (v) => save(p.copyWith(requestFormat: v))),
                const SizedBox(height: 12),
                choice('翻译倾向', p.tone, {
                  for (final t in tones) t: t,
                }, (v) => save(p.copyWith(tone: v))),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('打开文章时翻译'),
                  subtitle: Text(
                    p.automatic
                        ? '仅在识别为${languages[p.source]}时显示双语，无法判断时跳过'
                        : '点击阅读页顶部的翻译图标后开始',
                  ),
                  value: p.automatic,
                  onChanged: (v) => save(p.copyWith(automatic: v)),
                ),
                Text(
                  '翻译会将文章文字发送到所选提供商，可能产生费用。译文缓存在本机。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await db.delete(db.translationCache).go();
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已清空译文缓存')));
            }
          },
          child: const Text('清空译文缓存'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

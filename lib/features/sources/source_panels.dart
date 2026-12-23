import '../../desktop/desk_state.dart';
import '../browser/plugin_browser.dart';
import 'dart:convert';

import 'package:drift/drift.dart' hide Column, Table;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../core/utils/monogram.dart';
import '../../data/db/app_database.dart';
import '../../data/browser/cache_service.dart';
import '../../data/browser/download_service.dart';
import '../../data/plugins/manifest.dart';
import '../../data/plugins/registry.dart';
import '../../data/repositories/drift_feed_repository.dart';
import '../../data/rss/feed_identity.dart';
import '../../data/rss/opml.dart';
import '../../providers/core_providers.dart';
import '../../providers/feed_providers.dart';
import '../../providers/scene_providers.dart';

final pluginRegistryProvider = Provider<PluginRegistry>(
  (ref) => PluginRegistry(ref.watch(databaseProvider)),
);
final installedPluginsProvider = StreamProvider.autoDispose<List<PluginRow>>(
  (ref) => ref.watch(pluginRegistryProvider).watchPlugins(),
);
final pluginIndexesProvider = StreamProvider.autoDispose<List<PluginIndexRow>>(
  (ref) => ref.watch(pluginRegistryProvider).watchIndexes(),
);
final sourceRowsProvider = StreamProvider.autoDispose<List<FeedRow>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.feeds,
  )..orderBy([(f) => OrderingTerm.asc(f.createdAt)])).watch();
});

DriftFeedRepository _repo(WidgetRef ref) {
  final repo = ref.read(feedRepositoryProvider);
  if (repo is! DriftFeedRepository) throw const FormatException('当前信息源不可用');
  return repo;
}

String _message(Object error) => error
    .toString()
    .replaceFirst('FormatException: ', '')
    .replaceFirst('Exception: ', '');

Future<T?> _panel<T>(BuildContext context, Widget child) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  if (wide) {
    return showDialog<T>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? AppColors.inkElevated
            : AppColors.canvas,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(context).height * .85,
          ),
          child: child,
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              (MediaQuery.sizeOf(context).height * .85 -
                      MediaQuery.viewInsetsOf(context).bottom)
                  .clamp(100.0, double.infinity)
                  .toDouble(),
        ),
        child: Material(
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.inkElevated
              : AppColors.canvas,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(top: false, child: child),
        ),
      ),
    ),
  );
}

class _PanelBody extends StatelessWidget {
  const _PanelBody(this.title, {required this.child, this.actions = const []});
  final String title;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            ...actions,
            IconButton(
              icon: const Icon(Icons.close_rounded),
              tooltip: '关闭',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Flexible(child: SingleChildScrollView(child: child)),
      ],
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.onPressed);
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
    ),
    child: Text(label),
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.error);
  final String? error;
  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 8),
          child: Text(error!, style: Theme.of(context).textTheme.bodySmall),
        );
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

Future<String?> _textEntry(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
  int lines = 1,
}) => _panel<String>(
  context,
  _TextEntryPanel(title: title, hint: hint, initial: initial, lines: lines),
);

class _TextEntryPanel extends StatefulWidget {
  const _TextEntryPanel({
    required this.title,
    required this.hint,
    required this.initial,
    required this.lines,
  });

  final String title;
  final String hint;
  final String initial;
  final int lines;

  @override
  State<_TextEntryPanel> createState() => _TextEntryPanelState();
}

class _TextEntryPanelState extends State<_TextEntryPanel> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PanelBody(
    widget.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          maxLines: widget.lines,
          decoration: InputDecoration(hintText: widget.hint),
        ),
        const SizedBox(height: 16),
        _Action('继续', () {
          final value = _controller.text.trim();
          if (value.isNotEmpty) Navigator.pop(context, value);
        }),
      ],
    ),
  );
}

Future<String?> _readFile() async {
  final file = await openFile(
    acceptedTypeGroups: [
      const XTypeGroup(
        label: 'JSON 插件',
        extensions: ['json'],
        mimeTypes: ['application/json', 'text/plain'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > 1024 * 1024) {
    throw const FormatException('插件文件最大 1 MiB');
  }
  final bytes = await file.readAsBytes();
  if (bytes.length > 1024 * 1024) throw const FormatException('插件文件最大 1 MiB');
  return utf8.decode(bytes);
}

/// Scope choices are only persisted with the subscription, never with preview.
class _SceneChoices extends StatelessWidget {
  const _SceneChoices({
    required this.scenes,
    required this.selected,
    required this.changed,
  });
  final List<SceneRow> scenes;
  final Set<String> selected;
  final ValueChanged<Set<String>> changed;
  @override
  Widget build(BuildContext context) {
    if (scenes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('加入场景', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final scene in scenes)
                FilterChip(
                  label: Text(scene.name),
                  selected: selected.contains(scene.id),
                  showCheckmark: true,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  onSelected: (value) => changed(
                    value
                        ? ({...selected}..add(scene.id))
                        : ({...selected}..remove(scene.id)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Set<String> _initialScenes(List<SceneRow> scenes, String? current) =>
    current != null && scenes.any((s) => s.id == current) ? {current} : {};

Future<bool?> showAddSource(
  BuildContext context,
  WidgetRef ref, {
  String? initialUrl,
}) => _panel<bool>(context, _AddSourcePanel(initialUrl: initialUrl));

Future<void> showSourceManager(
  BuildContext context,
  WidgetRef ref, {
  bool pending = false,
}) async => _panel<void>(context, _ManagerPanel(pending: pending));

Future<void> showSourceImport(BuildContext context, WidgetRef ref) async =>
    _panel<void>(context, const _ImportPanel());

class _AddSourcePanel extends ConsumerStatefulWidget {
  const _AddSourcePanel({this.initialUrl});
  final String? initialUrl;
  @override
  ConsumerState<_AddSourcePanel> createState() => _AddSourcePanelState();
}

class _AddSourcePanelState extends ConsumerState<_AddSourcePanel> {
  late final TextEditingController _url = TextEditingController(
    text: widget.initialUrl ?? '',
  );
  Set<String>? _scenes;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install(
    PluginManifest manifest, {
    required String source,
    SourceDocument? document,
  }) async {
    if (!mounted) return;
    final approved = await _showInstallConfirmation(
      context,
      manifest,
      document: document,
    );
    if (approved == null || !mounted) return;
    await ref
        .read(pluginRegistryProvider)
        .install(
          manifest,
          sourceType: source,
          updateUrl: document?.requestedUrl,
          autoUpdate: approved.autoUpdate,
          shareUpdateUrl: approved.shareUpdateUrl,
          etag: document?.response.etag,
          lastModified: document?.response.lastModified,
        );
    if (!mounted) return;
    final result = await _panel<bool>(
      context,
      _PluginParameters(manifest: manifest, initialSceneIds: _scenes),
    );
    if (!mounted) return;
    if (result == true) {
      Navigator.pop(context, true);
    } else {
      showAppToast('插件已安装', context: context);
    }
  }

  Future<void> _add({bool standardOnly = false}) => _run(() async {
    final url = _url.text.trim();
    if (url.isEmpty) throw const FormatException('请输入地址');
    final normalized = url.contains('://') ? url : 'https://$url';
    final uri = Uri.tryParse(normalized);
    if (!standardOnly &&
        uri?.scheme == 'https' &&
        uri?.path.toLowerCase().endsWith('.json') == true) {
      final document = await ref
          .read(pluginRegistryProvider)
          .download(normalized);
      if (!mounted) return;
      switch (document.kind) {
        case 'plugin':
          await _install(
            PluginManifest.parse(document.body),
            source: 'link',
            document: document,
          );
          return;
        case 'index':
          if (!document.requestedUrl.path.endsWith('/index.json')) {
            throw const FormatException('仓库地址必须以 /index.json 结尾');
          }
          await _panel<void>(
            context,
            _RepositoryPreview(
              initialUrl: document.requestedUrl.toString(),
              document: document,
            ),
          );
          return;
        case 'feed':
          await _repo(ref).addStandardFromFetchedJson(
            document.response,
            sceneIds: _scenes ?? {},
          );
          break;
        default:
          throw const FormatException('这是普通 JSON API，请提供 JSON 插件规则');
      }
    } else {
      final repo = ref.read(feedRepositoryProvider);
      if (repo is DriftFeedRepository) {
        await repo.addStandardFeed(url, sceneIds: _scenes ?? {});
      } else {
        await repo.addFeed(url);
      }
    }
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> _paste() => _run(() async {
    final content = await _textEntry(context, '粘贴插件', '完整 JSON 清单', lines: 8);
    if (content == null || !mounted) return;
    await _install(PluginManifest.parse(content), source: 'paste');
  });

  Future<void> _file() => _run(() async {
    final content = await _readFile();
    if (content == null || !mounted) return;
    await _install(PluginManifest.parse(content), source: 'file');
  });

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(sceneScopeProvider).value;
    final scenes = scope?.scenes ?? const <SceneRow>[];
    if (scope != null) _scenes ??= _initialScenes(scenes, scope.id);
    return _PanelBody(
      '添加订阅',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _url,
            autofocus: true,
            keyboardType: TextInputType.url,
            enabled: !_busy,
            decoration: const InputDecoration(hintText: '网站、Feed 或 .json 插件链接'),
            onSubmitted: (_) => _add(),
          ),
          if (scope != null)
            _SceneChoices(
              scenes: scenes,
              selected: _scenes ?? {},
              changed: (s) => setState(() => _scenes = s),
            ),
          const SizedBox(height: 12),
          _Action(_busy ? '处理中…' : '继续', _busy || scope == null ? null : _add),
          _ErrorLine(_error),
          // A manually entered standard Feed may be larger than 1 MiB or on
          // a trusted LAN. Explicitly choose the legacy parser; never execute
          // a plugin or silently loosen its public HTTPS boundary.
          if (_error != null &&
              Uri.tryParse(
                    _url.text.trim(),
                  )?.path.toLowerCase().endsWith('.json') ==
                  true)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : () => _add(standardOnly: true),
                child: const Text('作为标准 Feed 添加'),
              ),
            ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.content_paste_rounded),
            title: const Text('粘贴 JSON'),
            enabled: !_busy,
            onTap: _paste,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.file_open_outlined),
            title: const Text('选择文件'),
            enabled: !_busy,
            onTap: _file,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.extension_outlined),
            title: const Text('使用已安装插件'),
            enabled: !_busy,
            onTap: () async {
              final added = await _panel<bool>(
                context,
                _InstalledChooser(initialSceneIds: _scenes ?? {}),
              );
              if (added == true && context.mounted) {
                Navigator.pop(context, true);
              }
            },
          ),
        ],
      ),
    );
  }
}

Iterable<String> _permissionLines(PluginManifest manifest) sync* {
  for (final pair in [('列表', manifest.list), ('正文', manifest.detail)]) {
    final endpoint = pair.$2;
    if (endpoint == null) continue;
    final request = endpoint.request;
    if (request.engine != 'webview') continue;
    final types = request.actions
        .map(
          (a) => switch (a.type) {
            'expand' => '展开',
            'scroll' => '滚动',
            'waitFor' => '等待',
            _ => a.type,
          },
        )
        .toSet();
    yield '${pair.$1} · WebView${request.requiresLogin ? ' · 人工登录' : ''}${types.isEmpty ? '' : ' · ${types.join('、')}'}';
  }
}

class _InstallConsent {
  const _InstallConsent(this.autoUpdate, this.shareUpdateUrl);
  final bool autoUpdate, shareUpdateUrl;
}

Future<_InstallConsent?> _showInstallConfirmation(
  BuildContext context,
  PluginManifest manifest, {
  SourceDocument? document,
  PluginManifest? previous,
  String? candidateUrl,
}) {
  var automatic = document != null;
  var share = false;
  final publicEligible =
      document != null &&
      !document.requestedUrl.hasQuery &&
      document.requestedUrl.userInfo.isEmpty &&
      !document.requestedUrl.hasFragment;
  return _panel<_InstallConsent>(
    context,
    StatefulBuilder(
      builder: (context, setState) => _PanelBody(
        previous == null ? '确认插件' : '确认新版权限',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              manifest.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              '${manifest.version}${manifest.author == null ? '' : ' · ${manifest.author}'}',
            ),
            if (manifest.description?.isNotEmpty == true) ...[
              const SizedBox(height: 12),
              Text(manifest.description!),
            ],
            if (document != null) ...[
              const SizedBox(height: 18),
              Text('发布地址', style: Theme.of(context).textTheme.titleSmall),
              SelectableText(PluginRegistry.displayUrl(document.requestedUrl)),
              if (document.requestedUrl.host !=
                      document.response.finalUrl.host ||
                  document.requestedUrl.port != document.response.finalUrl.port)
                Text(
                  '最终来源：${PluginRegistry.displayUrl(document.response.finalUrl)}',
                ),
            ],
            if (candidateUrl != null) ...[
              const SizedBox(height: 12),
              Text(
                '候选发布地址：${PluginRegistry.displayUrl(Uri.parse(candidateUrl))}',
              ),
            ],
            if (previous != null) ...[
              const SizedBox(height: 12),
              Text('旧版 · ${previous.version}'),
              ...previous.origins.map((s) => Text(s)),
              ..._permissionLines(previous).map((s) => Text(s)),
            ],
            const SizedBox(height: 18),
            Text('访问来源', style: Theme.of(context).textTheme.titleSmall),
            ...manifest.origins.map(
              (s) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(s),
              ),
            ),
            if (manifest.usesWebView) ...[
              ..._permissionLines(manifest).map((s) => Text(s)),
              const SizedBox(height: 18),
              Text('WebView · ${manifest.requiresLogin ? '需人工登录' : '动态网页'}'),
              const SizedBox(height: 4),
              const Text('网页将在独立浏览器会话中加载。如需验证，请在窗口内手动完成。'),
            ],
            if (document != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动更新'),
                value: automatic,
                onChanged: (v) => setState(() => automatic = v),
              ),
            if (publicEligible)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('公开链接，随 WebDAV 同步安装地址'),
                value: share,
                onChanged: (v) => setState(() => share = v ?? false),
              ),
            const SizedBox(height: 18),
            _Action(
              previous == null ? '确认安装' : '确认更新',
              () => Navigator.pop(context, _InstallConsent(automatic, share)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InstalledChooser extends ConsumerWidget {
  const _InstalledChooser({required this.initialSceneIds});
  final Set<String> initialSceneIds;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(installedPluginsProvider);
    return _PanelBody(
      '已安装插件',
      child: rows.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text(_message(e)),
        data: (plugins) => plugins.isEmpty
            ? const Text('还没有安装插件')
            : Column(
                children: [
                  for (final p in plugins)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(PluginRegistry.manifestOf(p).name),
                      subtitle: Text(
                        '${p.version}${p.enabled ? '' : ' · 待确认权限'}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        try {
                          final registry = ref.read(pluginRegistryProvider);
                          if (!p.enabled) {
                            await _pluginAction(context, ref, p, 'enable');
                          }
                          final installed = await registry.plugin(p.id);
                          if (installed == null ||
                              !installed.enabled ||
                              !context.mounted) {
                            return;
                          }
                          final added = await _panel<bool>(
                            context,
                            _PluginParameters(
                              manifest: PluginRegistry.manifestOf(installed),
                              initialSceneIds: initialSceneIds,
                            ),
                          );
                          if (added == true && context.mounted) {
                            Navigator.pop(context, true);
                          }
                        } catch (e) {
                          if (context.mounted) {
                            showAppToast(_message(e), context: context);
                          }
                        }
                      },
                    ),
                ],
              ),
      ),
    );
  }
}

class _PluginParameters extends ConsumerStatefulWidget {
  const _PluginParameters({
    required this.manifest,
    this.initialSceneIds,
    this.initialValues,
  });
  final PluginManifest manifest;
  final Set<String>? initialSceneIds;
  final Map<String, String>? initialValues;
  @override
  ConsumerState<_PluginParameters> createState() => _PluginParametersState();
}

class _PluginParametersState extends ConsumerState<_PluginParameters> {
  late final _title = TextEditingController(text: widget.manifest.name);
  late final _controllers = {
    for (final p in widget.manifest.parameters)
      if (p.type == 'text')
        p.key: TextEditingController(
          text: widget.initialValues?[p.key] ?? p.defaultValue ?? '',
        ),
  };
  late final Map<String, String> _selected = {
    for (final p in widget.manifest.parameters)
      if (p.type == 'select' &&
          (widget.initialValues?[p.key] ?? p.defaultValue) != null)
        p.key: (widget.initialValues?[p.key] ?? p.defaultValue)!,
  };
  Set<String>? _scenes;
  PluginPreview? _preview;
  FeedRow? _existing;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _title.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> _values() => widget.manifest.effectiveParameters({
    ..._selected,
    for (final e in _controllers.entries) e.key: e.value.text,
  });
  void _changed() => setState(() {
    _preview = null;
    _existing = null;
    _error = null;
  });
  Future<void> _next() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final manifest = widget.manifest;
      final values = _values();
      if (_existing != null) {
        final scenes = ref.read(sceneRepositoryProvider);
        for (final id in _scenes!) {
          await scenes.addMembers(id, [_existing!.id]);
        }
        if (mounted) Navigator.pop(context, true);
        return;
      }
      if (_preview != null) {
        await _repo(ref).addPluginFeed(
          _preview!,
          title: _title.text.trim(),
          sceneIds: _scenes!,
        );
        if (mounted) Navigator.pop(context, true);
        return;
      }
      final db = ref.read(databaseProvider);
      final existing =
          await (db.select(db.feeds)..where(
                (f) => f.identityKey.equals(
                  pluginIdentityKey(manifest.id, values),
                ),
              ))
              .getSingleOrNull();
      if (!mounted) return;
      if (existing != null) {
        setState(() => _existing = existing);
      } else {
        final preview = await _repo(ref).previewPlugin(manifest, values);
        if (mounted) setState(() => _preview = preview);
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(sceneScopeProvider).value;
    final scenes = scope?.scenes ?? const <SceneRow>[];
    if (scope != null) {
      _scenes ??= widget.initialSceneIds == null
          ? _initialScenes(scenes, scope.id)
          : {...widget.initialSceneIds!};
    }
    final preview = _preview;
    return _PanelBody(
      '新订阅',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.manifest.name,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: '订阅名称'),
          ),
          for (final p in widget.manifest.parameters) ...[
            const SizedBox(height: 12),
            if (p.type == 'text')
              TextField(
                controller: _controllers[p.key],
                enabled: !_busy,
                onChanged: (_) => _changed(),
                decoration: InputDecoration(labelText: p.label),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _selected[p.key],
                decoration: InputDecoration(labelText: p.label),
                items: [
                  for (final opt in p.options)
                    DropdownMenuItem(value: opt, child: Text(opt)),
                ],
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) {
                          _selected[p.key] = v;
                          _changed();
                        }
                      },
              ),
          ],
          _SceneChoices(
            scenes: scenes,
            selected: _scenes ?? {},
            changed: (s) => setState(() => _scenes = s),
          ),
          if (_existing != null)
            TextButton.icon(
              onPressed: () => openSourceRoute(context, ref, _existing!.id),
              icon: const Icon(Icons.open_in_new),
              label: Text('已订阅 · 查看「${_existing!.title}」'),
            ),
          if (preview != null) ...[
            const SizedBox(height: 12),
            Text('预览', style: Theme.of(context).textTheme.titleSmall),
            if (preview.parsed.feed.items.isEmpty) const Text('没有新文章'),
            ...preview.parsed.feed.items
                .take(3)
                .map(
                  (item) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      item.publishedAt
                          .toLocal()
                          .toIso8601String()
                          .split('T')
                          .first,
                    ),
                  ),
                ),
          ],
          _ErrorLine(_error),
          const SizedBox(height: 14),
          _Action(
            _busy
                ? '处理中…'
                : _existing != null
                ? _scenes!.isEmpty
                      ? '完成'
                      : '加入选中场景'
                : preview == null
                ? '预览'
                : '确认添加',
            _busy || scope == null ? null : _next,
          ),
          if (preview == null && _existing == null)
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, false),
              child: const Text('仅安装插件'),
            ),
        ],
      ),
    );
  }
}

final _membershipProvider = StreamProvider.autoDispose(
  (ref) => ref
      .watch(databaseProvider)
      .select(ref.watch(databaseProvider).sceneFeeds)
      .watch(),
);

String _status(FeedRow f) {
  if (f.isPaused) return '已暂停';
  return switch (f.runStatus) {
    'ready' => f.lastErrorMessage == null ? '' : '刷新失败',
    'missingPlugin' => '缺少插件',
    'permissionPending' || 'needsApproval' => '待确认权限',
    'needsAction' || 'needsInteraction' => '需要操作',
    'cooldown' || 'rateLimited' => '冷却中',
    'offline' => '网络不可用',
    'unsupported' => '能力不可用',
    _ => '需要查看',
  };
}

String _domain(FeedRow f) => Uri.tryParse(f.url)?.host ?? '';

class _ManagerPanel extends ConsumerStatefulWidget {
  const _ManagerPanel({required this.pending});
  final bool pending;
  @override
  ConsumerState<_ManagerPanel> createState() => _ManagerPanelState();
}

class _ManagerPanelState extends ConsumerState<_ManagerPanel> {
  int _page = 0;
  String _type = 'all', _scene = 'all';
  late String _state = widget.pending ? 'action' : 'all';
  @override
  Widget build(BuildContext context) {
    final scopes = ref.watch(sceneScopeProvider).value;
    final membership = ref.watch(_membershipProvider).value;
    final feeds = ref.watch(sourceRowsProvider);
    final plugins = ref.watch(installedPluginsProvider);
    final indexes = ref.watch(pluginIndexesProvider);
    final currentScene =
        scopes?.scenes.any((s) => s.id == _scene) == true ||
            _scene == 'all' ||
            _scene == 'unclassified'
        ? _scene
        : 'all';
    return _PanelBody(
      '订阅源',
      actions: [
        IconButton(
          icon: const Icon(Icons.add_rounded),
          tooltip: '添加订阅',
          onPressed: () => showAddSource(context, ref),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('全部源')),
              ButtonSegment(value: 1, label: Text('已安装插件')),
              ButtonSegment(value: 2, label: Text('仓库')),
            ],
            selected: {_page},
            showSelectedIcon: false,
            style: ButtonStyle(
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              side: const WidgetStatePropertyAll(BorderSide.none),
            ),
            onSelectionChanged: (value) => setState(() => _page = value.first),
          ),
          const SizedBox(height: 16),
          if (_page == 0) ...[
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _FilterDrop(
                  value: currentScene,
                  items: {
                    'all': '所有场景',
                    'unclassified': '未分类',
                    for (final s in scopes?.scenes ?? const <SceneRow>[])
                      s.id: s.name,
                  },
                  onChanged: (v) => setState(() => _scene = v),
                ),
                _FilterDrop(
                  value: _type,
                  items: const {
                    'all': '所有类型',
                    'standard': '标准订阅',
                    'plugin': '插件',
                  },
                  onChanged: (v) => setState(() => _type = v),
                ),
                _FilterDrop(
                  value: _state,
                  items: const {
                    'all': '所有状态',
                    'paused': '已暂停',
                    'action': '需要操作',
                  },
                  onChanged: (v) => setState(() => _state = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            feeds.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(_message(e)),
              data: (rows) {
                final selected = rows.where((f) {
                  if (_type != 'all' && f.kind != _type) return false;
                  if (_state == 'paused' && !f.isPaused) return false;
                  if (_state == 'action' &&
                      (f.isPaused ||
                          !{
                            'needsAction',
                            'needsInteraction',
                            'needsApproval',
                            'permissionPending',
                            'missingPlugin',
                          }.contains(f.runStatus))) {
                    return false;
                  }
                  if (currentScene != 'all') {
                    if (membership == null) return false;
                    if (currentScene == 'unclassified') {
                      return !membership.any((m) => m.feedId == f.id);
                    }
                    if (!membership.any(
                      (m) => m.feedId == f.id && m.sceneId == currentScene,
                    )) {
                      return false;
                    }
                  }
                  return true;
                }).toList();
                return selected.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('这里还没有订阅源'),
                      )
                    : Column(
                        children: [
                          for (final f in selected)
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 3,
                              ),
                              leading: MonogramAvatar(
                                label: f.title,
                                size: 36,
                                seed: f.id,
                              ),
                              title: Text(
                                f.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  _domain(f),
                                  if (f.kind == 'plugin') '插件',
                                  if (_status(f).isNotEmpty) _status(f),
                                ].where((x) => x.isNotEmpty).join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: _SourceMenu(row: f),
                            ),
                        ],
                      );
              },
            ),
          ] else if (_page == 1) ...[
            plugins.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(_message(e)),
              data: (rows) => rows.isEmpty
                  ? const Text('还没有安装插件')
                  : Column(
                      children: [for (final p in rows) _PluginTile(row: p)],
                    ),
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.add_link_rounded),
              title: const Text('订阅仓库'),
              onTap: () => _panel<void>(context, const _RepositoryPreview()),
            ),
            indexes.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(_message(e)),
              data: (rows) =>
                  Column(children: [for (final i in rows) _IndexTile(row: i)]),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterDrop extends StatelessWidget {
  const _FilterDrop({
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final String value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final e in items.entries)
        PopupMenuItem(
          value: e.key,
          child: Row(
            children: [
              Expanded(child: Text(e.value)),
              if (value == e.key) const Icon(Icons.check_rounded, size: 16),
            ],
          ),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(items[value] ?? items.values.first),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more_rounded, size: 18),
        ],
      ),
    ),
  );
}

class _SourceMenu extends ConsumerWidget {
  const _SourceMenu({required this.row});
  final FeedRow row;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: '更多',
    onSelected: (action) => _sourceAction(context, ref, row, action),
    itemBuilder: (_) => _sourceActions(row).entries
        .map((e) => PopupMenuItem(value: e.key, child: Text(e.value)))
        .toList(),
  );
}

Map<String, String> _sourceActions(FeedRow row) => {
  'refresh': row.runStatus == 'needsAction' ? '处理并刷新' : '刷新',
  'pause': row.isPaused ? '恢复' : '暂停',
  'rename': '改名',
  'scenes': '场景归属',
  if (row.lastErrorMessage != null || _status(row).isNotEmpty) 'error': '查看状态',
  if (row.kind == 'plugin') ...{
    'params': '查看参数',
    'recreate': '以新参数创建',
    'version': '插件版本',
  },
  'remove': '退订',
};

Future<void> showSingleSourceMenu(
  BuildContext context,
  WidgetRef ref,
  String feedId,
) async {
  final db = ref.read(databaseProvider);
  final row = await (db.select(
    db.feeds,
  )..where((f) => f.id.equals(feedId))).getSingleOrNull();
  if (row == null || !context.mounted) return;
  final selection = await _panel<String>(
    context,
    _PanelBody(
      row.title,
      child: Column(
        children: [
          for (final e in _sourceActions(row).entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.value),
              onTap: () => Navigator.pop(context, e.key),
            ),
        ],
      ),
    ),
  );
  if (selection != null && context.mounted) {
    await _sourceAction(context, ref, row, selection);
  }
}

Future<void> _sourceAction(
  BuildContext context,
  WidgetRef ref,
  FeedRow row,
  String action,
) async {
  try {
    final registry = ref.read(pluginRegistryProvider);
    final db = ref.read(databaseProvider);
    final scenesRepo = ref.read(sceneRepositoryProvider);
    final actions = ref.read(feedActionsProvider);
    switch (action) {
      case 'refresh':
        await actions.refreshFeed(row.id);
        if (context.mounted) showAppToast('已刷新', context: context);
        return;
      case 'pause':
        await actions.setPaused(row.id, !row.isPaused);
        return;
      case 'rename':
        final name = await _textEntry(
          context,
          '改名',
          '订阅名称',
          initial: row.title,
        );
        if (name != null && context.mounted) {
          await _repo(ref).renameFeed(row.id, name);
        }
        return;
      case 'scenes':
      case 'remove':
        final scenes = await scenesRepo.watchScenes().first;
        final selected = <String>{};
        for (final scene in scenes) {
          if ((await scenesRepo.members(scene.id)).contains(row.id)) {
            selected.add(scene.id);
          }
        }
        if (!context.mounted) return;
        if (action == 'remove') {
          final names = scenes
              .where((s) => selected.contains(s.id))
              .map((s) => s.name)
              .join('、');
          if (await _confirm(
                context,
                '退订「${row.title}」？',
                '将移除此源及其订阅历史。${names.isEmpty ? '' : '影响场景：$names'}',
                '退订',
              ) &&
              context.mounted) {
            await actions.removeFeed(row.id);
          }
        } else {
          final result = await _panel<Set<String>>(
            context,
            StatefulBuilder(
              builder: (ctx, change) => _PanelBody(
                '场景归属',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SceneChoices(
                      scenes: scenes,
                      selected: selected,
                      changed: (value) => change(() {
                        selected
                          ..clear()
                          ..addAll(value);
                      }),
                    ),
                    if (scenes.isEmpty) const Text('尚未创建场景'),
                    _Action('保存', () => Navigator.pop(ctx, {...selected})),
                  ],
                ),
              ),
            ),
          );
          if (result != null && context.mounted) {
            // One transaction; never briefly remove shared content membership.
            await db.transaction(() async {
              await (db.delete(
                db.sceneFeeds,
              )..where((m) => m.feedId.equals(row.id))).go();
              for (final id in result) {
                await scenesRepo.addMembers(id, [row.id]);
              }
            });
          }
        }
        return;
      case 'error':
        final host = Uri.tryParse(row.url)?.host.toLowerCase() ?? '';
        final cooldown = await db
            .customSelect(
              'SELECT cooldown_until FROM plugin_hosts WHERE host=?',
              variables: [Variable.withString(host)],
            )
            .getSingleOrNull();
        if (!context.mounted) return;
        final tick = cooldown?.read<int>('cooldown_until');
        final retry = tick == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(tick, isUtc: true);
        await _panel<void>(
          context,
          _PanelBody(
            '订阅状态',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_status(row).isEmpty ? '正常' : _status(row)),
                if (row.lastErrorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(row.lastErrorMessage!),
                  ),
                if (retry != null && retry.isAfter(DateTime.now()))
                  Text('可重试：${retry.toLocal()}'),
                if (row.kind == 'plugin' && row.pluginId != null)
                  TextButton(
                    onPressed: () =>
                        _openPluginById(context, ref, row.pluginId!),
                    child: const Text('查看插件'),
                  ),
              ],
            ),
          ),
        );
        return;
      case 'params':
        final params = Map<String, String>.from(
          jsonDecode(row.paramsJson) as Map,
        );
        await _panel<void>(
          context,
          _PanelBody(
            '订阅参数',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final entry in params.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.key),
                    subtitle: Text(entry.value),
                  ),
                if (params.isEmpty) const Text('无需参数'),
              ],
            ),
          ),
        );
        return;
      case 'recreate':
        final installed = await registry.plugin(row.pluginId!);
        if (!context.mounted) return;
        if (installed == null || !installed.enabled) {
          throw const FormatException('请先安装并确认插件权限');
        }
        await _panel<bool>(
          context,
          _PluginParameters(
            manifest: PluginRegistry.manifestOf(installed),
            initialValues: Map<String, String>.from(
              jsonDecode(row.paramsJson) as Map,
            ),
          ),
        );
        return;
      case 'version':
        await _openPluginById(context, ref, row.pluginId!);
        return;
    }
  } catch (e) {
    if (context.mounted) showAppToast(_message(e), context: context);
  }
}

Future<void> _openPluginById(
  BuildContext context,
  WidgetRef ref,
  String id,
) async {
  final p = await ref.read(pluginRegistryProvider).plugin(id);
  if (!context.mounted) return;
  if (p == null) {
    showAppToast('插件尚未安装', context: context);
    return;
  }
  await _panel<void>(context, _PanelBody('插件', child: _PluginTile(row: p)));
}

class _PluginTile extends ConsumerWidget {
  const _PluginTile({required this.row});
  final PluginRow row;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = PluginRegistry.manifestOf(row);
    final sources =
        ref
            .watch(sourceRowsProvider)
            .value
            ?.where((f) => f.pluginId == row.id)
            .length ??
        0;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: MonogramAvatar(
        label: manifest.name,
        size: 36,
        seed: manifest.id,
      ),
      title: Text(manifest.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          'v${row.version}',
          '$sources 个订阅',
          if (!row.enabled) '待确认权限',
          if (row.candidateManifestJson != null) '新版待确认',
          if (row.lastError != null) '检查异常',
        ].join(' · '),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '更多',
        onSelected: (v) => _pluginAction(context, ref, row, v),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'details', child: Text('查看权限')),
          if (row.enabled)
            const PopupMenuItem(value: 'create', child: Text('新建订阅')),
          if (!row.enabled)
            const PopupMenuItem(value: 'enable', child: Text('确认权限并启用')),
          if (row.candidateManifestJson != null)
            const PopupMenuItem(value: 'candidate', child: Text('查看候选版本')),
          if (row.updateUrl != null && row.enabled) ...[
            const PopupMenuItem(value: 'check', child: Text('检查更新')),
            PopupMenuItem(
              value: 'auto',
              child: Text(row.autoUpdate ? '关闭自动更新' : '开启自动更新'),
            ),
            const PopupMenuItem(value: 'unbind', child: Text('解绑链接')),
          ] else if (row.updateUrl == null)
            const PopupMenuItem(value: 'bind', child: Text('绑定更新链接')),
          if (row.previousManifestJson != null)
            const PopupMenuItem(value: 'rollback', child: Text('回滚')),
          if (manifest.usesWebView)
            const PopupMenuItem(value: 'clearSite', child: Text('清除站点数据')),
          const PopupMenuItem(value: 'uninstall', child: Text('卸载')),
        ],
      ),
    );
  }
}

Future<void> _pluginAction(
  BuildContext context,
  WidgetRef ref,
  PluginRow p,
  String action,
) async {
  final registry = ref.read(pluginRegistryProvider);
  final manifest = PluginRegistry.manifestOf(p);
  try {
    switch (action) {
      case 'create':
        await _panel<bool>(context, _PluginParameters(manifest: manifest));
        return;
      case 'details':
        final related = await registry.related(p.id);
        if (!context.mounted) return;
        await _panel<void>(
          context,
          _PanelBody(
            manifest.name,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('v${manifest.version}'),
                if (p.updateUrl != null)
                  Text(PluginRegistry.displayUrl(Uri.parse(p.updateUrl!))),
                const SizedBox(height: 12),
                const Text('访问来源'),
                ...manifest.origins.map((s) => Text(s)),
                if (manifest.usesWebView) const Text('WebView · 动态网页'),
                if (p.lastError != null) Text(p.lastError!),
                const SizedBox(height: 12),
                const Text('关联订阅'),
                ...related.map(
                  (f) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(f.title),
                    trailing: _SourceMenu(row: f),
                  ),
                ),
                if (related.isEmpty) const Text('暂无关联订阅'),
              ],
            ),
          ),
        );
        return;
      case 'enable':
        if (p.candidateManifestJson != null) {
          await _pluginAction(context, ref, p, 'candidate');
          return;
        }
        if (await _showInstallConfirmation(context, manifest) != null &&
            context.mounted) {
          await registry.enable(p);
        }
        return;
      case 'candidate':
        if (p.candidateManifestJson == null) return;
        final next = PluginManifest.parse(p.candidateManifestJson!);
        if (await _showInstallConfirmation(
                  context,
                  next,
                  previous: manifest,
                  candidateUrl: p.candidateUpdateUrl,
                ) !=
                null &&
            context.mounted) {
          await registry.approveCandidate(p);
        }
        return;
      case 'check':
        final result = await registry.check(p.id);
        if (!context.mounted) return;
        if (result == PluginUpdateResult.requiresApproval) {
          final pending = await registry.plugin(p.id);
          if (pending != null && context.mounted) {
            await _pluginAction(context, ref, pending, 'candidate');
          }
        } else {
          showAppToast(
            result == PluginUpdateResult.updated
                ? '已更新'
                : result == PluginUpdateResult.blocked
                ? '当前版本暂停自动安装'
                : '没有新版',
            context: context,
          );
        }
        return;
      case 'auto':
        await registry.setAutomatic(p.id, !p.autoUpdate);
        return;
      case 'unbind':
        await registry.unbind(p.id);
        return;
      case 'bind':
        final url = await _textEntry(context, '绑定链接', 'HTTPS .json 直链');
        if (url == null || !context.mounted) return;
        final doc = await registry.download(url);
        final next = PluginManifest.parse(doc.body);
        if (next.id != p.id) throw const FormatException('插件 ID 不一致');
        if (!context.mounted) return;
        final approve = await _showInstallConfirmation(
          context,
          next,
          document: doc,
          previous: manifest,
        );
        if (approve != null) {
          await registry.install(
            next,
            sourceType: 'link',
            updateUrl: doc.requestedUrl,
            autoUpdate: approve.autoUpdate,
            shareUpdateUrl: approve.shareUpdateUrl,
            etag: doc.response.etag,
            lastModified: doc.response.lastModified,
          );
        }
        return;
      case 'rollback':
        if (await _confirm(
          context,
          '回滚？',
          '保留现有文章、已读、收藏和订阅参数；暂停此版本自动安装。',
          '回滚',
        )) {
          await registry.rollback(p.id);
        }
        return;
      case 'clearSite':
        if (await _confirm(context, '清除站点数据？', '该插件的所有订阅将退出登录。', '清除')) {
          await pluginBrowser.clear(p.id);
        }
        return;
      case 'uninstall':
        final rows = await registry.related(p.id);
        if (!context.mounted) return;
        if (await _confirm(
          context,
          '卸载「${manifest.name}」？',
          '保留 ${rows.length} 个订阅和文章历史；重装后恢复。',
          '卸载',
        )) {
          if (manifest.usesWebView) await pluginBrowser.clear(p.id);
          await registry.uninstall(p.id);
        }
        return;
    }
  } catch (e) {
    if (context.mounted) showAppToast(_message(e), context: context);
  }
}

class _ImportPanel extends ConsumerWidget {
  const _ImportPanel();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _PanelBody(
    '导入',
    child: Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.description_outlined),
          title: const Text('OPML'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _panel<void>(context, const _OpmlPanel()),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.extension_outlined),
          title: const Text('插件仓库'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _panel<void>(context, const _RepositoryPreview()),
        ),
      ],
    ),
  );
}

class _OpmlPanel extends ConsumerStatefulWidget {
  const _OpmlPanel();
  @override
  ConsumerState<_OpmlPanel> createState() => _OpmlPanelState();
}

class _OpmlPanelState extends ConsumerState<_OpmlPanel> {
  final _xml = TextEditingController();
  Set<String>? _scenes;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _xml.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(sceneScopeProvider).value;
    final scenes = scope?.scenes ?? const <SceneRow>[];
    if (scope != null) _scenes ??= _initialScenes(scenes, scope.id);
    return _PanelBody(
      '导入 OPML',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _xml,
            maxLines: 7,
            enabled: !_busy,
            decoration: const InputDecoration(hintText: '粘贴 OPML 文本'),
          ),
          _SceneChoices(
            scenes: scenes,
            selected: _scenes ?? {},
            changed: (s) => setState(() => _scenes = s),
          ),
          _ErrorLine(_error),
          const SizedBox(height: 10),
          _Action(
            _busy ? '导入中…' : '导入',
            _busy || scope == null
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      final outlines = Opml.parse(_xml.text);
                      if (outlines.isEmpty) {
                        throw const FormatException('没有可导入的订阅源');
                      }
                      var success = 0;
                      final repo = _repo(ref);
                      for (final item in outlines) {
                        try {
                          await repo.addStandardFeed(
                            item.xmlUrl,
                            sceneIds: _scenes!,
                          );
                          success++;
                        } catch (_) {}
                      }
                      if (!mounted || !context.mounted) return;
                      if (success == 0) throw const FormatException('未能导入订阅');
                      showAppToast(
                        '已导入 $success / ${outlines.length} 个源',
                        context: context,
                      );
                      Navigator.pop(context);
                    } catch (e) {
                      if (mounted) setState(() => _error = _message(e));
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}

class _RepositoryPreview extends ConsumerStatefulWidget {
  const _RepositoryPreview({this.initialUrl, this.document});
  final String? initialUrl;
  final SourceDocument? document;
  @override
  ConsumerState<_RepositoryPreview> createState() => _RepositoryPreviewState();
}

class _RepositoryPreviewState extends ConsumerState<_RepositoryPreview> {
  late final _url = TextEditingController(text: widget.initialUrl ?? '');
  PluginRepositoryIndex? _index;
  bool _busy = false, _saved = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.document != null) {
      try {
        _index = PluginRepositoryIndex.parse(
          widget.document!.body,
          widget.document!.response.finalUrl,
        );
      } catch (e) {
        _error = _message(e);
      }
    }
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final registry = ref.read(pluginRegistryProvider);
      final document = widget.document;
      final index =
          !_saved &&
              document != null &&
              _url.text.trim() == document.requestedUrl.toString()
          ? await registry.saveDownloadedIndex(document)
          : await registry.refreshIndex(_url.text);
      if (mounted) {
        setState(() {
          _index = index;
          _saved = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _PanelBody(
    '插件仓库',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _url,
          enabled: !_busy && !_saved,
          decoration: const InputDecoration(hintText: 'https://…/index.json'),
        ),
        const SizedBox(height: 12),
        _Action(
          _busy
              ? '读取中…'
              : _saved
              ? '刷新目录'
              : '订阅目录',
          _busy ? null : _load,
        ),
        _ErrorLine(_error),
        if (_index != null) ...[
          const SizedBox(height: 18),
          Text(_index!.name, style: Theme.of(context).textTheme.titleMedium),
          for (final p in _index!.plugins)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.name),
              subtitle: Text(p.url.host),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _saved ? () => _installIndexEntry(context, ref, p) : null,
            ),
        ],
      ],
    ),
  );
}

Future<void> _installIndexEntry(
  BuildContext context,
  WidgetRef ref,
  PluginIndexEntry entry,
) async {
  final registry = ref.read(pluginRegistryProvider);
  try {
    final document = await registry.download(entry.url.toString());
    final manifest = PluginManifest.parse(document.body);
    if (manifest.id != entry.id) throw const FormatException('目录条目与插件 ID 不一致');
    if (!context.mounted) return;
    final approved = await _showInstallConfirmation(
      context,
      manifest,
      document: document,
    );
    if (approved == null || !context.mounted) return;
    await registry.install(
      manifest,
      sourceType: 'link',
      updateUrl: document.requestedUrl,
      autoUpdate: approved.autoUpdate,
      shareUpdateUrl: approved.shareUpdateUrl,
      etag: document.response.etag,
      lastModified: document.response.lastModified,
    );
    if (context.mounted) {
      await _panel<bool>(context, _PluginParameters(manifest: manifest));
    }
  } catch (e) {
    if (context.mounted) showAppToast(_message(e), context: context);
  }
}

class _IndexTile extends ConsumerWidget {
  const _IndexTile({required this.row});
  final PluginIndexRow row;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = PluginRegistry.parseIndex(row);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.folder_outlined),
      title: Text(index.name),
      subtitle: Text(
        '${Uri.parse(row.url).host} · ${index.plugins.length} 个插件${row.lastError == null ? '' : ' · 更新失败'}',
      ),
      onTap: () => _panel<void>(
        context,
        _PanelBody(
          index.name,
          child: Column(
            children: [
              for (final p in index.plugins)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text(p.url.host),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _installIndexEntry(context, ref, p),
                ),
            ],
          ),
        ),
      ),
      trailing: PopupMenuButton<String>(
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'refresh', child: Text('刷新目录')),
          PopupMenuItem(value: 'remove', child: Text('移除仓库')),
        ],
        onSelected: (v) async {
          try {
            final registry = ref.read(pluginRegistryProvider);
            if (v == 'refresh') {
              await registry.refreshIndex(row.url);
            } else if (await _confirm(
              context,
              '移除仓库？',
              '已安装插件和订阅不受影响。',
              '移除',
            )) {
              await registry.removeIndex(row.url);
            }
          } catch (e) {
            if (context.mounted) showAppToast(_message(e), context: context);
          }
        },
      ),
    );
  }
}

final sourceRowProvider = StreamProvider.autoDispose.family<FeedRow?, String>((
  ref,
  id,
) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.feeds,
  )..where((f) => f.id.equals(id))).watchSingleOrNull();
});
final pluginRowProvider = StreamProvider.autoDispose.family<PluginRow?, String>(
  (ref, id) {
    final db = ref.watch(databaseProvider);
    return (db.select(
      db.plugins,
    )..where((p) => p.id.equals(id))).watchSingleOrNull();
  },
);

/// Details can remain mounted in separate desktop panes.
final Map<String, int> _activeDetails = {};
void retainSourceArticle(String id) {
  _activeDetails.update(id, (n) => n + 1, ifAbsent: () => 1);
}

void releaseSourceArticle(String id) {
  final count = (_activeDetails[id] ?? 1) - 1;
  if (count <= 0) {
    _activeDetails.remove(id);
  } else {
    _activeDetails[id] = count;
  }
}

Set<String> get activeSourceArticleIds => _activeDetails.keys.toSet();

Future<void> showStorageManager(BuildContext context, WidgetRef ref) async {
  await _panel<void>(context, const _StoragePanel());
}

class _StoragePanel extends ConsumerStatefulWidget {
  const _StoragePanel();
  @override
  ConsumerState<_StoragePanel> createState() => _StoragePanelState();
}

class _StoragePanelState extends ConsumerState<_StoragePanel> {
  int? _body, _media;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    try {
      final body = await _repo(
        ref,
      ).detailCacheBytes(excludeArticleIds: activeSourceArticleIds);
      final media = await CacheService.instance.measureBytes();
      if (mounted) {
        setState(() {
          _body = body;
          _media = media;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  Future<void> _clear(bool body) async {
    if (_busy) return;
    if (!await _confirm(
          context,
          body ? '清除正文缓存？' : '清除媒体缓存？',
          body
              ? '清理后离线不可读，原站内容可能已下架。订阅、文章、已读与收藏不会删除。'
              : '只清理可重建的旧图片缓存；保留下载、最近使用与正在播放的媒体。',
          '清理',
        ) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final released = body
          ? await _repo(
              ref,
            ).clearDetailCache(excludeArticleIds: activeSourceArticleIds)
          : await CacheService.instance.clearMediaCache();
      if (mounted) {
        showAppToast(
          body
              ? '已清理 ${DownloadService.formatBytes(released)} 正文缓存（数据库空间可复用）'
              : '已释放 ${DownloadService.formatBytes(released)}',
          context: context,
        );
      }
      if (mounted) await _measure();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _PanelBody(
    '存储管理',
    child: Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.article_outlined),
          title: const Text('可清理的正文'),
          subtitle: Text(
            _body == null ? '计算中…' : DownloadService.formatBytes(_body!),
          ),
          trailing: TextButton(
            onPressed: _busy || (_body ?? 0) == 0 ? null : () => _clear(true),
            child: const Text('清理'),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.image_outlined),
          title: const Text('可清理的媒体缓存'),
          subtitle: Text(
            _media == null ? '计算中…' : DownloadService.formatBytes(_media!),
          ),
          trailing: TextButton(
            onPressed: _busy || (_media ?? 0) == 0 ? null : () => _clear(false),
            child: const Text('清理'),
          ),
        ),
        _ErrorLine(_error),
      ],
    ),
  );
}

class LoadSourceHistory extends ConsumerStatefulWidget {
  const LoadSourceHistory({super.key, required this.feedId});
  final String feedId;
  @override
  ConsumerState<LoadSourceHistory> createState() => _LoadSourceHistoryState();
}

class _LoadSourceHistoryState extends ConsumerState<LoadSourceHistory> {
  bool _loading = false;
  String? _error;
  @override
  Widget build(BuildContext context) {
    final source = ref.watch(sourceRowProvider(widget.feedId)).value;
    if (source?.pluginId == null) return const SizedBox.shrink();
    final plugin = ref.watch(pluginRowProvider(source!.pluginId!)).value;
    if (plugin == null ||
        !plugin.enabled ||
        !PluginRegistry.manifestOf(plugin).hasPagination) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(
        children: [
          _ErrorLine(_error),
          if (source.historyExhausted)
            const Text('没有更多历史文章')
          else
            TextButton(
              onPressed: _loading
                  ? null
                  : () async {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      try {
                        await _repo(ref).loadMoreHistory(source.id);
                      } catch (e) {
                        if (mounted) setState(() => _error = _message(e));
                      } finally {
                        if (mounted) setState(() => _loading = false);
                      }
                    },
              child: Text(_loading ? '加载中…' : '加载更多历史文章'),
            ),
        ],
      ),
    );
  }
}

Future<void> loadSourceDetail(WidgetRef ref, String articleId) async {
  final repo = ref.read(feedRepositoryProvider);
  if (repo is DriftFeedRepository) await repo.loadDetail(articleId);
}

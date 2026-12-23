import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../data/models/models.dart';
import '../../data/repositories/scene_repository.dart';
import '../../desktop/desk_state.dart';
import '../../providers/feed_providers.dart';
import '../../providers/scene_providers.dart';
import '../../widgets/pressable.dart';

const _createAction = ':create';
const _manageAction = ':manage';

String sceneName(SceneScope scope) => scope.id == allSceneId
    ? '全部'
    : scope.id == unclassifiedSceneId
    ? '未分类'
    : scope.scenes.where((s) => s.id == scope.id).firstOrNull?.name ?? '场景';

Color _panelColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.inkElevated
    : AppColors.paper;

/// The same selector lives beside the homepage title on both platforms.
/// Desktop anchors to the trigger; Android opens a compact bottom panel.
class ScenePicker extends ConsumerWidget {
  const ScenePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sceneScopeProvider);
    final scope = state.isLoading ? null : state.value;
    if (scope == null) return const SizedBox.shrink();
    final desktop = DeskScope.maybeOf(context) != null;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            sceneName(scope),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.expand_more_rounded, size: 16),
      ],
    );
    Future<void> action(String? id) async {
      if (id == null || !context.mounted) return;
      if (id == _createAction) {
        await showCreateScene(context, ref);
      } else if (id == _manageAction) {
        await showSceneManager(context, ref);
      } else {
        try {
          await ref.read(sceneRepositoryProvider).select(id);
        } catch (e) {
          if (context.mounted) showAppToast('无法切换场景：$e', context: context);
        }
      }
    }

    final choices = _choices(scope);
    if (desktop) {
      return PopupMenuButton<String>(
        tooltip: '切换场景',
        padding: EdgeInsets.zero,
        color: _panelColor(context),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 6,
        position: PopupMenuPosition.under,
        onSelected: action,
        itemBuilder: (_) => [
          for (final choice in choices)
            PopupMenuItem(
              value: choice.id,
              child: _ChoiceRow(choice: choice, current: scope.id),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: label,
        ),
      );
    }
    return Pressable(
      scale: 0.98,
      onTap: () async {
        final id = await showModalBottomSheet<String>(
          context: context,
          backgroundColor: _panelColor(context),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          builder: (sheetContext) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    '场景',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  for (final choice in choices)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: _ChoiceRow(choice: choice, current: scope.id),
                      onTap: () => Navigator.pop(sheetContext, choice.id),
                    ),
                ],
              ),
            ),
          ),
        );
        await action(id);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: label,
      ),
    );
  }
}

typedef _SceneChoice = ({String id, String name, IconData? icon});

List<_SceneChoice> _choices(SceneScope scope) => [
  if (scope.scenes.isEmpty) (id: allSceneId, name: '全部', icon: null),
  for (final s in scope.scenes) (id: s.id, name: s.name, icon: null),
  if (scope.scenes.isNotEmpty && scope.unclassifiedCount > 0)
    (id: unclassifiedSceneId, name: '未分类', icon: null),
  (id: _createAction, name: '新建场景', icon: Icons.add_rounded),
  (id: _manageAction, name: '管理场景', icon: Icons.tune_rounded),
];

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.choice, required this.current});
  final _SceneChoice choice;
  final String current;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (choice.icon != null) ...[
        Icon(choice.icon, size: 18),
        const SizedBox(width: 10),
      ],
      Expanded(child: Text(choice.name, overflow: TextOverflow.ellipsis)),
      if (choice.id == current) const Icon(Icons.check_rounded, size: 18),
    ],
  );
}

Future<T?> _showPanel<T>(BuildContext context, Widget child) {
  if (DeskScope.maybeOf(context) != null ||
      MediaQuery.sizeOf(context).width >= 700) {
    return showDialog<T>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: _panelColor(context),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
          child: child,
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _panelColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .82,
          ),
          child: child,
        ),
      ),
    ),
  );
}

Future<void> showCreateScene(BuildContext context, WidgetRef ref) async {
  final repo = ref.read(sceneRepositoryProvider);
  final result = await _showPanel<_SceneEditResult>(
    context,
    const _SceneEditPanel(title: '新建场景'),
  );
  if (result == null || !context.mounted) return;
  try {
    final id = await repo.create(result.name, result.members);
    await repo.select(id);
  } catch (e) {
    if (context.mounted) showAppToast('无法新建场景：$e', context: context);
  }
}

Future<void> showSceneManager(BuildContext context, WidgetRef ref) async {
  await _showPanel<void>(context, const _SceneManager());
}

Future<void> showSceneMembers(
  BuildContext context,
  WidgetRef ref,
  String sceneId,
) async {
  final repo = ref.read(sceneRepositoryProvider);
  try {
    final scope = ref.read(sceneScopeProvider).value;
    final scene = scope?.scenes.where((s) => s.id == sceneId).firstOrNull;
    if (scene == null) return;
    final members = await repo.members(sceneId);
    if (!context.mounted) return;
    final result = await _showPanel<_SceneEditResult>(
      context,
      _SceneEditPanel(
        title: '选择订阅源',
        name: scene.name,
        members: members,
        editName: false,
      ),
    );
    if (result == null || !context.mounted) return;
    await repo.setMembers(sceneId, result.members);
  } catch (e) {
    if (context.mounted) showAppToast('无法修改场景：$e', context: context);
  }
}

class _SceneManager extends ConsumerWidget {
  const _SceneManager();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scopeAsync = ref.watch(sceneScopeProvider);
    final scope = scopeAsync.value;
    final scenes = scope?.scenes ?? [];
    final repo = ref.read(sceneRepositoryProvider);
    Future<void> execute(Future<void> Function() fn) async {
      try {
        await fn();
      } catch (e) {
        if (context.mounted) showAppToast('无法修改场景：$e', context: context);
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '场景管理',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_rounded),
                tooltip: '新建场景',
                onPressed: () => showCreateScene(context, ref),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (scopeAsync.isLoading && scope == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (scopeAsync.hasError)
            const Text('无法载入场景')
          else if (scenes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: TextButton.icon(
                  onPressed: () => showCreateScene(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('新建场景'),
                ),
              ),
            )
          else
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: scenes.length,
                onReorderItem: (old, next) {
                  final ids = scenes.map((s) => s.id).toList();
                  ids.insert(next, ids.removeAt(old));
                  execute(() => repo.reorder(ids));
                },
                itemBuilder: (_, index) {
                  final scene = scenes[index];
                  return ListTile(
                    key: ValueKey(scene.id),
                    contentPadding: EdgeInsets.zero,
                    leading: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_indicator_rounded, size: 20),
                    ),
                    title: Text(
                      scene.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => showSceneMembers(context, ref, scene.id),
                    trailing: PopupMenuButton<String>(
                      tooltip: '场景操作',
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      color: _panelColor(context),
                      surfaceTintColor: Colors.transparent,
                      onSelected: (action) async {
                        switch (action) {
                          case 'members':
                            await showSceneMembers(context, ref, scene.id);
                          case 'rename':
                            final result = await _showPanel<_SceneEditResult>(
                              context,
                              _SceneEditPanel(
                                title: '改名',
                                name: scene.name,
                                showMembers: false,
                              ),
                            );
                            if (result != null) {
                              await execute(
                                () => repo.rename(scene.id, result.name),
                              );
                            }
                          case 'delete':
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                title: Text('删除「${scene.name}」？'),
                                content: const Text('仅移除场景，不会删除订阅源或文章。'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('取消'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await execute(() => repo.delete(scene.id));
                            }
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'members', child: Text('订阅源')),
                        PopupMenuItem(value: 'rename', child: Text('改名')),
                        PopupMenuItem(value: 'delete', child: Text('删除场景')),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

typedef _SceneEditResult = ({String name, Set<String> members});

class _SceneEditPanel extends ConsumerStatefulWidget {
  const _SceneEditPanel({
    required this.title,
    this.name = '',
    this.members = const {},
    this.editName = true,
    this.showMembers = true,
  });
  final String title;
  final String name;
  final Set<String> members;
  final bool editName;
  final bool showMembers;
  @override
  ConsumerState<_SceneEditPanel> createState() => _SceneEditPanelState();
}

class _SceneEditPanelState extends ConsumerState<_SceneEditPanel> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );
  late final Set<String> _members = {...widget.members};
  String _search = '';
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncFeeds = widget.showMembers ? ref.watch(feedsProvider) : null;
    final feeds = asyncFeeds?.value ?? const <FeedSource>[];
    final shown = feeds
        .where(
          (f) => '${f.name} ${f.domain}'.toLowerCase().contains(
            _search.trim().toLowerCase(),
          ),
        )
        .toList();
    final selected = feeds.where((f) => _members.contains(f.id)).length;
    final valid =
        _name.text.trim().isNotEmpty &&
        (!widget.showMembers || asyncFeeds?.hasValue == true);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (widget.editName)
            TextField(
              controller: _name,
              autofocus: !widget.showMembers,
              maxLength: 80,
              onChanged: (_) => setState(() {}),
              decoration: _fieldDecoration(
                context,
                '场景名称',
              ).copyWith(counterText: ''),
            ),
          if (widget.showMembers) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '订阅源 · $selected/${feeds.length}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  onPressed: feeds.isEmpty
                      ? null
                      : () => setState(() {
                          if (_members.containsAll(shown.map((f) => f.id))) {
                            _members.removeAll(shown.map((f) => f.id));
                          } else {
                            _members.addAll(shown.map((f) => f.id));
                          }
                        }),
                  child: Text(
                    shown.isNotEmpty &&
                            _members.containsAll(shown.map((f) => f.id))
                        ? '取消全选'
                        : '全选',
                  ),
                ),
              ],
            ),
            TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: _fieldDecoration(context, '搜索订阅源').copyWith(
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (asyncFeeds?.isLoading == true &&
                      asyncFeeds?.hasValue != true)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (shown.isEmpty && asyncFeeds?.hasValue == true)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(feeds.isEmpty ? '尚无订阅源' : '没有匹配的订阅源'),
                      ),
                    ),
                  for (final f in shown)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        f.domain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: _members.contains(f.id),
                      onChanged: (v) => setState(
                        () => v == true
                            ? _members.add(f.id)
                            : _members.remove(f.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: valid
                    ? () => Navigator.pop(context, (
                        name: _name.text.trim(),
                        members: {..._members},
                      ))
                    : null,
                child: Text(widget.name.isEmpty ? '创建' : '保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

InputDecoration _fieldDecoration(BuildContext context, String hint) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: dark ? AppColors.inkCard : AppColors.wash,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
  );
}

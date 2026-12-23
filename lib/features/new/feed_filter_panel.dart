import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../data/models/models.dart';
import '../../desktop/desk_state.dart';
import '../../providers/article_providers.dart';
import '../../providers/scene_providers.dart';
import '../../widgets/pressable.dart';

Future<void> showFeedFilterPanel(BuildContext context, WidgetRef ref) async {
  final scopeValue = ref.read(sceneScopeProvider);
  final scope = scopeValue.isLoading ? null : scopeValue.value;
  if (scope == null) return;
  final repo = ref.read(sceneRepositoryProvider);
  final initial = ref.read(feedFilterProvider);
  final feeds = ref.read(sceneFeedsProvider).value ?? const <FeedSource>[];
  final panel = _FeedFilterPanel(initial: initial, feeds: feeds);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surface = isDark ? AppColors.inkElevated : AppColors.paper;
  final result = DeskScope.maybeOf(context) != null
      ? await showDialog<FeedFilter>(
          context: context,
          builder: (_) => Dialog(
            backgroundColor: surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440, maxHeight: 620),
              child: panel,
            ),
          ),
        )
      : await showModalBottomSheet<FeedFilter>(
          context: context,
          isScrollControlled: true,
          backgroundColor: surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * .82,
                ),
                child: panel,
              ),
            ),
          ),
        );
  if (result == null) return;
  try {
    await repo.savePreferences(scope.id, {'filter': result.toJson()});
  } catch (e) {
    if (context.mounted) showAppToast('无法保存筛选：$e', context: context);
  }
}

class FeedFilterButton extends StatelessWidget {
  const FeedFilterButton({super.key, required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? AppColors.white : AppColors.black;
    return Semantics(
      button: true,
      label: count > 0 ? '筛选，$count 项' : '筛选',
      child: Pressable(
        scale: .97,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune_rounded, size: 20, color: color),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedFilterPanel extends StatefulWidget {
  const _FeedFilterPanel({required this.initial, required this.feeds});
  final FeedFilter initial;
  final List<FeedSource> feeds;
  @override
  State<_FeedFilterPanel> createState() => _FeedFilterPanelState();
}

class _FeedFilterPanelState extends State<_FeedFilterPanel> {
  late FeedFilter _filter = widget.initial;
  bool _showSources = false;
  String _query = '';

  void _set(FeedFilter next) => setState(() => _filter = next);

  Widget _group<T>({
    required String title,
    required Map<T, String> options,
    required bool Function(T) selected,
    required void Function(T) toggle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in options.entries)
              _FilterOption(
                label: e.value,
                selected: selected(e.key),
                onTap: () => toggle(e.key),
              ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Set<T> _toggle<T>(Set<T> old, T value) =>
      old.contains(value) ? ({...old}..remove(value)) : {...old, value};

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final subdued = dark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final visible = widget.feeds
        .where(
          (f) => '${f.name} ${f.domain}'.toLowerCase().contains(
            _query.trim().toLowerCase(),
          ),
        )
        .toList();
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
                  '筛选',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
                tooltip: '关闭',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('全部要看'),
                  subtitle: Text(
                    '清除当前范围内的筛选',
                    style: TextStyle(color: subdued),
                  ),
                  trailing: _filter.isDefault
                      ? const Icon(Icons.check_rounded, size: 18)
                      : null,
                  onTap: () => _set(const FeedFilter()),
                ),
                const SizedBox(height: 12),
                _group<FeedTimeRange>(
                  title: '时间',
                  options: const {
                    FeedTimeRange.all: '不限',
                    FeedTimeRange.today: '今天',
                    FeedTimeRange.last7Days: '近 7 天',
                    FeedTimeRange.last30Days: '近 30 天',
                  },
                  selected: (v) => _filter.timeRange == v,
                  toggle: (v) => _set(_filter.copyWith(timeRange: v)),
                ),
                _group<FeedReadRange>(
                  title: '阅读',
                  options: const {
                    FeedReadRange.all: '不限',
                    FeedReadRange.unread: '未读',
                    FeedReadRange.read: '已读',
                  },
                  selected: (v) => _filter.readRange == v,
                  toggle: (v) => _set(_filter.copyWith(readRange: v)),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('仅收藏'),
                  value: _filter.onlyBookmarked,
                  onChanged: (v) =>
                      _set(_filter.copyWith(onlyBookmarked: v ?? false)),
                ),
                const SizedBox(height: 16),
                _group<ArticleMediaType>(
                  title: '内容',
                  options: const {
                    ArticleMediaType.blog: '图文',
                    ArticleMediaType.audio: '音频',
                    ArticleMediaType.video: '视频',
                  },
                  selected: _filter.mediaTypes.contains,
                  toggle: (v) => _set(
                    _filter.copyWith(
                      mediaTypes: _toggle(_filter.mediaTypes, v),
                    ),
                  ),
                ),
                _group<String>(
                  title: '来源类型',
                  options: const {'standard': '标准订阅', 'plugin': '插件'},
                  selected: _filter.sourceKinds.contains,
                  toggle: (v) => _set(
                    _filter.copyWith(
                      sourceKinds: _toggle(_filter.sourceKinds, v),
                    ),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('指定订阅源'),
                  subtitle: _filter.restrictFeedIds
                      ? Text('已选择 ${_filter.feedIds.length} 个')
                      : null,
                  trailing: Icon(
                    _showSources
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onTap: () => setState(() => _showSources = !_showSources),
                ),
                if (_showSources) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('仅显示所选源'),
                    value: _filter.restrictFeedIds,
                    onChanged: (v) => _set(
                      _filter.copyWith(
                        restrictFeedIds: v == true,
                        feedIds: v == true
                            ? widget.feeds.map((f) => f.id).toSet()
                            : const {},
                      ),
                    ),
                  ),
                  if (_filter.restrictFeedIds) ...[
                    TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: '搜索订阅源',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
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
                      ),
                    ),
                    for (final f in visible)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        value: _filter.feedIds.contains(f.id),
                        onChanged: (v) => _set(
                          _filter.copyWith(
                            restrictFeedIds: true,
                            feedIds: _toggle(_filter.feedIds, f.id),
                          ),
                        ),
                      ),
                    if (visible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(child: Text('没有匹配的订阅源')),
                      ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(context, _filter),
              child: const Text('完成'),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterOption extends StatelessWidget {
  const _FilterOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? AppColors.white : AppColors.black;
    final bg = dark ? AppColors.inkCard : AppColors.wash;
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        scale: .96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? fg : bg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? (dark ? AppColors.black : AppColors.white) : fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

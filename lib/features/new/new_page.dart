import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../core/utils/html_entities.dart';
import '../../core/utils/monogram.dart';
import '../../data/models/models.dart';
import '../../data/repositories/scene_repository.dart';
import '../../desktop/desk_state.dart';
import '../../providers/article_providers.dart';
import '../../providers/feed_providers.dart';
import '../../providers/scene_providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shell_providers.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/pressable.dart';
import '../sources/scene_panels.dart';
import '../sources/source_panels.dart';
import 'feed_card.dart';
import 'feed_filter_panel.dart';

/// A hidden homepage must not hold a scene timeline subscription.
class NewPage extends ConsumerWidget {
  const NewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(tabIndexProvider) != 0) return const SizedBox.shrink();
    final value = ref.watch(sceneScopeProvider);
    if (value.isLoading || value.value == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + 10,
              20,
              12,
            ),
            child: Text(
              'New',
              style: Theme.of(
                context,
              ).textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Center(
              child: value.hasError ? const Text('无法载入场景') : const Text('加载中…'),
            ),
          ),
        ],
      );
    }
    final scope = value.requireValue;
    return _SceneTimeline(key: ValueKey(scope.id), scope: scope);
  }
}

class _SceneTimeline extends ConsumerStatefulWidget {
  const _SceneTimeline({super.key, required this.scope});
  final SceneScope scope;
  @override
  ConsumerState<_SceneTimeline> createState() => _SceneTimelineState();
}

class _SceneTimelineState extends ConsumerState<_SceneTimeline> {
  late final ScrollController _scroll;

  double _saved = 0;
  bool _restored = false;
  bool _restoreScheduled = false;
  List<Article> _visibleArticles = const [];
  FeedFilter? _visibleFilter;

  @override
  void initState() {
    super.initState();
    final offset = widget.scope.preferences['scrollOffset'];
    _saved = offset is num && offset.isFinite && offset >= 0
        ? offset.toDouble()
        : 0;
    _scroll = ScrollController(keepScrollOffset: false);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _restore() {
    if (_restored || _restoreScheduled) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (!mounted || !_scroll.hasClients || _restored) return;
      _restored = true;
      _scroll.jumpTo(
        _saved.clamp(0.0, _scroll.position.maxScrollExtent).toDouble(),
      );
    });
  }

  bool _handleScroll(ScrollNotification n, int articleCount) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || !_restored) {
      return false;
    }
    final limit = ref.read(timelineLimitProvider);
    if (n.metrics.extentAfter < 640 &&
        articleCount >= limit &&
        n is ScrollEndNotification) {
      ref.read(timelineLimitProvider.notifier).loadMore();
    }
    if (n is ScrollEndNotification) {
      final y = n.metrics.pixels.clamp(0.0, double.infinity).toDouble();
      if ((y - _saved).abs() < 2) return false;
      _saved = y;
      final repo = ref.read(sceneRepositoryProvider);
      final id = widget.scope.id;

      unawaited(
        repo.savePreferences(id, {'scrollOffset': y}).catchError((Object _) {}),
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final articlesAsync = ref.watch(filteredArticlesProvider);
    final feedsAsync = ref.watch(sceneFeedsProvider);
    final filter = ref.watch(feedFilterProvider);
    ref.listen(feedFilterProvider, (previous, next) {
      if (previous == null ||
          previous == next ||
          ref.read(sceneScopeProvider).value?.id != scope.id) {
        return;
      }
      _saved = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(sceneScopeProvider).value?.id != scope.id) {
          return;
        }
        ref.read(timelineLimitProvider.notifier).reset();
        if (_scroll.hasClients) _scroll.jumpTo(0);
        final repo = ref.read(sceneRepositoryProvider);
        unawaited(
          repo
              .savePreferences(scope.id, {'scrollOffset': 0})
              .catchError((Object _) {}),
        );
      });
    });
    if (_visibleFilter != filter) {
      _visibleFilter = filter;
      _visibleArticles = const [];
    }
    if (!articlesAsync.isLoading && !articlesAsync.hasError) {
      _visibleArticles = articlesAsync.value ?? const [];
    }
    // Retain only the same scene and filter's visible list during local pagination.
    final permitted = scope.feedIds;
    final articles = articlesAsync.hasError
        ? const <Article>[]
        : (permitted == null
              ? _visibleArticles
              : _visibleArticles
                    .where((a) => permitted.contains(a.source.id))
                    .toList(growable: false));
    final allFetchedFeeds = feedsAsync.isLoading
        ? const <FeedSource>[]
        : feedsAsync.value ?? const <FeedSource>[];
    final feeds = permitted == null
        ? allFetchedFeeds
        : allFetchedFeeds
              .where((f) => permitted.contains(f.id))
              .toList(growable: false);
    final loading =
        feedsAsync.isLoading || (articlesAsync.isLoading && articles.isEmpty);
    if (!loading) _restore();

    Future<void> onRefresh() async {
      try {
        final current = ref.read(sceneScopeProvider);
        if (current.isLoading || current.value?.id != scope.id) return;
        final ids = current.requireValue.feedIds;
        if (ids?.isEmpty == true) return;
        await ref
            .read(feedActionsProvider)
            .refreshAll(
              feedIds: ids,
              wifiOnly: ref.read(settingsProvider).value?.wifiOnly ?? false,
            );
        if (!mounted || ref.read(sceneScopeProvider).value?.id != scope.id) {
          return;
        }
        final pending = await ref.read(feedActionsProvider).countPending(ids);
        if (!context.mounted ||
            ref.read(sceneScopeProvider).value?.id != scope.id) {
          return;
        }
        if (pending > 0) {
          showAppToast(
            '$pending 个订阅需要操作',
            context: context,
            action: SnackBarAction(
              label: '查看',
              onPressed: () {
                if (mounted) showSourceManager(context, ref, pending: true);
              },
            ),
          );
        }
      } catch (e) {
        if (context.mounted) showAppToast('$e', context: context);
      }
    }

    Future<void> clearFilter() async {
      await ref.read(sceneRepositoryProvider).savePreferences(scope.id, {
        'filter': const FeedFilter().toJson(),
        'scrollOffset': 0,
      });
    }

    final desktop = DeskScope.maybeOf(context);
    final wide = desktop != null && !desktop.narrow;
    return RefreshIndicator(
      onRefresh: onRefresh,
      edgeOffset: top + 8,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _handleScroll(n, articles.length),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, top + 10, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'New',
                          style: theme.textTheme.displayMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ScenePicker(),
                          ),
                        ),
                        FeedFilterButton(
                          count: filter.activeCount,
                          onTap: () => showFeedFilterPanel(context, ref),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (!loading && feeds.isEmpty)
                      _EmptySourcesHint(
                        isDark: isDark,
                        onAdd: () => showAddSource(context, ref),
                        onChoose:
                            scope.id != allSceneId &&
                                scope.id != unclassifiedSceneId
                            ? () => showSceneMembers(context, ref, scope.id)
                            : null,
                      )
                    else if (!feedsAsync.isLoading)
                      _SourceStrip(sources: feeds),
                  ],
                ),
              ),
            ),
            if (articles.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: _FeaturedCard(
                    title: articles.first.title,
                    source: articles.first.source,
                    imageUrl: articles.first.imageUrl,
                    isRead: articles.first.isRead,
                    onTap: () =>
                        openArticleRoute(context, ref, articles.first.id),
                  ),
                ),
              )
            else if (loading)
              const _LoadingSliver()
            else if (articlesAsync.hasError || feedsAsync.hasError)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: Text('无法载入信息流')),
                ),
              )
            else if (feeds.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: SizedBox.shrink(),
              )
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
                  child: Column(
                    children: [
                      Text(
                        filter.isDefault ? '还没有文章' : '当前筛选下没有内容',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!filter.isDefault)
                        TextButton(
                          onPressed: clearFilter,
                          child: const Text('清除筛选'),
                        )
                      else
                        TextButton(
                          onPressed: onRefresh,
                          child: const Text('立即刷新'),
                        ),
                    ],
                  ),
                ),
              ),
            if (articles.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 100),
                sliver: SliverMasonryGrid.count(
                  crossAxisCount:
                      wide && MediaQuery.sizeOf(context).width >= 960 ? 3 : 2,
                  mainAxisSpacing: wide ? 16 : 10,
                  crossAxisSpacing: wide ? 16 : 10,
                  childCount: articles.length - 1,
                  itemBuilder: (context, index) {
                    final article = articles[index + 1];
                    return FeedCard(
                      article: article,
                      tintIndex: index,
                      isRead: article.isRead,
                      onTap: () => openArticleRoute(context, ref, article.id),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoadingSliver extends StatelessWidget {
  const _LoadingSliver();

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Center(
        child: Text('加载中…', style: Theme.of(context).textTheme.bodyMedium),
      ),
    ),
  );
}

class _EmptySourcesHint extends StatelessWidget {
  const _EmptySourcesHint({
    required this.isDark,
    required this.onAdd,
    this.onChoose,
  });
  final bool isDark;
  final VoidCallback onAdd;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: isDark ? AppColors.inkCard : AppColors.wash,
    ),
    child: Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 6,
      children: [
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('添加订阅'),
        ),
        if (onChoose != null)
          TextButton(onPressed: onChoose, child: const Text('从已有源选择')),
      ],
    ),
  );
}

class _SourceStrip extends ConsumerWidget {
  const _SourceStrip({required this.sources});
  final List<FeedSource> sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadMap = ref.watch(scopedUnreadCountsProvider).value ?? const {};
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: sources.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final s = sources[index];
          final unread = unreadMap[s.id] ?? 0;
          return Pressable(
            scale: 0.95,
            onTap: () => openSourceRoute(context, ref, s.id),
            child: SizedBox(
              width: 64,
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: unread > 0
                                ? (isDark ? AppColors.white : AppColors.black)
                                : (isDark
                                      ? AppColors.borderDark
                                      : const Color(0xFFDBDBDB)),
                            width: unread > 0 ? 1.6 : 1.2,
                          ),
                        ),
                        child: MonogramAvatar(
                          label: s.name,
                          size: 48,
                          seed: s.id,
                        ),
                      ),
                      if (unread > 0)
                        Positioned(
                          top: -2,
                          right: -4,
                          child: _UnreadBadge(count: unread),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      color: unread > 0
                          ? (isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimaryLight)
                          : (isDark
                                ? AppColors.textTertiaryDark
                                : AppColors.textTertiaryLight),
                      fontWeight: unread > 0
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFE11D48),
        borderRadius: BorderRadius.circular(999),

        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE11D48).withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.title,
    required this.source,
    required this.onTap,
    this.imageUrl,
    this.isRead = false,
  });

  final String title;
  final FeedSource source;
  final String? imageUrl;
  final VoidCallback onTap;
  final bool isRead;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayTitle = decodeHtmlEntities(title);

    return Pressable(
      scale: 0.985,
      onTap: onTap,
      child: Container(
        height: 176,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: AppColors.black,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageUrl != null)
              AnimatedOpacity(
                duration: const Duration(milliseconds: 420),
                opacity: isRead ? 0.34 : 0.55,
                child: AppNetworkImage(
                  url: imageUrl!,
                  fit: BoxFit.cover,
                  source: source,
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.15),
                    Colors.black.withValues(alpha: 0.76),
                  ],
                ),
              ),
            ),
            // Keep Hero card pure black even when read; only step back the ink.
            AnimatedOpacity(
              duration: const Duration(milliseconds: 420),
              opacity: isRead ? 0.62 : 1.0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          source.name.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.72),
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w600,
                            fontSize: 10,
                          ),
                        ),
                        if (isRead) ...[
                          const Spacer(),
                          Icon(
                            Icons.done_all_rounded,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ],
                      ],
                    ),
                    const Spacer(),
                    Text(
                      displayTitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        height: 1.26,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

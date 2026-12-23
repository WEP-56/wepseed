import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../core/utils/html_entities.dart';
import '../../core/utils/monogram.dart';
import '../../core/utils/open_url.dart';
import '../../core/utils/time_labels.dart';
import '../../data/models/models.dart';
import '../../desktop/desk_state.dart';
import '../../desktop/desk_tokens.dart';
import '../../providers/article_providers.dart';
import '../../providers/comment_providers.dart';
import '../../providers/core_providers.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/image_viewer.dart';
import '../../widgets/liquid_glass.dart';
import '../media/media_llm_chat.dart';
import '../media/media_player_widgets.dart';
import 'article_body.dart';
import 'reading_translation.dart';
import '../../providers/translation_provider.dart';
import '../sources/source_panels.dart';
import 'article_toc.dart';
import 'comment_sheet.dart';

class ArticleDetailPage extends ConsumerStatefulWidget {
  const ArticleDetailPage({
    super.key,
    required this.articleId,
    this.openComments = false,
  });

  final String articleId;
  final bool openComments;

  @override
  ConsumerState<ArticleDetailPage> createState() => _ArticleDetailPageState();
}

class _ArticleDetailPageState extends ConsumerState<ArticleDetailPage> {
  static const _dwellThreshold = Duration(seconds: 180);
  static const _hushDelay = Duration(seconds: 7);

  final _scrollController = ScrollController();
  Timer? _dwellTimer;
  Timer? _hushTimer;
  bool _dwellLogged = false;
  bool _commentSheetOpen = false;
  bool _scrolled = false;
  bool _chromeVisible = true;
  double _lastScrollPixels = 0;
  String? _tocArticleId;
  String? _tocHtml;
  ReadingTranslation? _translation;
  bool _pluginReady = false;
  bool _detailLoading = false;
  String? _detailError;

  List<ScrubEntry> _tocEntries = const [];

  void _syncToc(Article article) {
    if (_tocArticleId == article.id && _tocHtml == article.contentHtml) return;
    _tocArticleId = article.id;
    _tocHtml = article.contentHtml;
    _tocEntries = scrubEntriesFromHeadings(
      extractHeadingMeta(article.contentHtml),
    );
  }

  void _armHushTimer() {
    _hushTimer?.cancel();
    if (!_scrolled || !_chromeVisible) return;
    _hushTimer = Timer(_hushDelay, () {
      if (mounted && _scrolled && _chromeVisible && !_commentSheetOpen) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  void _setChromeVisible(bool visible) {
    if (_chromeVisible != visible) {
      setState(() => _chromeVisible = visible);
    }
    if (visible) {
      _armHushTimer();
    } else {
      _hushTimer?.cancel();
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final pixels = notification.metrics.pixels;
    final nextScrolled = pixels > 16;
    if (nextScrolled != _scrolled) {
      setState(() => _scrolled = nextScrolled);
    }

    if (notification is ScrollUpdateNotification) {
      final delta = pixels - _lastScrollPixels;
      _lastScrollPixels = pixels;
      if (pixels < 48) {
        _setChromeVisible(true);
      } else if (delta > 10 && pixels > 96) {
        _setChromeVisible(false);
      } else if (delta < -14) {
        _setChromeVisible(true);
      }
    } else if (notification is ScrollEndNotification) {
      _lastScrollPixels = pixels;
      if (_chromeVisible && _scrolled) _armHushTimer();
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    retainSourceArticle(widget.articleId);
    _dwellTimer = Timer(_dwellThreshold, _tryLogDwell);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(articleActionsProvider).markRead(widget.articleId);
      final article = await ref
          .read(articleRepositoryProvider)
          .get(widget.articleId);
      if (!mounted || article == null) return;
      if (article.source.kind == 'plugin') await _fetchPluginDetail();
      if (!mounted) return;
      if (article.mediaType == ArticleMediaType.blog) {
        ref
            .read(commentControllerProvider)
            .ensureGenerated(widget.articleId, when: CommentTrigger.onBrowse);
        if (widget.openComments) _openComments(widget.articleId);
      } else if (widget.openComments) {
        showMediaLlmChat(context, ref, article);
      }
    });
  }

  @override
  void dispose() {
    _translation?.dispose();
    releaseSourceArticle(widget.articleId);
    _dwellTimer?.cancel();
    _hushTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchPluginDetail() async {
    if (_detailLoading || !mounted) return;
    setState(() {
      _detailLoading = true;
      _detailError = null;
    });
    try {
      await loadSourceDetail(ref, widget.articleId);
      if (mounted) ref.invalidate(articleByIdProvider(widget.articleId));
    } catch (e) {
      if (mounted) setState(() => _detailError = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _detailLoading = false;
          _pluginReady = true;
        });
      }
    }
  }

  Future<void> _tryLogDwell() async {
    if (_dwellLogged || !mounted) return;
    _dwellLogged = true;

    final article = await ref
        .read(articleRepositoryProvider)
        .get(widget.articleId);
    if (article == null || !mounted) return;

    final warm = ref.read(warmEventRepositoryProvider);
    final existing = await warm.watch().first;
    if (!mounted) return;
    final today = DateTime.now();
    final already = existing.any(
      (e) =>
          e.type == MeEventType.dwell &&
          e.articleId == article.id &&
          e.createdAt.year == today.year &&
          e.createdAt.month == today.month &&
          e.createdAt.day == today.day,
    );
    if (already) return;

    await warm.add(
      MeEvent(
        id: 'dwell-${article.id}-${today.millisecondsSinceEpoch}',
        type: MeEventType.dwell,
        createdAt: DateTime.now(),
        title: '在 ${article.source.name} 停了一会儿',
        subtitle: article.title,
        articleId: article.id,
      ),
    );
  }

  Future<void> _openOriginal(Article article) async {
    final url = article.link?.trim().isNotEmpty == true
        ? article.link
        : article.source.siteUrl;
    final ok = await openUrl(url, context: context, title: article.title);
    if (!ok && mounted) {
      showAppToast('没有可打开的原文链接', context: context);
    }
  }

  Future<void> _copyLink(Article article) async {
    final url = article.link?.trim();
    if (url == null || url.isEmpty) {
      if (mounted) showAppToast('没有可复制的链接', context: context);
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) showAppToast('链接已复制', context: context);
  }

  Future<void> _openMediaExternal(Article article) async {
    final ok = await openUrl(
      article.enclosureUrl ?? article.link,
      context: context,
      title: article.title,
    );
    if (!ok && mounted) showAppToast('没有可打开的媒体链接', context: context);
  }

  Future<void> _copyMediaLink(Article article) async {
    final url = article.enclosureUrl?.trim();
    if (url == null || url.isEmpty) {
      if (mounted) showAppToast('没有可复制的媒体链接', context: context);
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) showAppToast('媒体链接已复制', context: context);
  }

  Future<void> _share(Article article) async {
    final link = article.link?.trim();
    final text = link != null && link.isNotEmpty
        ? '${article.title}\n$link'
        : article.title;
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _exportMarkdown(Article article) async {
    final buf = StringBuffer();
    buf.writeln('# ${article.title}');
    buf.writeln();
    buf.writeln(
      '> ${article.source.name} · ${article.publishedAt.toIso8601String()}',
    );
    if (article.link != null && article.link!.isNotEmpty) {
      buf.writeln();
      buf.writeln('[原文](${article.link})');
    }
    buf.writeln();
    buf.writeln(article.body);
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (mounted) showAppToast('Markdown 已复制到剪贴板', context: context);
  }

  Future<void> _openComments(String articleId) async {
    if (DeskScope.maybeOf(context) != null) {
      await openCommentsRoute(context, ref, articleId);
      return;
    }
    if (_commentSheetOpen) return;
    _commentSheetOpen = true;
    try {
      await showCommentSheet(
        context,
        articleId: articleId,
        activity: ref.read(commentActivityProvider.notifier),
      );
    } finally {
      _commentSheetOpen = false;
    }
  }

  /// 有下层栈则 pop；通知冷启/清栈时回壳，避免直接出应用。
  void _leaveDetail(BuildContext context) {
    closeDeskSheetOrPop(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final articleAsync = ref.watch(articleByIdProvider(widget.articleId));
    final article = articleAsync.value;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    if (article == null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _leaveDetail(context);
        },
        child: Scaffold(
          body: Center(
            child: Text(
              articleAsync.isLoading ? '加载中…' : '内容不存在',
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
      );
    }

    final prefs = ref.watch(translationPreferencesProvider).value;
    if (prefs == null ||
        !prefs.enabled ||
        (article.source.kind == 'plugin' &&
            (!_pluginReady || _detailLoading))) {
      _translation?.dispose();
      _translation = null;
    } else if (_translation?.matches(article, prefs) != true) {
      _translation?.dispose();
      _translation = ReadingTranslation(
        article,
        prefs,
        ref.read(translatorProvider),
        () {
          if (mounted) setState(() {});
        },
      );
    }
    final translation = _translation;
    final bookmarked = ref.watch(isBookmarkedProvider(article.id));
    final commentActivity =
        ref.watch(commentActivityProvider)[article.id] ??
        const CommentActivity();
    final commentCount =
        ref.watch(commentsForArticleProvider(article.id)).value?.length ?? 0;
    _syncToc(article);
    final secondaryText = isDark
        ? const Color(0xFFC4C4C4)
        : AppColors.textSecondaryLight;
    final tertiaryText = isDark
        ? const Color(0xFF9A9A9A)
        : AppColors.textTertiaryLight;
    final hasToc = _tocEntries.length >= 2;
    final deskScope = DeskScope.maybeOf(context);
    final isWideDesk = deskScope != null && !deskScope.narrow;
    final paperColor = theme.scaffoldBackgroundColor;
    final hasCover =
        article.mediaType != ArticleMediaType.video && article.hasImage;
    final overCover = hasCover && !_scrolled;
    final displayTitle = decodeHtmlEntities(article.title);
    final displaySummary = decodeHtmlEntities(article.summary);

    void toggleBookmark() {
      HapticFeedback.mediumImpact();
      ref.read(articleActionsProvider).toggleBookmark(article.id);
    }

    void openTalk() {
      HapticFeedback.selectionClick();
      if (article.mediaType == ArticleMediaType.blog) {
        _openComments(article.id);
      } else {
        showMediaLlmChat(context, ref, article);
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _leaveDetail(context);
      },
      child: Scaffold(
        body: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: isWideDesk
                    ? null
                    : () => _setChromeVisible(!_chromeVisible),
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    if (article.mediaType == ArticleMediaType.video &&
                        (article.source.kind != 'plugin' ||
                            article.hasPlayableMedia))
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(12, top + 58, 12, 10),
                          child: DetailMediaPlayer(
                            article: article,
                            onExternalOpen: () => _openMediaExternal(article),
                          ),
                        ),
                      )
                    else if (article.hasImage)
                      _CoverSliver(article: article, paperColor: paperColor)
                    else
                      SliverToBoxAdapter(child: SizedBox(height: top + 60)),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                MonogramAvatar(
                                  label: article.source.name,
                                  size: 28,
                                  seed: article.source.id,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    article.source.name,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  relativeTime(article.publishedAt),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: tertiaryText,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            Text(
                              translation?.display(displayTitle) ??
                                  displayTitle,
                              style: theme.textTheme.displayMedium?.copyWith(
                                fontSize: 26,
                                height: 1.24,
                                letterSpacing: -0.65,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFF5F5F5)
                                    : AppColors.textPrimaryLight,
                              ),
                            ),
                            if (article.showSummaryAsLead) ...[
                              const SizedBox(height: 16),
                              Text(
                                translation?.display(displaySummary) ??
                                    displaySummary,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: secondaryText,
                                  height: 1.65,
                                  fontSize: 15.5,
                                ),
                              ),
                            ],
                            if (article.mediaType == ArticleMediaType.audio &&
                                (article.source.kind != 'plugin' ||
                                    article.hasPlayableMedia)) ...[
                              const SizedBox(height: 20),
                              DetailMediaPlayer(
                                article: article,
                                onExternalOpen: () =>
                                    _openMediaExternal(article),
                              ),
                            ],

                            if (article.tags.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: article.tags
                                    .map(
                                      (t) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? AppColors.inkCard
                                              : AppColors.wash,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          t,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w500,
                                                color: secondaryText,
                                              ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            const SizedBox(height: 24),
                            Divider(
                              height: 0.5,
                              color: isDark
                                  ? AppColors.dividerDark
                                  : AppColors.dividerLight,
                            ),
                            const SizedBox(height: 24),
                            if (article.source.kind == 'plugin' &&
                                article.isMedia &&
                                !article.hasPlayableMedia)
                              TextButton(
                                onPressed: () => _openMediaExternal(article),
                                child: const Text('打开媒体原文'),
                              ),
                            if (_detailLoading)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Text('读取正文…'),
                              ),
                            if (_detailError != null) ...[
                              Text(
                                _detailError!,
                                style: theme.textTheme.bodySmall,
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  onPressed: _fetchPluginDetail,
                                  child: const Text('重试正文'),
                                ),
                              ),
                            ],
                            if (translation?.progress != null ||
                                translation?.error != null)
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      translation!.error ??
                                          translation.progress!,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: translation.progress != null
                                        ? translation.stop
                                        : translation.start,
                                    child: Text(
                                      translation.error == null ? '停止' : '重试',
                                    ),
                                  ),
                                ],
                              ),
                            ArticleBody(
                              translatedHtml: translation?.html,
                              article: article,
                              tocEntries: _tocEntries,
                            ),
                            if (article.link != null &&
                                article.link!.trim().isNotEmpty) ...[
                              const SizedBox(height: 32),
                              _OpenOriginalButton(
                                isDark: isDark,
                                onTap: () => _openOriginal(article),
                              ),
                            ],
                            SizedBox(height: 120 + bottom),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (hasToc)
              EdgeScrubber(
                entries: _tocEntries,
                scrollController: _scrollController,
                hushed: !isWideDesk && !_chromeVisible,
              ),
            // Soft top-edge paper fade when scrolled so prose melts gently under chrome.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 58,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _scrolled ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.48, 1.0],
                        colors: [
                          paperColor,
                          paperColor.withValues(alpha: 0.88),
                          paperColor.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Top bar — pure borderless icons on both Android and Windows;
            // hushes smoothly on mobile when reading; hosts compact sheet
            // actions on wide Windows desk so the bottom stays clear for Dock.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !isWideDesk && !_chromeVisible,
                child: AnimatedSlide(
                  offset: (isWideDesk || _chromeVisible)
                      ? Offset.zero
                      : const Offset(0, -0.35),
                  duration: const Duration(milliseconds: 420),
                  curve: DeskTokens.paperEase,
                  child: AnimatedOpacity(
                    opacity: (isWideDesk || _chromeVisible) ? 1.0 : 0.0,
                    duration: Duration(
                      milliseconds: _chromeVisible ? 260 : 520,
                    ),
                    curve: Curves.easeOut,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(8, top + 6, 8, 0),
                      child: Row(
                        children: [
                          _TopBarIconButton(
                            icon: Icons.arrow_back_ios_new_rounded,
                            iconSize: 19,
                            tooltip: '返回',
                            overCover: overCover,
                            onTap: () => _leaveDetail(context),
                          ),
                          const Spacer(),
                          if (translation != null)
                            _TopBarIconButton(
                              icon: translation.icon,
                              progress: translation.progress != null
                                  ? translation.fraction ?? 0
                                  : null,
                              tooltip: translation.tooltip,
                              overCover: overCover,
                              active: translation.html != null,
                              onTap: translation.cycle,
                            ),
                          if (isWideDesk) ...[
                            _TopBarIconButton(
                              icon: bookmarked
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              tooltip: bookmarked ? '已收藏' : '收藏',
                              overCover: overCover,
                              active: bookmarked,
                              onTap: toggleBookmark,
                            ),
                            const SizedBox(width: 2),
                            _TopBarIconButton(
                              icon: article.mediaType == ArticleMediaType.blog
                                  ? Icons.mode_comment_outlined
                                  : Icons.auto_awesome_rounded,
                              tooltip:
                                  article.mediaType == ArticleMediaType.blog
                                  ? '网友评论'
                                  : '一起聊',
                              overCover: overCover,
                              onTap: openTalk,
                            ),
                            const SizedBox(width: 2),
                            _TopBarIconButton(
                              icon: Icons.open_in_browser_rounded,
                              tooltip: '浏览器打开原文',
                              overCover: overCover,
                              onTap: () => _openOriginal(article),
                            ),
                            const SizedBox(width: 2),
                            _TopBarIconButton(
                              icon: Icons.more_horiz_rounded,
                              tooltip: '更多',
                              overCover: overCover,
                              onTap: () => _showMoreSheet(context, article),
                            ),
                          ] else
                            _TopBarIconButton(
                              icon: Icons.open_in_browser_rounded,
                              tooltip: '浏览器打开原文',
                              overCover: overCover,
                              onTap: () => _openOriginal(article),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Mobile / narrow floating liquid-glass reading pill — centered at
            // bottom so prose margins stay 100% unobstructed, with Hush auto-fade.
            if (!isWideDesk)
              Positioned(
                left: 0,
                right: 0,
                bottom: bottom > 0 ? bottom + 8 : 16,
                child: IgnorePointer(
                  ignoring: !_chromeVisible,
                  child: AnimatedSlide(
                    offset: _chromeVisible
                        ? Offset.zero
                        : const Offset(0, 1.35),
                    duration: const Duration(milliseconds: 460),
                    curve: DeskTokens.paperEase,
                    child: AnimatedOpacity(
                      opacity: _chromeVisible ? 1.0 : 0.0,
                      duration: Duration(
                        milliseconds: _chromeVisible ? 260 : 520,
                      ),
                      curve: Curves.easeOut,
                      child: Center(
                        child: _ReadingActionPill(
                          bookmarked: bookmarked,
                          isBlog: article.mediaType == ArticleMediaType.blog,
                          commentBusy: commentActivity.isBusy,
                          commentCount: commentCount,
                          onBookmark: toggleBookmark,
                          onTalk: openTalk,
                          onMore: () {
                            HapticFeedback.selectionClick();
                            _showMoreSheet(context, article);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMoreSheet(BuildContext context, Article article) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final items = <(IconData, String, VoidCallback)>[
          (
            Icons.open_in_browser_rounded,
            '浏览器打开原文',
            () => _openOriginal(article),
          ),
          (Icons.ios_share_rounded, '分享', () => _share(article)),
          (Icons.copy_rounded, '复制链接', () => _copyLink(article)),
          if (article.isMedia)
            (
              Icons.play_circle_outline_rounded,
              '外部打开媒体',
              () => _openMediaExternal(article),
            ),
          if (article.isMedia)
            (
              Icons.content_copy_rounded,
              '复制媒体链接',
              () => _copyMediaLink(article),
            ),
          (
            Icons.download_rounded,
            '导出 Markdown',
            () => _exportMarkdown(article),
          ),
        ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          child: LiquidGlass(
            borderRadius: 16,
            blur: 22,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black).withValues(
                      alpha: 0.12,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 4),
                for (final item in items)
                  ListTile(
                    leading: Icon(
                      item.$1,
                      size: 20,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                    title: Text(
                      item.$2,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      item.$3();
                    },
                  ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CoverSliver extends StatelessWidget {
  const _CoverSliver({required this.article, required this.paperColor});

  final Article article;
  final Color paperColor;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SliverToBoxAdapter(
      child: Stack(
        children: [
          GestureDetector(
            // 封面同样走受控加载链路：把 source 传进看图页，插件图
            // 在全屏里仍由 AppNetworkImage 的守卫加载取图。
            onTap: () => showImageViewer(
              context,
              url: article.imageUrl!,
              source: article.source,
            ),
            child: Hero(
              tag: 'cover-${article.id}',
              child: AspectRatio(
                aspectRatio: article.imageAspect.clamp(0.7, 1.6),
                child: AppNetworkImage(
                  url: article.imageUrl!,
                  source: article.source,
                  fit: BoxFit.cover,
                  width: double.infinity,
                ),
              ),
            ),
          ),
          // Gentle top scrim so bare white icons remain readable on bright covers.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + 64,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.30),
                      Colors.black.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 88,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 1.0],
                  colors: [
                    paperColor.withValues(alpha: 0.0),
                    paperColor.withValues(alpha: 0.72),
                    paperColor,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBarIconButton extends StatefulWidget {
  const _TopBarIconButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.overCover = false,
    this.active = false,
    this.iconSize = 20,
    this.progress,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool overCover;
  final bool active;
  final double iconSize;
  final double? progress;

  @override
  State<_TopBarIconButton> createState() => _TopBarIconButtonState();
}

class _TopBarIconButtonState extends State<_TopBarIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseInk = widget.overCover
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight);
    final restAlpha = widget.overCover ? 0.92 : (widget.active ? 0.96 : 0.76);
    final alpha = _pressed ? 0.42 : (_hovered ? 1.0 : restAlpha);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 650),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.progress != null)
                  SizedBox.square(
                    dimension: 30,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      value: widget.progress == 0 ? null : widget.progress,
                      color: baseInk.withValues(alpha: 0.7),
                    ),
                  ),
                AnimatedScale(
                  scale: _pressed ? 0.88 : 1.0,
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOut,
                  child: Icon(
                    widget.icon,
                    size: widget.iconSize,
                    color: baseInk.withValues(alpha: alpha),
                    shadows: widget.overCover
                        ? [
                            Shadow(
                              color: Colors.black.withValues(alpha: 0.36),
                              blurRadius: 8,
                            ),
                          ]
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadingActionPill extends StatelessWidget {
  const _ReadingActionPill({
    required this.bookmarked,
    required this.isBlog,
    required this.commentBusy,
    required this.commentCount,
    required this.onBookmark,
    required this.onTalk,
    required this.onMore,
  });

  final bool bookmarked;
  final bool isBlog;
  final bool commentBusy;
  final int commentCount;
  final VoidCallback onBookmark;
  final VoidCallback onTalk;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final muted = isDark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final divider = isDark ? AppColors.dividerDark : AppColors.dividerLight;

    return LiquidGlass(
      borderRadius: 28,
      blur: 28,
      opacity: isDark ? 0.14 : 0.74,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PillActionButton(
                onTap: onBookmark,
                tooltip: bookmarked ? '已收藏' : '收藏',
                child: Icon(
                  bookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  size: 19,
                  color: bookmarked ? fg : muted,
                ),
              ),
              Container(width: 0.5, height: 16, color: divider),
              _PillActionButton(
                onTap: onTalk,
                tooltip: isBlog ? '网友评论' : '一起聊',
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (commentBusy)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: fg,
                        ),
                      )
                    else
                      Icon(
                        isBlog
                            ? Icons.mode_comment_outlined
                            : Icons.auto_awesome_rounded,
                        size: 18,
                        color: fg,
                      ),
                    if (isBlog && commentCount > 0 && !commentBusy) ...[
                      const SizedBox(width: 6),
                      Text(
                        '$commentCount',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                          height: 1.0,
                        ),
                      ),
                    ] else if (!isBlog) ...[
                      const SizedBox(width: 6),
                      Text(
                        '聊',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(width: 0.5, height: 16, color: divider),
              _PillActionButton(
                onTap: onMore,
                tooltip: '更多',
                child: Icon(Icons.more_horiz_rounded, size: 19, color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillActionButton extends StatefulWidget {
  const _PillActionButton({
    required this.onTap,
    required this.tooltip,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 13),
  });

  final VoidCallback onTap;
  final String tooltip;
  final Widget child;
  final EdgeInsets padding;

  @override
  State<_PillActionButton> createState() => _PillActionButtonState();
}

class _PillActionButtonState extends State<_PillActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.9 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: widget.padding,
              child: Center(child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenOriginalButton extends StatelessWidget {
  const _OpenOriginalButton({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
            color: isDark ? AppColors.inkCard : AppColors.wash,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.open_in_new_rounded,
                size: 18,
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
              ),
              const SizedBox(width: 8),
              Text(
                '在浏览器打开原文',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

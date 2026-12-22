import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/ui/app_toast.dart';
import '../../core/utils/monogram.dart';
import '../../core/utils/time_labels.dart';
import '../../data/models/models.dart';
import '../../desktop/desk_state.dart';
import '../../providers/article_providers.dart';
import '../../providers/feed_providers.dart';
import '../../providers/me_providers.dart';
import '../../providers/netizen_providers.dart';
import '../../providers/settings_provider.dart';
import 'curiosities/curiosity_controller.dart';
import 'curiosities/curiosity_painters.dart';
import 'curiosities/curiosity_sheets.dart';
import 'curiosities/solar_almanac.dart';
import 'curiosities/specimen_catalog.dart';
import 'me_list_page.dart';

class MePage extends ConsumerStatefulWidget {
  const MePage({super.key});

  @override
  ConsumerState<MePage> createState() => _MePageState();
}

class _MePageState extends ConsumerState<MePage> {
  late AlmanacSnapshot _almanac;
  Timer? _clockTimer;
  Timer? _knockResetTimer;

  int _knockCount = 0;
  int _moonTapCount = 0;
  int _gustCounter = 0;
  bool _showEpigraph = false;
  bool _chopStamped = false;
  bool _almanacFlipped = false;
  bool _marginRevealed = false;
  bool _colophonExpanded = false;
  String? _lastPassiveKey;

  @override
  void initState() {
    super.initState();
    _almanac = AlmanacSnapshot.forDate(DateTime.now());
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      final next = AlmanacSnapshot.forDate(DateTime.now());
      setState(() => _almanac = next);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _knockResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _unlockWithWhisper(
    String specimenId, {
    String? fallbackWhisper,
  }) async {
    final unlocked = await ref
        .read(curiosityControllerProvider)
        .unlock(specimenId);
    if (!mounted) return;
    if (unlocked != null) {
      HapticFeedback.mediumImpact();
      showAppToast('拾得秘印 ·「${unlocked.name}」', context: context);
    } else if (fallbackWhisper != null) {
      showAppToast(fallbackWhisper, context: context);
    }
  }

  void _onTapTitle() {
    HapticFeedback.selectionClick();
    _knockCount++;
    _knockResetTimer?.cancel();
    _knockResetTimer = Timer(const Duration(seconds: 3), () {
      _knockCount = 0;
    });
    if (_knockCount == 5) {
      _unlockWithWhisper('secret_knock', fallbackWhisper: '扉页又轻轻应了你一声');
    } else if (_knockCount == 12) {
      _knockCount = 0;
      _unlockWithWhisper('secret_echo', fallbackWhisper: '纸背深处传来温和的回响');
    }
  }

  void _onLongPressSubtitle() {
    HapticFeedback.lightImpact();
    setState(() => _showEpigraph = !_showEpigraph);
    _unlockWithWhisper(
      'secret_epigraph',
      fallbackWhisper: _almanac.season.epigraph,
    );
  }

  void _onTapMoon() {
    HapticFeedback.selectionClick();
    _moonTapCount++;
    if (_moonTapCount >= 3) {
      _moonTapCount = 0;
      _unlockWithWhisper('secret_moon');
    }
    showMoonObservationSheet(context, almanac: _almanac);
  }

  void _onStampAvatar() {
    HapticFeedback.mediumImpact();
    setState(() => _chopStamped = true);
    _unlockWithWhisper('secret_seal', fallbackWhisper: '朱印已落，此页归你所有');
  }

  void _onFlipAlmanac() {
    HapticFeedback.selectionClick();
    setState(() => _almanacFlipped = !_almanacFlipped);
    _unlockWithWhisper('secret_flip');
  }

  void _onSummonWind() {
    HapticFeedback.mediumImpact();
    setState(() => _gustCounter++);
    _unlockWithWhisper(
      'secret_wind',
      fallbackWhisper: '一阵${_almanac.season.label}风拂过纸面',
    );
  }

  void _onLongPressStat(String whisper) {
    HapticFeedback.lightImpact();
    _unlockWithWhisper('secret_observer', fallbackWhisper: whisper);
  }

  void _onTapColophon() {
    HapticFeedback.lightImpact();
    setState(() => _colophonExpanded = !_colophonExpanded);
    _unlockWithWhisper('secret_colophon', fallbackWhisper: '手工装帧 · 愿字句常伴');
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification.metrics.pixels < -62 && !_marginRevealed) {
      HapticFeedback.lightImpact();
      setState(() => _marginRevealed = true);
      _unlockWithWhisper(
        'secret_margin',
        fallbackWhisper: _almanac.season.marginWhisper,
      );
    }
    return false;
  }

  void _schedulePassiveEvaluation({
    required bool isDark,
    required int readCount,
    required int bookmarkCount,
    required int totalArticles,
    required int feedCount,
    required bool hasMedia,
    required List<MeEvent> trailEvents,
  }) {
    final key =
        '${_almanac.solarTerm.id}|${_almanac.moon.phase.id}|${_almanac.shichen.branch}|'
        '${_almanac.specialDay?.id}|${_almanac.isSymmetricTime}|$isDark|'
        '$readCount|$bookmarkCount|$totalArticles|$feedCount|$hasMedia|${trailEvents.length}';
    if (key == _lastPassiveKey) return;
    _lastPassiveKey = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(curiosityControllerProvider)
          .evaluatePassive(
            almanac: _almanac,
            isDark: isDark,
            readCount: readCount,
            bookmarkCount: bookmarkCount,
            totalArticleCount: totalArticles,
            feedCount: feedCount,
            hasMedia: hasMedia,
            trailEvents: trailEvents,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final palette = SeasonPalette.of(_almanac.season, isDark);

    final allEvents = ref.watch(meTimelineProvider).value ?? const <MeEvent>[];
    final events = allEvents
        .where((e) => e.type != MeEventType.specimen)
        .toList();
    final unlocked = ref.watch(unlockedSpecimensProvider);
    final capsules = ref.watch(seasonalCapsulesProvider);
    final user =
        ref.watch(userProfileProvider).value ??
        const UserProfile(displayName: '旅人');
    final netizenCount = (ref.watch(netizensProvider).value ?? const [])
        .where((n) => n.isEnabled)
        .length;
    final bookmarks = ref.watch(bookmarkedIdsProvider).value?.length ?? 0;
    final readCount = ref.watch(readIdsProvider).value?.length ?? 0;
    final articles = ref.watch(articlesProvider).value ?? const <Article>[];
    final feedCount = (ref.watch(feedsProvider).value ?? const []).length;
    final hasMedia = articles.any((a) => a.isMedia);
    final grouped = _groupByDay(events);

    _schedulePassiveEvaluation(
      isDark: isDark,
      readCount: readCount,
      bookmarkCount: bookmarks,
      totalArticles: articles.length,
      feedCount: feedCount,
      hasMedia: hasMedia,
      trailEvents: events,
    );

    final showChop = _chopStamped || unlocked.containsKey('secret_seal');
    final chatsCount = events.where((e) => e.type == MeEventType.chat).length;
    final momentsCount = events
        .where(
          (e) =>
              e.type == MeEventType.dwell ||
              e.type == MeEventType.binge ||
              e.type == MeEventType.streak ||
              e.type == MeEventType.nightOwl,
        )
        .length;

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, top + 10, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 280),
                        crossFadeState: _marginRevealed
                            ? CrossFadeState.showFirst
                            : CrossFadeState.showSecond,
                        firstChild: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            _almanac.season.marginWhisper,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: palette.accent,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        secondChild: const SizedBox.shrink(),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _onTapTitle,
                                  child: Text(
                                    'ME',
                                    style: theme.textTheme.displayMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.8,
                                        ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onLongPress: _onLongPressSubtitle,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 300),
                                    child: Text(
                                      _showEpigraph
                                          ? _almanac.season.epigraph
                                          : 'Reading trail',
                                      key: ValueKey(_showEpigraph),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: _showEpigraph
                                                ? palette.accent
                                                : (isDark
                                                      ? AppColors
                                                            .textTertiaryDark
                                                      : AppColors
                                                            .textTertiaryLight),
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _SkyStatusBadge(
                            almanac: _almanac,
                            palette: palette,
                            onTap: _onTapMoon,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _ProfileHeader(
                        user: user,
                        netizenCount: netizenCount,
                        almanac: _almanac,
                        palette: palette,
                        chopStamped: showChop,
                        hasCapsule: capsules.isNotEmpty,
                        onStamp: _onStampAvatar,
                        onOpenCapsule: () => showSeasonalCapsuleSheet(
                          context,
                          almanac: _almanac,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AlmanacFlipCard(
                        almanac: _almanac,
                        palette: palette,
                        flipped: _almanacFlipped,
                        onTap: _onFlipAlmanac,
                        onLongPress: _onSummonWind,
                        onOpenWheel: () =>
                            showSolarWheelSheet(context, almanac: _almanac),
                      ),
                      const SizedBox(height: 12),
                      _CabinetPreviewCard(
                        almanac: _almanac,
                        palette: palette,
                        unlocked: unlocked,
                        onTap: () => showSpecimenCabinetSheet(
                          context,
                          almanac: _almanac,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _StatsRow(
                        bookmarks: bookmarks,
                        chats: chatsCount,
                        moments: momentsCount,
                        onBookmarks: () =>
                            openMeListRoute(context, ref, MeListKind.bookmarks),
                        onChats: () =>
                            openMeListRoute(context, ref, MeListKind.chats),
                        onTraces: () =>
                            openMeListRoute(context, ref, MeListKind.traces),
                        onLongPressBookmarks: () => _onLongPressStat(
                          bookmarks == 0
                              ? '纸页还很空白，等待第一枚折角'
                              : '已替未来的自己折起 $bookmarks 处纸角',
                        ),
                        onLongPressChats: () => _onLongPressStat(
                          chatsCount == 0
                              ? '茶席静候，随时可以和网友搭话'
                              : '在纸边与网友交换过 $chatsCount 次念头',
                        ),
                        onLongPressTraces: () => _onLongPressStat(
                          momentsCount == 0
                              ? '慢慢读下去，光阴会自己留下墨迹'
                              : '时间在这里悄悄记下了 $momentsCount 枚驻留痕迹',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                sliver: SliverList.builder(
                  itemCount: grouped.length,
                  itemBuilder: (context, index) {
                    final group = grouped[index];
                    return _DaySection(
                      label: group.$1,
                      events: group.$2,
                      isDark: isDark,
                      accentColor: palette.accent,
                      onOpenArticle: (id) => openArticleRoute(context, ref, id),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 126),
                  child: _ColophonFooter(
                    almanac: _almanac,
                    palette: palette,
                    unlockedCount: unlocked.length,
                    readCount: readCount,
                    expanded: _colophonExpanded,
                    onTap: _onTapColophon,
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: SeasonalDriftOverlay(
            season: _almanac.season,
            gustCounter: _gustCounter,
          ),
        ),
      ],
    );
  }

  List<(String, List<MeEvent>)> _groupByDay(List<MeEvent> events) {
    final map = <String, List<MeEvent>>{};
    final order = <String>[];
    for (final e in events) {
      final key = timelineDayLabel(e.createdAt);
      map.putIfAbsent(key, () {
        order.add(key);
        return [];
      });
      map[key]!.add(e);
    }
    return [for (final k in order) (k, map[k]!)];
  }
}

class _SkyStatusBadge extends StatelessWidget {
  const _SkyStatusBadge({
    required this.almanac,
    required this.palette,
    required this.onTap,
  });

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.inkCard : AppColors.paper,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 11, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CustomPaint(
                  painter: MoonPhasePainter(
                    fraction: almanac.moon.fraction,
                    litColor: isDark
                        ? const Color(0xFFF3EFE6)
                        : const Color(0xFF2B2B2B),
                    shadowColor: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.06),
                    ringColor: palette.accent.withValues(alpha: 0.55),
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                '${almanac.shichen.name} · ${almanac.moon.phase.name}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.user,
    required this.netizenCount,
    required this.almanac,
    required this.palette,
    required this.chopStamped,
    required this.hasCapsule,
    required this.onStamp,
    required this.onOpenCapsule,
  });

  final UserProfile user;
  final int netizenCount;
  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final bool chopStamped;
  final bool hasCapsule;
  final VoidCallback onStamp;
  final VoidCallback onOpenCapsule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Stack(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: isDark ? AppColors.inkCard : AppColors.paper,
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: onStamp,
                onLongPress: onStamp,
                child: MonogramAvatar(label: user.displayName, size: 52),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        if (chopStamped) ...[
                          const SizedBox(width: 8),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 1.35, end: 1.0),
                            duration: const Duration(milliseconds: 340),
                            curve: Curves.easeOutBack,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: VermilionChopSeal(
                              character: user.displayName,
                              color: palette.seal,
                              size: 20,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Local · 网友 $netizenCount 位 · ${almanac.ganZhiYear}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.textTertiaryLight,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
            ],
          ),
        ),
        // Subtle dog-ear paper fold at top-right corner for seasonal folded note.
        Positioned(
          top: 0,
          right: 0,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpenCapsule,
            child: Tooltip(
              message: '折角寄语',
              child: SizedBox(
                width: 30,
                height: 30,
                child: CustomPaint(
                  painter: _DogEarPainter(
                    foldColor: hasCapsule
                        ? palette.seal.withValues(alpha: isDark ? 0.55 : 0.42)
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.black.withValues(alpha: 0.10)),
                    lineColor: isDark
                        ? AppColors.borderDark
                        : AppColors.borderLight,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DogEarPainter extends CustomPainter {
  const _DogEarPainter({required this.foldColor, required this.lineColor});

  final Color foldColor;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    const fold = 14.0;
    final tri = Path()
      ..moveTo(size.width - fold, 0)
      ..lineTo(size.width, fold)
      ..lineTo(size.width - fold, fold)
      ..close();
    canvas.drawPath(tri, Paint()..color = foldColor);
    canvas.drawLine(
      Offset(size.width - fold, 0),
      Offset(size.width - fold, fold),
      Paint()
        ..color = lineColor
        ..strokeWidth = 0.6,
    );
    canvas.drawLine(
      Offset(size.width - fold, fold),
      Offset(size.width, fold),
      Paint()
        ..color = lineColor
        ..strokeWidth = 0.6,
    );
  }

  @override
  bool shouldRepaint(covariant _DogEarPainter oldDelegate) {
    return oldDelegate.foldColor != foldColor ||
        oldDelegate.lineColor != lineColor;
  }
}

class AlmanacFlipCard extends StatelessWidget {
  const AlmanacFlipCard({
    super.key,
    required this.almanac,
    required this.palette,
    required this.flipped,
    required this.onTap,
    required this.onLongPress,
    required this.onOpenWheel,
  });

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final bool flipped;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onOpenWheel;

  @override
  Widget build(BuildContext context) {
    final windows = Theme.of(context).platform == TargetPlatform.windows;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: flipped ? math.pi : 0.0),
        duration: Duration(milliseconds: windows ? 320 : 460),
        curve: Curves.easeInOutCubic,
        builder: (context, angle, _) {
          final showBack = angle > math.pi / 2;
          final face = showBack
              ? _AlmanacBack(almanac: almanac, palette: palette)
              : _AlmanacFront(
                  almanac: almanac,
                  palette: palette,
                  onOpenWheel: onOpenWheel,
                );
          // Paint settled text directly, without a residual perspective layer.
          final rotation = showBack ? angle - math.pi : angle;
          if (rotation.abs() < 1e-8) return face;
          final matrix = Matrix4.identity()
            ..setEntry(3, 2, windows ? 0.0008 : 0.0012);
          // On a wide desk, limit perspective to the short edge of the card.
          if (windows) {
            matrix.rotateX(rotation);
          } else {
            matrix.rotateY(rotation);
          }
          return Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: face,
          );
        },
      ),
    );
  }
}

class _AlmanacFront extends StatelessWidget {
  const _AlmanacFront({
    required this.almanac,
    required this.palette,
    required this.onOpenWheel,
  });

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final VoidCallback onOpenWheel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final special = almanac.specialDay;
    final term = almanac.solarTerm;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Color.alphaBlend(
          palette.tint,
          isDark ? AppColors.inkCard : AppColors.paper,
        ),
        border: Border.all(
          color: palette.accent.withValues(alpha: isDark ? 0.24 : 0.20),
          width: 0.6,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color: palette.accent.withValues(alpha: isDark ? 0.2 : 0.12),
                ),
                child: Text(
                  '${almanac.season.label} · ${term.name}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${almanac.pentadOrdinal} · ${almanac.currentPentad}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondaryLight,
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpenWheel,
                child: Tooltip(
                  message: '二十四节气岁时轮',
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.explore_outlined,
                      size: 17,
                      color: palette.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            special != null ? special.greeting : term.whisper,
            style: theme.textTheme.bodyMedium?.copyWith(
              height: 1.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (special != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    color: palette.seal.withValues(alpha: 0.14),
                    border: Border.all(
                      color: palette.seal.withValues(alpha: 0.4),
                      width: 0.5,
                    ),
                  ),
                  child: Text(
                    special.name,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: palette.seal,
                    ),
                  ),
                ),
              ],
              Text(
                '距${almanac.nextSolarTerm.name}约 ${almanac.daysToNextTerm} 日',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.textTertiaryLight,
                ),
              ),
              const Spacer(),
              Text(
                '轻点翻签',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: isDark
                      ? AppColors.textTertiaryDark.withValues(alpha: 0.72)
                      : AppColors.textTertiaryLight.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AlmanacBack extends StatelessWidget {
  const _AlmanacBack({required this.almanac, required this.palette});

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final slip = almanac.dailySlip;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: isDark ? AppColors.inkCard : AppColors.paper,
        border: Border.all(
          color: palette.seal.withValues(alpha: isDark ? 0.3 : 0.24),
          width: 0.6,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '今日读签',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: palette.seal,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const Spacer(),
              Text(
                almanac.shichen.whisper,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.textTertiaryLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SlipPill(label: '宜', color: palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  slip.suit,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SlipPill(
                label: '忌',
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.textSecondaryLight,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  slip.avoid,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondaryLight,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            slip.note,
            style: theme.textTheme.labelSmall?.copyWith(
              color: isDark
                  ? AppColors.textTertiaryDark
                  : AppColors.textTertiaryLight,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlipPill extends StatelessWidget {
  const _SlipPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
          height: 1.0,
        ),
      ),
    );
  }
}

class _CabinetPreviewCard extends StatelessWidget {
  const _CabinetPreviewCard({
    required this.almanac,
    required this.palette,
    required this.unlocked,
    required this.onTap,
  });

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final Map<String, DateTime> unlocked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final total = kAllSpecimens.length;
    final count = unlocked.length;

    final recentEntries = unlocked.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final recentDefs = recentEntries
        .map((e) => kSpecimensById[e.key])
        .whereType<SpecimenDef>()
        .take(6)
        .toList();

    return Material(
      color: isDark ? AppColors.inkCard : AppColors.paper,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '拾遗匣',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$count / $total',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.accent,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.textTertiaryLight,
                  ),
                ],
              ),
              if (recentDefs.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final def in recentDefs)
                      Container(
                        width: 34,
                        height: 34,
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          color: isDark
                              ? AppColors.inkElevated
                              : AppColors.canvas,
                          border: Border.all(
                            color: isDark
                                ? AppColors.borderDark
                                : AppColors.borderLight,
                            width: 0.5,
                          ),
                        ),
                        child: CustomPaint(
                          painter: SpecimenGlyphPainter(
                            def: def,
                            color: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimaryLight,
                            accentColor: def.season != null
                                ? SeasonPalette.of(def.season!, isDark).accent
                                : (def.rarity == SpecimenRarity.secret
                                      ? palette.seal
                                      : palette.accent),
                            unlocked: true,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.bookmarks,
    required this.chats,
    required this.moments,
    required this.onBookmarks,
    required this.onChats,
    required this.onTraces,
    required this.onLongPressBookmarks,
    required this.onLongPressChats,
    required this.onLongPressTraces,
  });

  final int bookmarks;
  final int chats;
  final int moments;
  final VoidCallback onBookmarks;
  final VoidCallback onChats;
  final VoidCallback onTraces;
  final VoidCallback onLongPressBookmarks;
  final VoidCallback onLongPressChats;
  final VoidCallback onLongPressTraces;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatChip(
            label: '收藏',
            value: '$bookmarks',
            onTap: onBookmarks,
            onLongPress: onLongPressBookmarks,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatChip(
            label: '对话',
            value: '$chats',
            onTap: onChats,
            onLongPress: onLongPressChats,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatChip(
            label: '痕迹',
            value: '$moments',
            onTap: onTraces,
            onLongPress: onLongPressTraces,
          ),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.onTap,
    required this.onLongPress,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.inkCard : AppColors.paper,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
          ),
          child: Column(
            children: [
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isDark
                      ? AppColors.textTertiaryDark
                      : AppColors.textTertiaryLight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.label,
    required this.events,
    required this.isDark,
    required this.accentColor,
    required this.onOpenArticle,
  });

  final String label;
  final List<MeEvent> events;
  final bool isDark;
  final Color accentColor;
  final ValueChanged<String> onOpenArticle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 2),
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
              ),
            ),
          ),
          ...List.generate(events.length, (i) {
            final e = events[i];
            final isLast = i == events.length - 1;
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 22,
                    child: Column(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == 0
                                ? accentColor
                                : (isDark ? AppColors.white : AppColors.black),
                          ),
                        ),
                        if (!isLast)
                          Expanded(
                            child: Container(
                              width: 1,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: isDark
                                  ? AppColors.borderDark
                                  : AppColors.borderLight,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
                      child: _EventCard(
                        event: e,
                        onTap: e.articleId == null
                            ? null
                            : () => onOpenArticle(e.articleId!),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, this.onTap});

  final MeEvent event;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final warm =
        event.type != MeEventType.bookmark && event.type != MeEventType.chat;

    return Material(
      color: isDark ? AppColors.inkCard : AppColors.paper,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
              width: 0.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      event.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    clockLabel(event.createdAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isDark
                          ? AppColors.textTertiaryDark
                          : AppColors.textTertiaryLight,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                event.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
              ),
              if (warm) ...[
                const SizedBox(height: 8),
                Text(
                  _typeLabel(event.type),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.textTertiaryLight,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _typeLabel(MeEventType type) => switch (type) {
    MeEventType.dwell => '驻留',
    MeEventType.binge => '连读',
    MeEventType.streak => '连续',
    MeEventType.nightOwl => '夜读',
    MeEventType.specimen => '拾遗',
    _ => '',
  };
}

class _ColophonFooter extends StatelessWidget {
  const _ColophonFooter({
    required this.almanac,
    required this.palette,
    required this.unlockedCount,
    required this.readCount,
    required this.expanded,
    required this.onTap,
  });

  final AlmanacSnapshot almanac;
  final SeasonPalette palette;
  final int unlockedCount;
  final int readCount;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark
        ? AppColors.textTertiaryDark.withValues(alpha: 0.65)
        : AppColors.textTertiaryLight.withValues(alpha: 0.8);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 4; i++) ...[
                  Container(
                    width: 3,
                    height: 3,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == 1 || i == 2 ? palette.accent : muted,
                    ),
                  ),
                  if (i < 3) const SizedBox(width: 7),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Wepseed · ${almanac.ganZhiYear} · ${almanac.solarTerm.name}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                letterSpacing: 0.6,
              ),
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 260),
              crossFadeState: expanded
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '线装刊尾 · 已翻 $readCount 页 · 拾遗 $unlockedCount 枚',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: palette.accent,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              secondChild: const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

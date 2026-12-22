import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/ui/app_toast.dart';
import 'curiosity_controller.dart';
import 'curiosity_painters.dart';
import 'solar_almanac.dart';
import 'specimen_catalog.dart';

String _formatDate(DateTime dt) {
  final y = dt.year;
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y.$m.$d';
}

Future<void> showSpecimenCabinetSheet(
  BuildContext context, {
  required AlmanacSnapshot almanac,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SpecimenCabinetSheet(almanac: almanac),
  );
}

Future<void> showSolarWheelSheet(
  BuildContext context, {
  required AlmanacSnapshot almanac,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SolarWheelSheet(almanac: almanac),
  );
}

Future<void> showMoonObservationSheet(
  BuildContext context, {
  required AlmanacSnapshot almanac,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MoonObservationSheet(almanac: almanac),
  );
}

Future<void> showSeasonalCapsuleSheet(
  BuildContext context, {
  required AlmanacSnapshot almanac,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SeasonalCapsuleSheet(almanac: almanac),
  );
}

Widget _sheetFrame({
  required BuildContext context,
  required Widget child,
  double maxHeightFactor = 0.84,
}) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final h = MediaQuery.sizeOf(context).height;
  final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

  return SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: h * maxHeightFactor,
          ),
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141414) : AppColors.paper,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
                width: 0.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
                  blurRadius: 34,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black).withValues(
                        alpha: 0.14,
                      ),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Flexible(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SpecimenCabinetSheet extends ConsumerStatefulWidget {
  const _SpecimenCabinetSheet({required this.almanac});

  final AlmanacSnapshot almanac;

  @override
  ConsumerState<_SpecimenCabinetSheet> createState() =>
      _SpecimenCabinetSheetState();
}

class _SpecimenCabinetSheetState extends ConsumerState<_SpecimenCabinetSheet> {
  final _categories = ScrollController();

  @override
  void dispose() {
    _categories.dispose();
    super.dispose();
  }

  void _onCategoryWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0 ||
        !_categories.hasClients) {
      return;
    }
    // Native horizontal scrolling (including Shift+wheel) gets first refusal.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_categories.hasClients) {
        _categories.position.pointerScroll(event.scrollDelta.dy);
      }
    });
  }

  SpecimenCategory? _selected;
  final Set<SpecimenCategory> _visitedCategories = <SpecimenCategory>{};
  int _lockedPeekTaps = 0;

  void _selectCategory(SpecimenCategory? cat) {
    HapticFeedback.selectionClick();
    setState(() => _selected = cat);
    if (cat != null) {
      _visitedCategories.add(cat);
      if (_visitedCategories.length == SpecimenCategory.values.length) {
        _unlockSecret('secret_curator');
      }
    }
  }

  Future<void> _unlockSecret(String id) async {
    final unlocked = await ref.read(curiosityControllerProvider).unlock(id);
    if (unlocked != null && mounted) {
      HapticFeedback.mediumImpact();
      showAppToast('拾得一枚秘印 ·「${unlocked.name}」', context: context);
    }
  }

  Future<void> _onTapTile(
    SpecimenDef def,
    DateTime? unlockedAt,
    SeasonPalette palette,
  ) async {
    if (unlockedAt == null) {
      HapticFeedback.selectionClick();
      _lockedPeekTaps++;
      if (_lockedPeekTaps >= 5) {
        _lockedPeekTaps = 0;
        await _unlockSecret('secret_peek');
      } else {
        showAppToast('未拾 · ${def.hint}', context: context);
      }
      return;
    }

    HapticFeedback.lightImpact();
    _lockedPeekTaps = 0;
    ref.read(curiosityControllerProvider).unlock('keep_magnifier');

    await showDialog<void>(
      context: context,
      builder: (ctx) => _SpecimenInspectDialog(
        def: def,
        unlockedAt: unlockedAt,
        palette: palette,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = SeasonPalette.of(widget.almanac.season, isDark);
    final unlocked = ref.watch(unlockedSpecimensProvider);
    final items = specimensInCategory(_selected);
    final windows = theme.platform == TargetPlatform.windows;
    final scroll = ScrollConfiguration.of(context);
    final unlockedTotal = unlocked.length;
    final total = kAllSpecimens.length;
    final ratio = total == 0 ? 0.0 : (unlockedTotal / total).clamp(0.0, 1.0);

    return _sheetFrame(
      context: context,
      maxHeightFactor: 0.86,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '拾遗匣',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _selected?.subtitle ?? '收录光阴、时令与纸背惊喜',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isDark
                              ? AppColors.textTertiaryDark
                              : AppColors.textTertiaryLight,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$unlockedTotal / $total',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 2.5,
                backgroundColor: isDark
                    ? AppColors.borderDark
                    : AppColors.borderLight,
                valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 32,
            child: Listener(
              onPointerSignal: windows ? _onCategoryWheel : null,
              child: ScrollConfiguration(
                behavior: windows
                    ? scroll.copyWith(
                        dragDevices: {
                          ...scroll.dragDevices,
                          PointerDeviceKind.mouse,
                        },
                        scrollbars: false,
                      )
                    : scroll,
                child: ListView(
                  controller: _categories,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _CategoryPill(
                      label: '全部',
                      count: '$unlockedTotal/$total',
                      selected: _selected == null,
                      accent: palette.accent,
                      onTap: () => _selectCategory(null),
                    ),
                    for (final cat in SpecimenCategory.values) ...[
                      const SizedBox(width: 6),
                      _CategoryPill(
                        label: cat.label,
                        count:
                            '${specimensInCategory(cat).where((s) => unlocked.containsKey(s.id)).length}/${specimensInCategory(cat).length}',
                        selected: _selected == cat,
                        accent: palette.accent,
                        onTap: () => _selectCategory(cat),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
              physics: const BouncingScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final def = items[index];
                final at = unlocked[def.id];
                final isUnlocked = at != null;
                final tileAccent = def.season != null
                    ? SeasonPalette.of(def.season!, isDark).accent
                    : (def.rarity == SpecimenRarity.secret
                          ? palette.seal
                          : palette.accent);

                return Material(
                  color: isUnlocked
                      ? (isDark ? AppColors.inkCard : AppColors.canvas)
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.025)
                            : Colors.black.withValues(alpha: 0.02)),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => _onTapTile(def, at, palette),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isUnlocked
                              ? tileAccent.withValues(
                                  alpha: isDark ? 0.32 : 0.24,
                                )
                              : (isDark
                                    ? AppColors.borderDark
                                    : AppColors.borderLight),
                          width: 0.6,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: CustomPaint(
                              painter: SpecimenGlyphPainter(
                                def: def,
                                color: isUnlocked
                                    ? (isDark
                                          ? AppColors.textPrimaryDark
                                          : AppColors.textPrimaryLight)
                                    : (isDark
                                          ? Colors.white.withValues(alpha: 0.16)
                                          : Colors.black.withValues(
                                              alpha: 0.14,
                                            )),
                                accentColor: tileAccent,
                                unlocked: isUnlocked,
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            isUnlocked ? def.name : '未拾',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: isUnlocked
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: isUnlocked
                                  ? (isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight)
                                  : (isDark
                                        ? AppColors.textTertiaryDark.withValues(
                                            alpha: 0.55,
                                          )
                                        : AppColors.textTertiaryLight
                                              .withValues(alpha: 0.7)),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isUnlocked ? def.rarity.label : def.category.label,
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              color: isUnlocked
                                  ? tileAccent.withValues(alpha: 0.85)
                                  : (isDark
                                        ? AppColors.textTertiaryDark.withValues(
                                            alpha: 0.4,
                                          )
                                        : AppColors.textTertiaryLight
                                              .withValues(alpha: 0.55)),
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final String count;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: selected
              ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
              : (isDark ? AppColors.inkCard : AppColors.wash),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : (isDark ? AppColors.borderDark : AppColors.borderLight),
            width: 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? accent
                    : (isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.textSecondaryLight),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              count,
              style: TextStyle(
                fontSize: 10.5,
                color: selected
                    ? accent.withValues(alpha: 0.82)
                    : (isDark
                          ? AppColors.textTertiaryDark
                          : AppColors.textTertiaryLight),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpecimenInspectDialog extends StatelessWidget {
  const _SpecimenInspectDialog({
    required this.def,
    required this.unlockedAt,
    required this.palette,
  });

  final SpecimenDef def;
  final DateTime unlockedAt;
  final SeasonPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = def.season != null
        ? SeasonPalette.of(def.season!, isDark).accent
        : (def.rarity == SpecimenRarity.secret ? palette.seal : palette.accent);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161616) : AppColors.paper,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accent.withValues(alpha: 0.32),
              width: 0.7,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: isDark ? 0.12 : 0.08),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                    width: 0.7,
                  ),
                ),
                padding: const EdgeInsets.all(14),
                child: CustomPaint(
                  painter: SpecimenGlyphPainter(
                    def: def,
                    color: isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight,
                    accentColor: accent,
                    unlocked: true,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                def.name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${def.category.label} · ${def.rarity.label} · ${def.subtitle}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: accent,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                def.inscription,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.65,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                ),
              ),
              const SizedBox(height: 18),
              Divider(
                height: 0.5,
                color: isDark ? AppColors.dividerDark : AppColors.dividerLight,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '拾于 ${_formatDate(unlockedAt)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isDark
                          ? AppColors.textTertiaryDark
                          : AppColors.textTertiaryLight,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Text(
                      '收好',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SolarWheelSheet extends ConsumerStatefulWidget {
  const _SolarWheelSheet({required this.almanac});

  final AlmanacSnapshot almanac;

  @override
  ConsumerState<_SolarWheelSheet> createState() => _SolarWheelSheetState();
}

class _SolarWheelSheetState extends ConsumerState<_SolarWheelSheet> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.almanac.solarTerm.index;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final def = await ref
          .read(curiosityControllerProvider)
          .unlock('secret_almanac_wheel');
      if (def != null && mounted) {
        showAppToast('拾得一枚秘印 ·「${def.name}」', context: context);
      }
    });
  }

  void _pickFromOffset(Offset localPosition, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final v = localPosition - center;
    if (v.distance < 22) return;
    var angle = math.atan2(v.dy, v.dx) + math.pi / 2;
    if (angle < 0) angle += math.pi * 2;
    final idx = ((angle / (math.pi * 2)) * 24).round() % 24;
    if (idx != _selectedIndex) {
      HapticFeedback.selectionClick();
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final unlocked = ref.watch(unlockedSpecimensProvider);
    final term = kSolarTerms[_selectedIndex];
    final palette = SeasonPalette.of(term.season, isDark);
    final isCurrent = term.index == widget.almanac.solarTerm.index;
    final isCollected = unlocked.containsKey(term.id);

    return _sheetFrame(
      context: context,
      maxHeightFactor: 0.84,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  '二十四节气 · 岁时轮',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  widget.almanac.ganZhiYear,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 244,
              height: 244,
              child: GestureDetector(
                onTapDown: (d) =>
                    _pickFromOffset(d.localPosition, const Size(244, 244)),
                onPanUpdate: (d) =>
                    _pickFromOffset(d.localPosition, const Size(244, 244)),
                child: CustomPaint(
                  painter: _SolarWheelPainter(
                    selectedIndex: _selectedIndex,
                    currentIndex: widget.almanac.solarTerm.index,
                    unlockedIds: unlocked.keys.toSet(),
                    accent: palette.accent,
                    isDark: isDark,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          term.season.label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: palette.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          term.name,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isCurrent ? '当下节气' : (isCollected ? '已拾印' : '未至'),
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
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: palette.tint,
                border: Border.all(
                  color: palette.accent.withValues(alpha: 0.25),
                  width: 0.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '三候 · ${term.pentads.join('  /  ')}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: palette.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    term.whisper,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '轻点或沿圆周滑动，拨动一整年的二十四节气',
              style: theme.textTheme.labelSmall?.copyWith(
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.textTertiaryLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SolarWheelPainter extends CustomPainter {
  const _SolarWheelPainter({
    required this.selectedIndex,
    required this.currentIndex,
    required this.unlockedIds,
    required this.accent,
    required this.isDark,
  });

  final int selectedIndex;
  final int currentIndex;
  final Set<String> unlockedIds;
  final Color accent;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.45;
    final innerR = size.width * 0.27;
    final ringColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);

    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6,
    );

    for (var i = 0; i < 24; i++) {
      final angle = -math.pi / 2 + i * (math.pi * 2 / 24);
      final term = kSolarTerms[i];
      final isSelected = i == selectedIndex;
      final isCurrent = i == currentIndex;
      final collected = unlockedIds.contains(term.id);

      final dotR = outerR - 14;
      final pos = Offset(
        center.dx + math.cos(angle) * dotR,
        center.dy + math.sin(angle) * dotR,
      );

      final tickStart = Offset(
        center.dx + math.cos(angle) * (outerR - 4),
        center.dy + math.sin(angle) * (outerR - 4),
      );
      final tickEnd = Offset(
        center.dx + math.cos(angle) * outerR,
        center.dy + math.sin(angle) * outerR,
      );
      canvas.drawLine(
        tickStart,
        tickEnd,
        Paint()
          ..color = isSelected ? accent : ringColor
          ..strokeWidth = isSelected ? 2.0 : 0.9,
      );

      if (isSelected) {
        canvas.drawCircle(
          pos,
          8.5,
          Paint()..color = accent.withValues(alpha: 0.18),
        );
      }

      canvas.drawCircle(
        pos,
        isSelected ? 4.2 : (isCurrent ? 3.5 : 2.5),
        Paint()
          ..color = isSelected || isCurrent
              ? accent
              : (collected
                    ? (isDark ? Colors.white70 : Colors.black54)
                    : (isDark ? Colors.white24 : Colors.black26)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SolarWheelPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.currentIndex != currentIndex ||
        oldDelegate.accent != accent ||
        oldDelegate.isDark != isDark ||
        oldDelegate.unlockedIds.length != unlockedIds.length;
  }
}

class _MoonObservationSheet extends ConsumerWidget {
  const _MoonObservationSheet({required this.almanac});

  final AlmanacSnapshot almanac;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = SeasonPalette.of(almanac.season, isDark);
    final unlocked = ref.watch(unlockedSpecimensProvider);
    final moon = almanac.moon;

    return _sheetFrame(
      context: context,
      maxHeightFactor: 0.72,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 84,
              height: 84,
              child: CustomPaint(
                painter: MoonPhasePainter(
                  fraction: moon.fraction,
                  litColor: isDark
                      ? const Color(0xFFF3EFE6)
                      : const Color(0xFF2B2B2B),
                  shadowColor: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.06),
                  ringColor: isDark
                      ? Colors.white.withValues(alpha: 0.24)
                      : Colors.black.withValues(alpha: 0.2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              moon.phase.name,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${moon.phase.english} · 月龄 ${moon.ageDays.toStringAsFixed(1)} 日 · 照度 ${moon.illuminationPercent}%',
              style: theme.textTheme.labelSmall?.copyWith(
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              moon.phase.poem,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.6,
                color: isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondaryLight,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final phase in kMoonPhases)
                  Column(
                    children: [
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: CustomPaint(
                          painter: MoonPhasePainter(
                            fraction: phase.index / 8.0,
                            litColor: phase.index == moon.phase.index
                                ? palette.accent
                                : (unlocked.containsKey(phase.id)
                                      ? (isDark
                                            ? Colors.white70
                                            : Colors.black87)
                                      : (isDark
                                            ? Colors.white24
                                            : Colors.black26)),
                            shadowColor: isDark
                                ? Colors.white.withValues(alpha: 0.04)
                                : Colors.black.withValues(alpha: 0.04),
                            ringColor: phase.index == moon.phase.index
                                ? palette.accent
                                : (isDark ? Colors.white24 : Colors.black26),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        phase.name[0],
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          fontWeight: phase.index == moon.phase.index
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: phase.index == moon.phase.index
                              ? palette.accent
                              : (isDark
                                    ? AppColors.textTertiaryDark
                                    : AppColors.textTertiaryLight),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonalCapsuleSheet extends ConsumerStatefulWidget {
  const _SeasonalCapsuleSheet({required this.almanac});

  final AlmanacSnapshot almanac;

  @override
  ConsumerState<_SeasonalCapsuleSheet> createState() =>
      _SeasonalCapsuleSheetState();
}

class _SeasonalCapsuleSheetState extends ConsumerState<_SeasonalCapsuleSheet> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(seasonalCapsulesProvider);
    final currentId = '$kCapsuleEventPrefix${widget.almanac.season.name}';
    for (final note in existing) {
      if (note.id == currentId) {
        _controller.text = note.subtitle;
        break;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(curiosityControllerProvider)
          .saveSeasonalNote(season: widget.almanac.season, note: text);
      if (mounted) {
        HapticFeedback.mediumImpact();
        Navigator.pop(context);
        showAppToast(
          '已用火漆封好这张「${widget.almanac.season.label}笺」',
          context: context,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = SeasonPalette.of(widget.almanac.season, isDark);
    final capsules = ref.watch(seasonalCapsulesProvider);

    return _sheetFrame(
      context: context,
      maxHeightFactor: 0.78,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '折角寄语 · ${widget.almanac.season.label}笺',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                VermilionChopSeal(
                  character: widget.almanac.season.label,
                  color: palette.seal,
                  size: 22,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '折起一页纸角，给下个季节的自己留一句话。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: isDark
                    ? AppColors.textTertiaryDark
                    : AppColors.textTertiaryLight,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _controller,
              maxLines: 3,
              maxLength: 120,
              decoration: InputDecoration(
                hintText: '写下此刻窗外的风、正在读的句子，或想记住的心情…',
                filled: true,
                fillColor: isDark ? AppColors.inkCard : AppColors.canvas,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderDark
                        : AppColors.borderLight,
                    width: 0.6,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: isDark
                        ? AppColors.borderDark
                        : AppColors.borderLight,
                    width: 0.6,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: palette.accent, width: 0.9),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.seal,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('火漆封存'),
              ),
            ),
            if (capsules.isNotEmpty) ...[
              const SizedBox(height: 16),
              Divider(
                height: 0.5,
                color: isDark ? AppColors.dividerDark : AppColors.dividerLight,
              ),
              const SizedBox(height: 12),
              Text(
                '已封存的季节纸条',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final note in capsules)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: isDark ? AppColors.inkCard : AppColors.canvas,
                    border: Border.all(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                      width: 0.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            note.title,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: palette.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _formatDate(note.createdAt),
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
                        note.subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

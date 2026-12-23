import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

String monogram(String name) {
  final t = name.trim();
  if (t.isEmpty) return '·';
  final first = String.fromCharCode(t.runes.first);
  // Keep CJK as-is; latin uppercased.
  return first.toUpperCase();
}

Color avatarPlate(String seed) {
  final plates = AppColors.avatarPlates;
  var h = 0;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return plates[h % plates.length];
}

class MonogramAvatar extends StatelessWidget {
  const MonogramAvatar({
    super.key,
    required this.label,
    this.size = 36,
    this.seed,
    this.filled = true,
  });

  final String label;
  final double size;
  final String? seed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textStyle = TextStyle(
      color: filled
          ? Colors.white
          : (isDark
                ? AppColors.textTertiaryDark
                : AppColors.textTertiaryLight),
      fontSize: size * 0.38,
      fontWeight: FontWeight.w600,
      height: 1,
      letterSpacing: -0.2,
    );

    // 未选中态（底栏 ME tab）只留一个三级灰色首字母，无底无描边，
    // 与其它 tab 图标的 textTertiary 灰保持一致。
    if (!filled) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(child: Text(monogram(label), style: textStyle)),
      );
    }

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: avatarPlate(seed ?? label),
      ),
      child: Text(monogram(label), style: textStyle),
    );
  }
}

import 'package:flutter/material.dart';

/// Empose 风格设计令牌：米白底、暖黑文字、勃艮第强调、取景浮层暖深灰。
abstract final class Tone {
  /// 页面背景（暖米白）
  static const cream = Color(0xFFF4F0EB);

  /// 卡片 / 次级底色（浅一阶奶油色）
  static const card = Color(0xFFEAE4DD);

  /// 正文（暖黑）
  static const text = Color(0xFF1C1A18);

  /// 强调色（勃艮第酒红），只用于选中态、主按钮、收藏
  static const burgundy = Color(0xFF6B2235);

  /// 取景页浮层底色（半透明暖深灰）
  static const veil = Color(0xCC38332D);

  /// 浮层内的次级底色
  static const veilSoft = Color(0x24FFFFFF);

  /// 浮层上的选中描边（暖浅粉）
  static const veilEdge = Color(0xFFE9D6CC);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Tone.burgundy,
    primary: Tone.burgundy,
    onPrimary: const Color(0xFFFBF8F4),
    surface: Tone.cream,
    onSurface: Tone.text,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tone.cream,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 28),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      color: Tone.card,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Tone.text,
      contentTextStyle: TextStyle(color: Tone.cream, fontSize: 14),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

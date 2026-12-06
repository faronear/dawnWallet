import 'package:flutter/material.dart';

/// 品牌渐变背景（老板 2026-12-06：wizard 同款效果覆盖所有页面）——
/// 电蓝 → 金（design/ DAWN 冷光色系，左上到右下，暖金收尾）。
///
/// 用法：包在页面 Scaffold 的 body 外层，或直接作为 body：
/// ```dart
/// body: BrandGradientBackground(child: SafeArea(...))
/// ```
/// 页面 Scaffold 需透明背景（`backgroundColor: Colors.transparent`），
/// 否则不透明底色会盖住渐变。
class BrandGradientBackground extends StatelessWidget {
  const BrandGradientBackground({super.key, required this.child});

  final Widget child;

  static const BoxDecoration decoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFE3A82B), Color(0xFF2E6BFF)],
    ),
  );

  @override
  Widget build(BuildContext context) =>
      Container(decoration: decoration, child: child);
}

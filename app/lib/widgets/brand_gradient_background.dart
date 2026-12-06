import 'package:flutter/material.dart';

/// 品牌渐变背景（老板 2026-12-06：wizard 同款效果覆盖所有页面）。
///
/// 配色 v2「日出海岸」（老板 2026-12-06 复验选定）：琥珀金 → 亮青 → 电蓝。
/// 金色回归但无浊色：旧版金蓝直连是近互补对（RGB 插值穿色轮中心必出灰褐
/// 浊色），本版中段插亮青过渡站——青与金是黄金组合（color harmony），
/// 插值路径贴着色轮高亮边缘走（高亮度、高饱和），全程明快不浑浊。
/// 整体读感是「日出海岸」：暖金晨光过渡到冷蓝海面，契合 DAWN（黎明）叙事。
class BrandGradientBackground extends StatelessWidget {
  const BrandGradientBackground({super.key, required this.child});

  final Widget child;

  /// 品牌电光蓝（渐变收尾色；选中高亮等单色场景引用同一常量，保证同源）。
  static const Color electricBlue = Color(0xFF2E6BFF);

  static const BoxDecoration decoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: [0.0, 0.48, 1.0],
      colors: [
        Color(0xFFFFB930), // 琥珀金（起点，饱和亮金）
        Color(0xFF7BD0E8), // 亮青过渡（金↔蓝的和声桥，防互补浊色）
        electricBlue, // 电光蓝收尾
      ],
    ),
  );

  @override
  Widget build(BuildContext context) =>
      Container(decoration: decoration, child: child);
}

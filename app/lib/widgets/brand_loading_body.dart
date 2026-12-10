import 'package:flutter/material.dart';

import '../brand_logo.dart';
import 'brand_gradient_background.dart';

/// 启动/加载占位：标准金蓝渐变背景 + 旋转 Logo + 小字进度说明
///（启动门与资产页加载共用；Logo 提到中心之上，老板 2026-12-09：
/// 视线在屏幕上方，正中显得偏下——各加载页必须复用本组件避免跳位）。
class BrandLoadingBody extends StatelessWidget {
  const BrandLoadingBody({super.key, this.text});

  /// Logo 下方的小字说明（正在做什么），避免长时间加载让用户干等。
  final String? text;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BrandGradientBackground.decoration,
      // -0.3 ≈ 屏幕 35% 高度处，比正中高 15%
      child: Align(
        alignment: const Alignment(0, -0.3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SpinningBrandLogo(size: 96),
            if (text != null) ...[
              const SizedBox(height: 16),
              Text(
                text!,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                  // 无 Scaffold/Material 祖先的页面（资产页加载态）须显式
                  // 去掉 MaterialApp 兜底样式的黄色双下划线
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

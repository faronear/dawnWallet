import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// 弹层左上角的关闭圆钮（老板 2026-10-24；2026-12-11 从右上角移到左上，
/// 与通常的返回箭头同方位）：圆形淡灰底 + 关闭图标，与标题行水平对齐。
/// 各底部弹层（选项/阅后即焚/通道/成员/About 等）标题行左上角各挂
/// 一个——弹层本就支持下滑/点外部关闭，这个钮给鼠标用户一个明确的可见出口
/// （桌面端没有下滑手势）。
///
/// 放置方式：**不要**把它 Positioned 到标题行的小 Stack 上再用负偏移往角上推
/// ——超出那个 Stack 布局盒的部分不参与命中测试（RenderBox.hitTest 先按自身
/// size 过滤），看着贴在圆弧角、实际只有标题行高度那一条能点、悬停也不变手型
/// （老板 2026-12-12 反馈，einz 同问题同修法）。统一用 [SheetFrame] 包住整个
/// 弹层内容。点按 = `Navigator.pop`。
class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context)!.close,
      excludeSemantics: true,
      child: IconButton(
        // 圆形淡灰底（与「添加秘境」等淡灰大按钮同色系）
        style: IconButton.styleFrom(
          backgroundColor: Colors.black.withValues(alpha: 0.05),
          shape: const CircleBorder(),
        ),
        // 32×32 圆形背景/可点区（老板 2026-12-07：回到原尺寸看效果）
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: EdgeInsets.zero,
        iconSize: 18,
        color: Theme.of(context).colorScheme.outline,
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }
}

/// 弹层内容 + 左上角关闭圆钮（[SheetCloseButton]）（einz 同款，2026-12-12 移植）。
///
/// 圆钮必须与**整块弹层内容**同处一个 Stack：这样 Stack 的布局盒 = 整个弹层，
/// 圆钮完整落在盒内，命中测试才完整。把负偏移钉在标题行那个小 Stack 上时，
/// 超出部分既不亮手型也点不到（老板 2026-12-12）。
///
/// 用法：`SheetFrame(child: SafeArea(...))`（或包住弹层最外层 Padding）——
/// 内容自己的内边距留在 child 里，圆钮按弹层左缘 6 / 顶缘 4 定位。
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.child,
    this.closeButton,
    this.topRight,
  });

  final Widget child;

  /// 替换默认关闭钮（如转账弹层广播 busy 期间要套 IgnorePointer/Opacity）。
  final Widget? closeButton;

  /// 右上角按钮槽位（如币种弹层的更多菜单钮）：钉在弹层右上角
  /// （距右缘 6 / 顶缘 4），与关闭钮同款定位，命中盒完整落在弹层内。
  final Widget? topRight;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          left: 6,
          top: 4,
          child: closeButton ?? const SheetCloseButton(),
        ),
        if (topRight != null) Positioned(right: 6, top: 4, child: topRight!),
      ],
    );
  }
}

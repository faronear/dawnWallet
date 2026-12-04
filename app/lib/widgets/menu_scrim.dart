import 'package:flutter/material.dart';

/// 主菜单弹出时给原页面盖一层蒙版（与弹窗/弹层同款观感，老板 2026-12-04）。
///
/// 关键：蒙版必须放在**页面子树的最外层**，而菜单是 Navigator 另推的 route、
/// 位于页面 Overlay 条目之上——所以菜单本身不会被压暗，只有原页面变暗。
/// 这里只做视觉，不改变 Overlay 条目的顺序（通知条若存在仍在最上方）。
class MenuScrim extends StatelessWidget {
  const MenuScrim({
    super.key,
    required this.visible,
    required this.child,
  });

  /// 菜单是否打开。
  final bool visible;

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          child,
          // 常驻树上、只动画透明度——if (visible) 直接插拔会瞬间跳变，晃眼。
          // 菜单 route 自身的进出场约 150~300ms，这里用 150ms 渐变与弹层观感接近。
          Positioned.fill(
            child: IgnorePointer(
              // 收起时（opacity=0）不能继续吃掉页面点击。
              ignoring: !visible,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeInOut,
                child: const ColoredBox(color: Colors.black54),
              ),
            ),
          ),
        ],
      );
}

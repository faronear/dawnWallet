/// 点输入区外任意处收起软键盘（老板 2026-12-22）：
/// 所有带输入框的页面（向导页 / 锁屏页 / 转账弹层 / 各类输入弹窗）共用。
/// 挂在根部 MaterialApp.builder 一次，覆盖所有路由（含二级页、弹窗、弹层），
/// 不必每页各挂一份。
library;

import 'package:flutter/material.dart';

/// 用 [HitTestBehavior.translucent] 让本层参与命中测试但不拦截子节点——
/// 输入框、按钮、拖拽、滚动照常接收手势；只有「没人接」的点按才落到 onTap
/// 收键盘。这样点输入框/按钮不会误收键盘，点空白处/上半部分界面才收。
class DismissKeyboard extends StatelessWidget {
  const DismissKeyboard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      // 用 primaryFocus 而非 FocusScope.of(context)：本组件在根部，后者的
      // scope 是根 scope，unfocus 对根 scope 是 no-op（见 focus_manager.dart
      // unfocus()：enclosingScope==null 直接 return）；primaryFocus 才是当前
      // 真正持有焦点的输入框，unfocus 它才能把键盘收起。
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}

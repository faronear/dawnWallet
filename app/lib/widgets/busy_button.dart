import 'package:flutter/material.dart';

/// 耗时提交按钮的等待态（老板 2026-12-11）：busy 时把文字换成旋转图标，
/// 等待结束（进入下一步或报错复位）后恢复文字。busy 期间禁用点击，
/// 防重入；按钮宽度由全局主题的 minimumSize（96×50）兜底，不会塌陷。
class BusyFilledButton extends StatelessWidget {
  const BusyFilledButton({
    super.key,
    required this.busy,
    required this.label,
    this.onPressed,
    this.style,
  });

  final bool busy;
  final String label;
  final VoidCallback? onPressed;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: style,
      child: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : Text(label),
    );
  }
}

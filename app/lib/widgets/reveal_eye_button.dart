import 'dart:async';

import 'package:flutter/material.dart';

/// 密码/安全码输入框「小眼睛」：点按显示明文若干秒后自动回暗码，长按则一直显示到松开。
///
/// 小眼睛是**动作**而非状态开关（2026-12-31，同 einz）：图标恒为「睁眼」，
/// 正在查看时高亮为输入框聚焦描边的同款蓝色
///（取自 [InputDecorationTheme.focusedBorder]），恢复暗码即回默认灰。
/// 明暗态由调用方持有（[revealed]），以便同时驱动 `obscureText` 与自适应行数。
/// 外层 [GestureDetector] 的长按与 [IconButton] 的 TapGestureRecognizer 在同一
/// gesture arena 互斥：长按成立时不会触发点按定时器。
///
/// 注意：币种详情弹层控制币种显示/隐藏的小眼睛不是密码显隐，仍用开/关状态图标，
/// 不走本组件（见 coin_sheet.dart 的 `_visibilityEyeButton`）。
class RevealEyeButton extends StatefulWidget {
  const RevealEyeButton({
    super.key,
    required this.revealed,
    required this.onRevealChanged,
    this.focusNode,
    this.semanticLabel,
    this.revealDuration = const Duration(seconds: 3),
  });

  final bool revealed;
  final ValueChanged<bool> onRevealChanged;

  /// 传 `skipTraversal: true` 的焦点节点，桌面 TAB 输入不被小眼睛打断。
  final FocusNode? focusNode;
  final String? semanticLabel;
  final Duration revealDuration;

  @override
  State<RevealEyeButton> createState() => _RevealEyeButtonState();
}

class _RevealEyeButtonState extends State<RevealEyeButton> {
  Timer? _timer;
  bool _holding = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _peek() {
    _timer?.cancel();
    widget.onRevealChanged(true);
    _timer = Timer(widget.revealDuration, () {
      if (mounted && !_holding) widget.onRevealChanged(false);
    });
  }

  void _startHold() {
    _timer?.cancel();
    _holding = true;
    widget.onRevealChanged(true);
  }

  void _endHold() {
    if (!_holding) return;
    _holding = false;
    widget.onRevealChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final focusBorder = theme.inputDecorationTheme.focusedBorder;
    final activeBlue = focusBorder is OutlineInputBorder
        ? focusBorder.borderSide.color
        : theme.colorScheme.primary;
    return GestureDetector(
      onLongPressStart: (_) => _startHold(),
      onLongPressEnd: (_) => _endHold(),
      onLongPressCancel: _endHold,
      child: IconButton(
        focusNode: widget.focusNode,
        tooltip: '',
        // 恒「睁眼」表示动作；查看中用聚焦边框蓝高亮，一眼看出明文可见
        color: widget.revealed ? activeBlue : null,
        icon: Icon(Icons.visibility, semanticLabel: widget.semanticLabel),
        onPressed: _peek,
      ),
    );
  }
}

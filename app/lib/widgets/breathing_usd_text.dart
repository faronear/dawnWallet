/// 美元单价/资产估值查询中的呼吸变色（资产卡与币种弹层共用唯一实现，
/// 老板 2026-12-25：所有查询数据遵守同一规则）。
///
/// TweenAnimationBuilder 驱动 sin 呼吸：基准色 ↔ 35% 透明往复，900ms/轮；
/// 不改文字内容/字号/行高，布局零位移。循环计数 _breathCycle 每轮在
/// 1↔2 之间切换让 tween.end 变化，动画才能连续重启（end 恒为 1 会定格）。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

class BreathingUsdText extends StatefulWidget {
  const BreathingUsdText({
    super.key,
    required this.text,
    required this.baseColor,
    this.textAlign,
    this.fontSize = 11,
    this.fontWeight,
    this.animate = true,
  });

  final String text;
  final Color baseColor;
  final TextAlign? textAlign;
  final double fontSize;
  final FontWeight? fontWeight;
  final bool animate;

  @override
  State<BreathingUsdText> createState() => _BreathingUsdTextState();
}

class _BreathingUsdTextState extends State<BreathingUsdText> {
  int _breathCycle = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return Text(
        widget.text,
        textAlign: widget.textAlign,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: widget.fontSize,
          fontWeight: widget.fontWeight,
          color: widget.baseColor,
        ),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: _breathCycle.isEven ? 0 : 1,
        end: _breathCycle.isEven ? 1 : 2,
      ),
      key: ValueKey(_breathCycle),
      duration: const Duration(milliseconds: 900),
      builder: (context, t, _) {
        final breath = 0.5 - 0.5 * math.cos(t * 2 * math.pi);
        return Text(
          widget.text,
          textAlign: widget.textAlign,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: widget.fontSize,
            fontWeight: widget.fontWeight,
            color: Color.lerp(
              widget.baseColor,
              widget.baseColor.withValues(alpha: 0.35),
              breath,
            ),
          ),
        );
      },
      onEnd: () {
        if (mounted) setState(() => _breathCycle++);
      },
    );
  }
}

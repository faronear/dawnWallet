/// 单行文本：放不下时在**中间**省略，保留首尾（老板 2026-12-07）。
///
/// 地址这类文本的首尾更有辨识度（`0x`/`0:`/`bc1` 前缀、尾部 hex 校验位），
/// 末位省略会把尾部整段吞掉，所以按可用宽度二分出能放下的头+尾。
library;

import 'package:flutter/material.dart';

class MiddleEllipsisText extends StatelessWidget {
  const MiddleEllipsisText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    // 必须和 Text 自身的取样式一致：Text 会把 style 合并到 DefaultTextStyle，
    // 只传 style（如 monospace 的 fontFamily）时字体大小/字重仍来自上层。
    // 用不合并的样式量宽会偏窄，运行时尾部就被 RenderParagraph 裁掉一两个字。
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final display = constraints.maxWidth.isFinite
            ? _elideMiddle(
                text,
                effectiveStyle,
                // RenderParagraph 把字宽向上取整到整像素，留 2px 防 resize 时
                // 测量宽度与实际排版差一两像素把尾部吃掉。
                constraints.maxWidth > 2 ? constraints.maxWidth - 2 : 0,
                MediaQuery.textScalerOf(context),
                Directionality.of(context),
              )
            : text;
        return Text(display,
            maxLines: 1, softWrap: false, style: effectiveStyle);
      },
    );
  }

  /// 返回首+尾+中间省略号的版本；整串放得下就原样返回。
  static String _elideMiddle(
    String text,
    TextStyle style,
    double maxWidth,
    TextScaler textScaler,
    TextDirection textDirection,
  ) {
    double widthOf(String candidate) {
      final painter = TextPainter(
        text: TextSpan(text: candidate, style: style),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      // RenderParagraph 的排版宽度按整像素向上取整，测量也照此保守计算
      final width = painter.width.ceil().toDouble();
      painter.dispose();
      return width;
    }

    if (widthOf(text) <= maxWidth) return text;

    const ellipsis = '…';
    // 二分「保留的总字符数」；头多留一个字符（前缀比中段更有辨识度）
    var low = 0;
    var high = text.length - 1;
    var best = ellipsis;
    while (low <= high) {
      final keep = (low + high) ~/ 2;
      final headLength = (keep + 1) ~/ 2;
      final tailLength = keep - headLength;
      final candidate = headLength == 0
          ? ellipsis + text.substring(text.length - tailLength)
          : text.substring(0, headLength) +
              ellipsis +
              (tailLength == 0 ? '' : text.substring(text.length - tailLength));
      if (widthOf(candidate) <= maxWidth) {
        best = candidate;
        low = keep + 1;
      } else {
        high = keep - 1;
      }
    }
    return best;
  }
}

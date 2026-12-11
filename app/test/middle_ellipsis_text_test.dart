import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/widgets/middle_ellipsis_text.dart';

/// 中间省略组件（地址行用）：放得下就原样，放不下则保留首尾、中间省略。
void main() {
  const rawTonAddress =
      '0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9';

  Future<String> renderAt(WidgetTester tester, String text, double width) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: MiddleEllipsisText(text, style: const TextStyle(fontSize: 12)),
          ),
        ),
      ),
    ));
    return tester.widget<Text>(find.byType(Text)).data!;
  }

  testWidgets('宽度够时原样显示，不加省略号', (tester) async {
    // 测试画布宽 800，长地址本身放不下；用短串验证「放得下就不省略」
    final shown = await renderAt(tester, '0x1234', 2000);
    expect(shown, '0x1234');
  });

  testWidgets('宽度不够时中间省略，首尾都保留', (tester) async {
    final shown = await renderAt(tester, rawTonAddress, 140);
    expect(shown, contains('…'));
    expect(shown, isNot(rawTonAddress));
    // 首（0: + 若干 hex）与尾（若干 hex）都要露出来
    expect(shown, startsWith('0:'));
    expect(shown, endsWith(rawTonAddress.substring(rawTonAddress.length - 4)));
    // 省略号在中间而不是末尾
    expect(shown.indexOf('…'), greaterThan(0));
    expect(shown.indexOf('…'), lessThan(shown.length - 1));
  });

  testWidgets('极窄宽度也不崩：至少还能显示省略号', (tester) async {
    final shown = await renderAt(tester, rawTonAddress, 8);
    expect(shown, contains('…'));
  });

  testWidgets('连续 resize 变窄：末尾字符始终不被裁掉', (tester) async {
    Widget frame(double width) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: MiddleEllipsisText(rawTonAddress,
                    style: const TextStyle(fontSize: 12)),
              ),
            ),
          ),
        );

    for (final width in [160.0, 140.0, 120.0, 100.0, 90.0]) {
      await tester.pumpWidget(frame(width));
      await tester.pumpAndSettle();
      final shown = tester.widget<Text>(find.byType(Text)).data!;
      // 省略号后面必须还有字符（尾部没被整段吃掉）
      expect(shown.indexOf('…'), lessThan(shown.length - 1),
          reason: 'width=$width, shown=$shown');
      expect(shown, endsWith(rawTonAddress.substring(rawTonAddress.length - 2)),
          reason: 'width=$width, shown=$shown');
      // 排版宽度必须落在可用宽度内（否则末尾会被 RenderParagraph 裁掉）
      final painter = TextPainter(
        text: TextSpan(text: shown, style: const TextStyle(fontSize: 12)),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      expect(painter.width.ceil(), lessThanOrEqualTo(width),
          reason: 'width=$width, shown=$shown');
      painter.dispose();
    }
  });
}

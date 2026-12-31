import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/widgets/reveal_eye_button.dart';

void main() {
  Widget pumpButton(WidgetTester tester) {
    var revealed = false;
    return MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) {
          return Scaffold(
            body: Center(
              child: TextField(
                obscureText: !revealed,
                decoration: InputDecoration(
                  suffixIcon: RevealEyeButton(
                    revealed: revealed,
                    onRevealChanged: (value) => setState(() => revealed = value),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  bool isRevealed(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).obscureText == false;

  Color? eyeColor(WidgetTester tester) => tester
      .widget<IconButton>(find.ancestor(
        of: find.byIcon(Icons.visibility),
        matching: find.byType(IconButton),
      ))
      .color;

  Color expectedBlue(WidgetTester tester) {
    final theme = Theme.of(tester.element(find.byType(MaterialApp)));
    final border = theme.inputDecorationTheme.focusedBorder;
    return border is OutlineInputBorder
        ? border.borderSide.color
        : theme.colorScheme.primary;
  }

  testWidgets('小眼睛恒睁眼；点按高亮 3 秒后自动回暗码并恢复灰色', (tester) async {
    await tester.pumpWidget(pumpButton(tester));
    expect(isRevealed(tester), isFalse);
    expect(eyeColor(tester), isNull, reason: '未查看时图标用默认灰');

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(isRevealed(tester), isTrue);
    expect(eyeColor(tester), expectedBlue(tester), reason: '查看中高亮为边框蓝');

    await tester.pump(const Duration(seconds: 2, milliseconds: 999));
    expect(isRevealed(tester), isTrue);

    await tester.pump(const Duration(milliseconds: 1));
    expect(isRevealed(tester), isFalse, reason: '3 秒到自动回暗码');
    expect(eyeColor(tester), isNull, reason: '回暗码后恢复灰色');
  });

  testWidgets('长按：一直高亮显示到松开，松开后不残留点按定时器', (tester) async {
    await tester.pumpWidget(pumpButton(tester));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.visibility)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(isRevealed(tester), isTrue, reason: '长按开始即显示明文');
    expect(eyeColor(tester), expectedBlue(tester));

    await tester.pump(const Duration(seconds: 5));
    expect(isRevealed(tester), isTrue, reason: '长按期间不得自动回暗码');
    expect(eyeColor(tester), expectedBlue(tester));

    await gesture.up();
    await tester.pump();
    expect(isRevealed(tester), isFalse, reason: '松手立即回暗码');
    expect(eyeColor(tester), isNull);

    await tester.pump(const Duration(seconds: 4));
    expect(isRevealed(tester), isFalse, reason: '松手后不应再触发点按显示');
  });
}

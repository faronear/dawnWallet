// 点输入区外收键盘（老板 2026-12-22）：根部 DismissKeyboard 用 translucent
// onTap 让 primaryFocus 失焦。锁行为：点空白收键盘、点输入框不收（焦点仍在）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/widgets/dismiss_keyboard.dart';

void main() {
  testWidgets('点空白处收起键盘，点输入框本身不收', (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: DismissKeyboard(
          child: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: focusNode),
                const Expanded(
                  child: SizedBox.expand(key: Key('blank-area')),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // 聚焦输入框（模拟键盘弹出）
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue, reason: '点输入框应聚焦');

    // 点输入框本身：translucent 不抢子节点手势，焦点保持
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue, reason: '点输入框不应被 DismissKeyboard 收掉');

    // 点下方空白区：焦点失焦，键盘收起
    // SizedBox.expand 没有自己的命中渲染，但 translucent 的 DismissKeyboard
    // 会接住这一按（warnIfMissed 关掉 finder 的命中告警）。
    await tester.tap(
      find.byKey(const Key('blank-area')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(focusNode.hasFocus, isFalse, reason: '点空白区应收起键盘');
  });
}

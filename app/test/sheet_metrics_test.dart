// 弹层最高高度回归（老板 2026-12-21）：
// 统一入口 showDawnBottomSheet 的 maxHeight 必须随窗口尺寸实时重算——
// 桌面窗口 resize 压缩后若沿用打开瞬间的旧上限，高弹层会顶到窗口顶部，
// 关闭按钮压在 iPhone XR 的系统时间上点不到。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/widgets/sheet_metrics.dart';

Widget _app(Widget home) => MaterialApp(home: home);

Future<void> _openTallSheet(WidgetTester tester, {required double height}) async {
  await tester.pumpWidget(_app(Scaffold(
    body: Builder(
      builder: (ctx) => TextButton(
        onPressed: () => showDawnBottomSheet<void>(
          context: ctx,
          builder: (_) => SizedBox(key: const Key('sheet'), height: height),
        ),
        child: const Text('开'),
      ),
    ),
  )));
  await tester.tap(find.text('开'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窗口压矮后高弹层随之收窄，不顶到顶栏', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openTallSheet(tester, height: 1200);
    // 高内容被封顶在 kSheetMaxHeight(900, 0)，顶部正好留出顶栏 + 8
    expect(
      tester.getTopLeft(find.byKey(const Key('sheet'))).dy,
      closeTo(kToolbarHeight + 8, 0.5),
      reason: '高窗口下弹层顶边应贴在顶栏下方',
    );

    // 压矮窗口：maxHeight 必须按新 MediaQuery 重算，仍只盖币种列表
    tester.view.physicalSize = const Size(800, 500);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const Key('sheet'))).dy,
      closeTo(kToolbarHeight + 8, 0.5),
      reason: 'resize 后仍要留出顶栏，不能用打开瞬间的旧上限',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('内容矮时弹层贴合内容，不撑满', (tester) async {
    await _openTallSheet(tester, height: 120);
    expect(tester.getSize(find.byKey(const Key('sheet'))).height, 120);
  });
}

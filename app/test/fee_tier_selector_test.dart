// 手续费档位选择器（2026-12-13 框架）：通用组件，BTC 先用，EVM/TON 将来
// 直接复用。这里只锁行为：三档渲染、点击回调、detail 显示与禁用态。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/fee_tier.dart';
import 'package:dawn_wallet/widgets/fee_tier_selector.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

const _options = [
  FeeTierOption(tier: FeeTier.slow, label: '慢', detail: '2 sat/vB'),
  FeeTierOption(tier: FeeTier.normal, label: '标准', detail: '5 sat/vB'),
  FeeTierOption(tier: FeeTier.fast, label: '快'),
];

void main() {
  testWidgets('三档都渲染，detail 只在有值时出现', (tester) async {
    await tester.pumpWidget(_wrap(FeeTierSelector(
      options: _options,
      selected: FeeTier.normal,
      onChanged: (_) {},
    )));

    expect(find.text('慢'), findsOneWidget);
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('快'), findsOneWidget);
    expect(find.text('2 sat/vB'), findsOneWidget);
    expect(find.text('5 sat/vB'), findsOneWidget);
  });

  testWidgets('点另一档回传对应 FeeTier', (tester) async {
    final picked = <FeeTier>[];
    await tester.pumpWidget(_wrap(FeeTierSelector(
      options: _options,
      selected: FeeTier.normal,
      onChanged: picked.add,
    )));

    await tester.tap(find.text('快'));
    await tester.pumpAndSettle();
    expect(picked, [FeeTier.fast]);
  });

  testWidgets('enabled=false 时点击不回调', (tester) async {
    final picked = <FeeTier>[];
    await tester.pumpWidget(_wrap(FeeTierSelector(
      options: _options,
      selected: FeeTier.normal,
      onChanged: picked.add,
      enabled: false,
    )));

    await tester.tap(find.text('快'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
  });
}

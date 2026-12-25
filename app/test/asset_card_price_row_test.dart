// 资产卡第三行对齐回归（2026-12-24）：左=「现价」胶囊+单价，右=资产估值。
// 用 Spacer + Flexible(loose) 会让估值紧贴单价、与余额右缘错位；
// 必须左组 Expanded + 右组 Expanded(textAlign.right) 才能把估值推到卡片右缘。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('资产估值右缘与余额右缘对齐，现价胶囊与第二行文字左缘对齐',
      (tester) async {
    const iconSize = 40.0;
    const iconGap = 12.0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [Spacer(), Text('123.456', style: TextStyle(fontSize: 16))],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    flex: 2,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        SizedBox(width: iconSize + iconGap),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: const Text('现价'),
                        ),
                        const SizedBox(width: 5),
                        Flexible(child: Text(r'$61,728.50')),
                      ],
                    ),
                  ),
                  const Expanded(
                    flex: 1,
                    child: Text(
                      r'$153,950.00',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ));

    final balanceRight = tester.getRect(find.text('123.456')).right;
    final valuationRight = tester.getRect(find.text(r'$153,950.00')).right;
    expect(valuationRight, balanceRight, reason: '资产估值须与余额右缘对齐');

    final badgeLeft = tester
        .getRect(find.ancestor(
          of: find.text('现价'),
          matching: find.byType(Container),
        ).first)
        .left;
    expect(badgeLeft, 16 + iconSize + iconGap, reason: '胶囊须与文字左缘对齐');
  });
}

// 读屏语义回归：图标按钮去掉 excludeSemantics 后必须仍是「有标签 + 可点击」
// 的同一个 Semantics 节点（曾因 excludeSemantics:true 丢失 tap action）。
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/sheet_close_button.dart';

void main() {
  testWidgets('关闭圆钮：读屏节点有标签且有 tap 动作', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const Scaffold(body: Center(child: SheetCloseButton())),
    ));
    final node = tester.getSemantics(find.byIcon(Icons.close));
    expect(node.label, '关闭');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });
}

// 钱包向导 widget 测试（2026-12-03）：创建流主路径 + 导入流非法助记词拦截。
//
// WalletStore 走 SecureStore → flutter_secure_storage 在测试环境抛
// UnsupportedError → SecureStore.read 捕获返回 null → 空账户。
// 但 saveAccount 的写路径在测试环境会抛（UnsupportedError 未被 write 捕获），
// 故完成路径的断言只到「校验与页面流转」，落盘由真机验证。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:einz/data/local_database.dart';
import 'package:einz/wallet/wallet_core.dart';
import 'package:einz/wallet/wallet_wizard.dart';

LocalDatabase _testDb() => LocalDatabase.forTesting(NativeDatabase.memory());

void main() {
  testWidgets('创建流：入口 → 展示助记词 → 勾选备份 → 抄写确认 → 命名', (tester) async {
    // doneId 在测试环境不会被设置（Keychain 缺失，saveAccount 抛 UnsupportedError）
    // ignore: unused_local_variable
    String? doneId;
    await tester.pumpWidget(MaterialApp(
      home: WalletWizard(onDone: (id) => doneId = id, db: _testDb()),
    ));

    // 入口页两张卡
    expect(find.text('创建新钱包'), findsOneWidget);
    expect(find.text('导入已有钱包'), findsOneWidget);

    await tester.tap(find.text('创建新钱包'));
    await tester.pumpAndSettle();

    // 展示页出现 12 词助记词 + 备份勾选；先抓下助记词（确认页不再显示）
    expect(find.text('备份助记词'), findsOneWidget);
    final rich = tester.widgetList<RichText>(find.byType(RichText)).where(
        (w) => w.text.toPlainText().trim().split(' ').length == 12);
    expect(rich, isNotEmpty);
    final mnemonic = rich.first.text.toPlainText().trim();
    expect(validateMnemonic(mnemonic), isTrue);
    await tester.tap(find.text('我已抄写并确认备份'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // 确认页：粘贴回去
    expect(find.text('确认助记词'), findsOneWidget);
    await tester.enterText(find.byType(TextField), mnemonic);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // 命名页
    expect(find.text('命名账户'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '测试钱包');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    // 落盘在测试环境不可用（Keychain 缺失），不要求 doneId 被设置
  });

  testWidgets('导入流：非法助记词不放行', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    await tester.tap(find.text('导入已有钱包'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'not a valid mnemonic');
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('助记词不合法，请检查拼写与顺序'), findsOneWidget);
    // 仍停在导入页
    expect(find.text('导入助记词'), findsOneWidget);
  });
}

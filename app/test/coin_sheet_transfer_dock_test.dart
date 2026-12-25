// 底部「转账」标签始终可点（老板 2026-12-25）：已在转账 tab 时与「发送」
// 同源，条件不足则立即在各不足条目上标红报错；发送钮仍按 _canSend 灰禁。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/coin_sheet_draft_store.dart';
import 'package:dawn_wallet/wallet/coin_sheet_runtime_store.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

void main() {
  setUp(() {
    CoinSheetDraftStore.clearAll();
    CoinSheetFormDraftStore.clearAll();
    CoinSheetRuntimeStore.clearAll();
    SendProgressStore.clearAll();
  });

  Future<void> pumpSheet(WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'x',
      packageName: 'x',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    LocalDatabase.shared = db;
    addTearDown(db.close);

    const derived = DerivedAddressSet(
      evm: '0xevm',
      btcLegacy: '1legacy',
      btcSegwit: 'bc1segwit',
      btcTestnetLegacy: 'mtestnetlegacy',
      btcTestnetSegwit: 'tb1testnetsegwit',
      tonRaw: '0:tonraw',
      tonTestnetRaw: '0:tonrawtest',
      tonMainnetFriendly: 'UQmain',
      tonTestnetFriendly: 'UQtest',
    );
    final account = WalletAccount(
      id: 'acc-1',
      name: 'n',
      mnemonic: _mnemonic,
      nextIndex: 1,
      order: 0,
      derivedAddresses: derived,
      derivedFingerprint: WalletStore.derivedFingerprint(_mnemonic, ''),
    );
    await WalletStore.saveAccount(account);

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCoinSheet(
              context,
              account: account,
              coins: WalletCoinStore.builtinCoins,
              initialBalanceFor: (_) => '2',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    for (var round = 0; round < 10; round++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder transferDock() => find.byIcon(Icons.send);

  bool transferDockEnabled(WidgetTester tester) => tester
          .widget<InkWell>(
            find.ancestor(
              of: transferDock(),
              matching: find.byType(InkWell),
            ),
          )
          .onTap !=
      null;

  bool sendButtonEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '发送'))
          .onPressed !=
      null;

  testWidgets('进入转账 tab 后条件不足：转账标签始终可点，点击后各条目报错',
      (tester) async {
    await pumpSheet(tester);
    expect(transferDockEnabled(tester), isTrue);
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(sendButtonEnabled(tester), isFalse);
    expect(transferDockEnabled(tester), isTrue);
    expect(find.text('请填写收款地址'), findsNothing);
    expect(find.text('请填写金额'), findsNothing);

    // 已在转账 tab 再点：条件不足立即报错，发送钮仍灰禁
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(find.text('请填写收款地址'), findsOneWidget);
    expect(find.text('请填写金额'), findsOneWidget);
    expect(sendButtonEnabled(tester), isFalse);
    expect(transferDockEnabled(tester), isTrue);

    // 填好两项后报错消失、发送钮可用
    await tester.enterText(
      find.byType(TextField).at(0),
      '0x1234567890123456789012345678901234567890',
    );
    await tester.enterText(find.byType(TextField).at(1), '0.1');
    await tester.pumpAndSettle();
    expect(find.text('请填写收款地址'), findsNothing);
    expect(find.text('请填写金额'), findsNothing);
    expect(sendButtonEnabled(tester), isTrue);
    expect(transferDockEnabled(tester), isTrue);
  });

  testWidgets('非法地址/金额点转账标签时跳过防抖立即报错', (tester) async {
    await pumpSheet(tester);
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '0xabc');
    await tester.enterText(find.byType(TextField).at(1), '1..3');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('地址无效'), findsNothing);
    expect(find.text('金额无效'), findsNothing);
    expect(sendButtonEnabled(tester), isFalse);

    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(find.text('地址无效'), findsOneWidget);
    expect(find.text('金额无效'), findsOneWidget);
    expect(transferDockEnabled(tester), isTrue);
  });

  testWidgets('金额非法表达：按钮立即禁用，行内「金额无效」延迟 500ms 才亮',
      (tester) async {
    await pumpSheet(tester);
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).at(0),
      '0x1234567890123456789012345678901234567890',
    );
    await tester.enterText(find.byType(TextField).at(1), '0.1');
    await tester.pumpAndSettle();
    expect(sendButtonEnabled(tester), isTrue);
    expect(transferDockEnabled(tester), isTrue);

    await tester.enterText(find.byType(TextField).at(1), '1..3');
    await tester.pump(const Duration(milliseconds: 100));
    expect(sendButtonEnabled(tester), isFalse);
    expect(transferDockEnabled(tester), isTrue);
    expect(find.text('金额无效'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('金额无效'), findsOneWidget);
    final amountField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(amountField.decoration?.errorText, isNull);
    final amountDecorator = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byType(TextField).at(1),
        matching: find.byType(InputDecorator),
      ),
    );
    final color =
        (amountDecorator.decoration.enabledBorder! as OutlineInputBorder)
            .borderSide
            .color;
    expect(color.r, greaterThan(0.6));
    expect(color.r, greaterThan(color.g * 3));
    expect(color.r, greaterThan(color.b * 3));

    await tester.enterText(find.byType(TextField).at(1), '0.1');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('金额无效'), findsNothing);
    expect(sendButtonEnabled(tester), isTrue);
    expect(transferDockEnabled(tester), isTrue);
  });

  testWidgets('非法地址：按钮立即禁用，地址框红字延迟 500ms 才亮',
      (tester) async {
    await pumpSheet(tester);
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).at(0),
      '0x1234567890123456789012345678901234567890',
    );
    await tester.enterText(find.byType(TextField).at(1), '0.1');
    await tester.pumpAndSettle();
    expect(sendButtonEnabled(tester), isTrue);
    expect(transferDockEnabled(tester), isTrue);

    await tester.enterText(find.byType(TextField).at(0), '0xabc');
    await tester.pump(const Duration(milliseconds: 100));
    // 按钮实时联动，但报错还没亮
    expect(sendButtonEnabled(tester), isFalse);
    expect(transferDockEnabled(tester), isTrue);
    expect(find.text('地址无效'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('地址无效'), findsOneWidget);
    final addressField = tester.widget<TextField>(find.byType(TextField).at(0));
    expect(addressField.decoration?.errorText, '地址无效');
    final addressDecorator = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byType(TextField).at(0),
        matching: find.byType(InputDecorator),
      ),
    );
    final color =
        (addressDecorator.decoration.enabledBorder! as OutlineInputBorder)
            .borderSide
            .color;
    expect(color.r, greaterThan(0.6));
    expect(color.r, greaterThan(color.g * 3));
    expect(color.r, greaterThan(color.b * 3));
    // 粘贴/扫描图标不跟着 InputDecorator 的 error IconTheme 变红
    for (final icon in [Icons.content_paste, Icons.qr_code_scanner]) {
      final iconColor = tester.widget<Icon>(find.byIcon(icon)).color;
      expect(iconColor, isNot(color));
      expect(iconColor?.r, lessThan(0.6));
    }

    // 改回合法地址：报错立即消失、发送钮恢复
    await tester.enterText(
      find.byType(TextField).at(0),
      '0x1234567890123456789012345678901234567890',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('地址无效'), findsNothing);
    expect(sendButtonEnabled(tester), isTrue);
    expect(transferDockEnabled(tester), isTrue);
  });
}

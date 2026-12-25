// 底部「转账」标签在转账 tab 内兼作发送钮（老板 2026-12-25）：条件不足时
// 发送钮仍灰禁，点转账标签在各不足条目上红字报错；改好表单后报错消失。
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

  bool sendButtonEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '发送'))
          .onPressed !=
      null;

  testWidgets('进入转账 tab 后条件不足：发送钮灰禁，点转账标签红字报错',
      (tester) async {
    await pumpSheet(tester);
    // 第一次点只切到转账 tab，不报错
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(find.text('请填写收款地址'), findsNothing);
    expect(find.text('请填写金额'), findsNothing);
    expect(sendButtonEnabled(tester), isFalse);

    // 已在转账 tab 再点：条件不足，条目上红字报错
    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(find.text('请填写收款地址'), findsOneWidget);
    expect(find.text('请填写金额'), findsOneWidget);
    expect(sendButtonEnabled(tester), isFalse);

    // 地址红字在框内（hint，不是框下 errorText），label 升到上方当 title
    final addressField = tester.widget<TextField>(find.byType(TextField).at(0));
    expect(addressField.decoration?.errorText, isNull);
    expect(addressField.decoration?.hintText, '请填写收款地址');
    expect(
      addressField.decoration?.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    expect(addressField.decoration?.hintStyle?.color?.r, greaterThan(0.6));
    final amountField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(amountField.decoration?.errorText, isNull);
    expect(amountField.decoration?.hintText, '请填写金额');
    expect(
      amountField.decoration?.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    expect(amountField.decoration?.hintStyle?.color?.r, greaterThan(0.6));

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
  });

  testWidgets('金额非法输入时点转账标签：行内红字「金额无效」，不清空输入',
      (tester) async {
    await pumpSheet(tester);
    await tester.tap(transferDock()); // 切到转账 tab
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).at(0),
      '0x1234567890123456789012345678901234567890',
    );
    await tester.enterText(find.byType(TextField).at(1), '1..3');
    await tester.pumpAndSettle();
    expect(find.text('金额无效'), findsNothing);

    await tester.tap(transferDock());
    await tester.pumpAndSettle();
    expect(find.text('金额无效'), findsOneWidget);
    final amountField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(amountField.controller?.text, '1..3');
    expect(amountField.decoration?.errorText, isNull);
    expect(amountField.decoration?.hintText, isNull);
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
  });
}

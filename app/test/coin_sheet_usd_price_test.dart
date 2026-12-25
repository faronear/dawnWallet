// 币种详情弹层余额胶囊里的美元价（老板 2026-12-25）：与资产卡共用
// UsdValuation，不额外请求；余额还是 '...' 时资产价不渲染、单价仍显示。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/price_provider.dart';
import 'package:dawn_wallet/wallet/usd_valuation.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

void main() {
  Future<void> pumpSheet(
    WidgetTester tester,
    String balance, {
    bool priceFailed = false,
  }) async {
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

    final valuation = UsdValuation()
      ..applyPrices({
        'ethereum': CoinPrice(
          coinKey: 'ethereum',
          symbol: 'ETH',
          usd: 3000,
          updatedAt: DateTime.utc(2026, 12, 25),
          source: 'CoinGecko',
        ),
      });
    if (priceFailed) valuation.markFailure();
    final coins = WalletCoinStore.builtinCoins;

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
              coins: coins,
              initialBalanceFor: (_) => balance,
              valuation: valuation,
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

  testWidgets('余额就绪时显示单价与资产价', (tester) async {
    await pumpSheet(tester, '2');
    expect(find.text(r'$3,000.00'), findsOneWidget);
    expect(find.text(r'$6,000.00'), findsOneWidget);
  });

  testWidgets('余额 pending 时只显示单价，不渲染资产价',
      (tester) async {
    await pumpSheet(tester, kBalancePending);
    expect(find.text(r'$3,000.00'), findsOneWidget);
    expect(find.text(r'$6,000.00'), findsNothing);
  });

  testWidgets('取价失败时单价与资产价染红（呼吸基色为红）', (tester) async {
    await pumpSheet(tester, '2', priceFailed: true);
    for (final text in [r'$3,000.00', r'$6,000.00']) {
      final color = tester.widget<Text>(find.text(text)).style?.color;
      // 呼吸 lerp 会带透明分量，只需确认红色占主导
      expect(color?.r, greaterThan(0.8), reason: '$text 失败基色应为红');
      expect(color!.r, greaterThan(color.g * 3), reason: '$text 失败基色应为红');
      expect(color.r, greaterThan(color.b * 3), reason: '$text 失败基色应为红');
    }
  });
}

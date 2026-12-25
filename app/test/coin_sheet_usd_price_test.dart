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
    UsdValuation? customValuation,
    bool initialBalanceFailed = false,
    VoidCallback? onRefreshPrices,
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

    final valuation = customValuation ??
        (UsdValuation()
          ..applyPrices({
            'ethereum': CoinPrice(
              coinKey: 'ethereum',
              symbol: 'ETH',
              usd: 3000,
              updatedAt: DateTime.utc(2026, 12, 25),
              source: 'CoinGecko',
            ),
          }));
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
              initialFailedFor: (_) => initialBalanceFailed,
              valuation: valuation,
              onRefreshPrices: onRefreshPrices,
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

  testWidgets(r'尚无历史估值且无报价时资产价不显示，只显示 $— 单价',
      (tester) async {
    await pumpSheet(tester, '2', customValuation: UsdValuation());
    expect(find.text(kUsdPricePending), findsOneWidget);
    expect(find.text(r'$6,000.00'), findsNothing);
  });

  testWidgets('初次计算成功后，缺价时沿用历史资产价并染红', (tester) async {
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
    expect(valuation.textFor('ethereum', '2'), r'$6,000.00');
    valuation.applyPrices({});
    await pumpSheet(tester, '2', customValuation: valuation);
    expect(find.text(r'$6,000.00'), findsOneWidget);
    final color = tester.widget<Text>(find.text(r'$6,000.00')).style?.color;
    expect(color?.r, greaterThan(0.8));
    expect(color!.r, greaterThan(color.g * 3));
  });

  testWidgets('余额失败时资产价染红（即使价格新鲜）', (tester) async {
    await pumpSheet(tester, '2', initialBalanceFailed: true);
    final color = tester.widget<Text>(find.text(r'$6,000.00')).style?.color;
    expect(color?.r, greaterThan(0.8), reason: '余额为旧/失败时资产价应染红');
    expect(color!.r, greaterThan(color.g * 3));
    expect(color.r, greaterThan(color.b * 3));
  });

  testWidgets('弹层刷新余额时一并触发取价回调', (tester) async {
    var priceRefreshes = 0;
    await pumpSheet(
      tester,
      '2',
      onRefreshPrices: () => priceRefreshes++,
    );
    expect(priceRefreshes, greaterThanOrEqualTo(1));
    expect(find.text(r'$3,000.00'), findsOneWidget);
    expect(find.text(r'$6,000.00'), findsOneWidget);
  });

  testWidgets('币价询价中通知弹层刷新：单价与资产价都呼吸变色', (tester) async {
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
    await pumpSheet(tester, '2', customValuation: valuation);
    // 等弹层自身余额查询结束，避免它的 _loading 干扰判断
    await tester.pump(const Duration(seconds: 2));
    final staticUnitColor =
        tester.widget<Text>(find.text(r'$3,000.00')).style?.color;
    final staticAssetColor =
        tester.widget<Text>(find.text(r'$6,000.00')).style?.color;
    valuation.setLoading(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(
      tester.widget<Text>(find.text(r'$3,000.00')).style?.color,
      isNot(staticUnitColor),
    );
    expect(
      tester.widget<Text>(find.text(r'$6,000.00')).style?.color,
      isNot(staticAssetColor),
    );
    valuation.setLoading(false);
    await tester.pump();
  });
}

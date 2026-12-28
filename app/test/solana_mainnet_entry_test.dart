// Solana 主网入口回归（老板 2026-12-28）：资产页点击主网 SOL 卡片应打开
// 币种弹层，而不是弹「Coming soon」。此前白名单漏加 'solana'，只有
// isTestnet=true 的 solana-devnet 能绕过，主网被误拦。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/asset_page.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

Future<void> _pumpAssetPage(WidgetTester tester) async {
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
    solana: 'SoLaNa111111111111111111111111111111111111',
  );
  await WalletStore.saveAccount(
    WalletAccount(
      id: 'acc-1',
      name: 'n',
      mnemonic: _mnemonic,
      nextIndex: 1,
      order: 0,
      derivedAddresses: derived,
      derivedFingerprint: WalletStore.derivedFingerprint(_mnemonic, ''),
    ),
  );

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: const AssetPage(initialAccountId: 'acc-1'),
    ),
  );
  for (var round = 0; round < 10; round++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// 与 coin_sheet_order_test 同款：弹层标题 Row 内「币名 + @链名」两段文字。
Finder _coinTitle(String symbol, String chain) {
  return find.byElementPredicate((element) {
    final widget = element.widget;
    if (widget is! Row) return false;
    if (widget.children.length != 3 ||
        widget.children[0] is! Flexible ||
        widget.children[2] is! Flexible) {
      return false;
    }
    final texts = <String>[];
    void collect(Element child) {
      final w = child.widget;
      if (w is Text) texts.add(w.data ?? '');
      child.visitChildren(collect);
    }

    element.visitChildren(collect);
    return texts.length == 2 && texts[0] == symbol && texts[1] == '/$chain';
  });
}

Future<void> _tapCoinCard(WidgetTester tester, String coinKey) async {
  final card = find.byKey(ValueKey(coinKey));
  // ReorderableListView 懒构建：先滚到该卡片出现再点
  for (var i = 0; i < 12 && card.evaluate().isEmpty; i++) {
    await tester.drag(
      find.byType(ReorderableListView),
      const Offset(0, -300),
    );
    await tester.pump();
  }
  await tester.ensureVisible(card);
  await tester.pump();
  await tester.tap(card);
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Solana 主网卡片能打开币种弹层，不弹 Coming soon', (tester) async {
    await _pumpAssetPage(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(AssetPage)))!;

    await _tapCoinCard(tester, 'solana');

    expect(
      find.text(l10n.assetPageMoreChainsSoon),
      findsNothing,
      reason: '主网 SOL 已上线，不该弹 Coming soon',
    );
    expect(
      _coinTitle('SOL', chainDisplayName('solana')),
      findsOneWidget,
      reason: '应打开 Solana 主网币种弹层',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Solana Devnet 卡片仍能打开币种弹层', (tester) async {
    await _pumpAssetPage(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(AssetPage)))!;

    await _tapCoinCard(tester, 'solana-devnet');

    expect(find.text(l10n.assetPageMoreChainsSoon), findsNothing);
    expect(
      _coinTitle('SOL', chainDisplayName('solana-devnet')),
      findsOneWidget,
      reason: '应打开 Solana Devnet 币种弹层',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

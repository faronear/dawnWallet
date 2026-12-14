// 弹层左右滑动的顺序必须与资产页卡片列表的顺序一致（2026-12-14 老板实测回归）。
//
// 内置币列表里主网/测试币混排：翻到测试币时弹层外框描边要切换。此前描边用
// foregroundDecoration: null ↔ 非 null 切换，Container 包装层数随之变化 →
// 子树重建、PageView 滚回打开时那一页，左右滑动看起来就「不是列表里的顺序」。
//
// 这里不走假数据：真的把资产页 pump 出来，按卡片在列表里的顺序逐张核对——
// 从某张卡片点进弹层，再一口气左滑一圈（含主网↔测试币边界与回绕）、右滑回来。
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

Future<void> _swipe(WidgetTester tester, double dx) async {
  await tester.drag(find.byType(PageView), Offset(dx, 0));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  testWidgets('弹层左右滑动顺序与资产页卡片顺序一致', (tester) async {
    await _pumpAssetPage(tester);

    // 卡片顺序取渲染树：列表是懒构建的（首屏只建前几张），把列表滚到底把
    // 每张卡片（index + key）收齐，再按 index 排成真正的卡片顺序。
    final keyByIndex = <int, String>{};
    void collectCards() {
      for (final w in tester.widgetList<ReorderableDelayedDragStartListener>(
        find.byType(ReorderableDelayedDragStartListener),
      )) {
        keyByIndex[w.index] = (w.key as ValueKey<String>).value;
      }
    }

    collectCards();
    for (var i = 0; i < 8; i++) {
      final before = keyByIndex.length;
      await tester.drag(
        find.byType(ReorderableListView),
        const Offset(0, -300),
      );
      await tester.pump();
      collectCards();
      if (keyByIndex.length == before) break;
    }
    final orderedKeys = [
      for (var i = 0; i < keyByIndex.length; i++) keyByIndex[i]!,
    ];
    expect(orderedKeys.length, greaterThan(3), reason: '资产页应有多张卡片');

    // 弹层里的标题 = SYMBOL @ 链显示名（与卡片同一套文案口径）
    final coinByKey = {
      for (final c in WalletCoinStore.builtinCoins) c.key: c,
    };
    final titles = [
      for (final key in orderedKeys)
        '${coinByKey[key]!.symbol} @ ${chainDisplayName(coinByKey[key]!.chain)}',
    ];

    // 必须有主网↔测试币相邻的边界（描边会切换），否则这条回归测不到点上
    final chainIsTestnet = [
      for (final key in orderedKeys) coinByKey[key]!.isTestnet,
    ];
    expect(
      chainIsTestnet.any((t) => t != chainIsTestnet.first),
      isTrue,
      reason: '列表应混排主网与测试币',
    );

    // 从第 3 张卡片点进弹层（后面紧跟着测试币，能踩到描边切换）
    // 滚回顶部再把目标卡片滚进视口
    await tester.drag(find.byType(ReorderableListView), const Offset(0, 2000));
    await tester.pump();
    const start = 2;
    final card = find.byKey(ValueKey(orderedKeys[start]));
    await tester.ensureVisible(card);
    await tester.pump();
    await tester.tap(card);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.text(titles[start], findRichText: true),
      findsOneWidget,
      reason: '点第 ${start + 1} 张卡片，弹层应停在它上面',
    );

    // 左滑一整圈：每一步都必须按卡片顺序落到下一枚（含回绕到第一张）
    for (var step = 1; step <= orderedKeys.length; step++) {
      await _swipe(tester, -600);
      final expected = titles[(start + step) % orderedKeys.length];
      expect(
        find.text(expected, findRichText: true),
        findsOneWidget,
        reason: '左滑第 $step 次应显示 $expected',
      );
    }

    // 右滑 3 步：按卡片顺序往回走
    for (var step = 1; step <= 3; step++) {
      await _swipe(tester, 600);
      final expected =
          titles[(start - step + orderedKeys.length) % orderedKeys.length];
      expect(
        find.text(expected, findRichText: true),
        findsOneWidget,
        reason: '右滑第 $step 次应显示 $expected',
      );
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

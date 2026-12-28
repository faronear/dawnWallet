// 回归：宿主链列表为空时 AddCoinDialog 不得抛异常（release 下会变 ErrorWidget 全灰，
// 老板 2026-12-28 正式版点 Add token 全灰、开发版正常）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/l10n/app_localizations_en.dart';
import 'package:dawn_wallet/l10n/app_localizations_zh.dart';
import 'package:dawn_wallet/wallet/add_coin_dialog.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

void main() {
  test('无宿主链的观察地址提示明确不兼容，而非「即将支持」', () {
    expect(
      AppLocalizationsEn().addCoinWatchOnlyUnsupported,
      'This watch-only address is incompatible with contract tokens.',
    );
    expect(
      AppLocalizationsZh().addCoinWatchOnlyUnsupported,
      '该观察地址不支持合约代币',
    );
  });

  test('BTC 观察地址过滤后没有任何可添加合约代币的宿主链', () {
    for (final watchChain in ['bitcoin', 'bitcoin-testnet']) {
      expect(
        addCoinChains
            .where((chain) => isWatchChainVisible(chain, watchChain))
            .toList(),
        isEmpty,
        reason: '$watchChain 观察地址不应得到空宿主链崩溃入口',
      );
    }
  });

  testWidgets('空宿主链列表也能正常弹出，且保存不抛异常', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: AddCoinDialog(chains: [])),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.assetPageAddCoin), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 无可添加宿主链时保存按钮禁用，点了也不发任何 RPC
    final saveButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(l10n.assetPageSave),
        matching: find.byType(FilledButton),
      ),
    );
    expect(saveButton.onPressed, isNull);
    await tester.tap(find.text(l10n.assetPageSave));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

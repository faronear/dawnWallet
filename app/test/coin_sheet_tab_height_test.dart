// 弹层 tab 高度互不污染（老板 2026-12-23）：
// Activity 历史很长时，Receive/Transfer 不该继承它的滚动高度而滑进空白。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/coin_sheet_history_store.dart';
import 'package:dawn_wallet/wallet/coin_sheet_runtime_store.dart';
import 'package:dawn_wallet/wallet/history_client.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
import 'package:dawn_wallet/wallet/ton_api_gate.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart'
    show deriveEthereumAddressMemo;
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

const _eth = WalletCoin(
  chain: 'ethereum',
  symbol: 'ETH',
  name: 'Ethereum',
  custom: false,
);

double _scrollExtent(WidgetTester tester) {
  final ctrl = tester
      .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
      .controller!;
  return ctrl.position.maxScrollExtent;
}

void main() {
  setUp(() {
    TonApiGate.instance.resetForTest();
    CoinSheetRuntimeStore.clearAll();
    CoinSheetHistoryStore.clearAll();
    SendProgressStore.clearAll();
  });

  testWidgets('Activity 历史很长时，Receive/Transfer 滚动高度不继承 Activity',
      (tester) async {
    final account = WalletAccount(
      id: 'acc-1',
      name: 'T',
      mnemonic: _mnemonic,
      nextIndex: 1,
      order: 0,
    );
    final addr = deriveEthereumAddressMemo(_mnemonic, index: 0);
    CoinSheetHistoryStore.put(
      buildProgressKey(account.id, _eth.key, addr),
      CoinSheetHistorySlot(
        txs: List.generate(
          30,
          (index) => AddressTx(
            txid: 'tx-$index',
            confirmed: true,
            isSent: false,
            peerAddress: '0x0000000000000000000000000000000000000001',
            amountText: '0.1',
            symbol: 'ETH',
          ),
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showCoinSheet(
                  context,
                  account: account,
                  coins: const [_eth],
                  initialBalanceFor: (_) => '1',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final receiveExtent = _scrollExtent(tester);

    await tester.tap(find.byIcon(Icons.receipt_long));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final activityExtent = _scrollExtent(tester);
    expect(activityExtent, greaterThan(receiveExtent + 500),
        reason: 'Activity 有 30 笔历史，滚动高度应明显大于 Receive');

    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final transferExtent = _scrollExtent(tester);
    expect(transferExtent, lessThan(activityExtent - 500),
        reason: '切回 Transfer 不该继承 Activity 的历史高度');

    await tester.tap(find.byIcon(Icons.qr_code));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_scrollExtent(tester), closeTo(receiveExtent, 1),
        reason: '切回 Receive 滚动高度应恢复原值');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

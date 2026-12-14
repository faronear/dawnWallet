// TON V5/V4 切换时领水反馈按地址隔离：V5 的反馈切到 V4 不显示，切回 V5
// 必须还在（2026-12-14 老板实测的回归）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/faucet_feedback_store.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _message = 'V5-领水已入队';

Future<void> _pumpSheet(WidgetTester tester, WalletCoin coin) async {
  final account = WalletAccount(
    id: 'acc-1',
    name: 'T',
    mnemonic: _mnemonic,
    nextIndex: 1,
    order: 0,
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
                coins: [coin],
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
}

void main() {
  testWidgets('V5 领水反馈：切 V4 不显示，切回 V5 仍显示', (tester) async {
    const coin = WalletCoin(
      chain: 'ton-testnet',
      symbol: 'GRAM',
      name: 'TON Testnet',
      custom: false,
    );
    final ton = deriveTonAddress(_mnemonic);
    final v5Key = buildProgressKey('acc-1', 'ton-testnet', ton.v5.testnetAddress);
    final round = DateTime.now();
    FaucetFeedbackStore.putForRound(
      v5Key,
      round,
      FaucetFeedback(
        busy: false,
        message: _message,
        failed: false,
        at: round,
        round: round,
      ),
    );
    addTearDown(() => FaucetFeedbackStore.clearForTest(v5Key));

    await _pumpSheet(tester, coin);
    expect(find.text(_message), findsOneWidget, reason: 'V5 打开就该显示反馈');

    // 切到 V4：该地址没有反馈，不该显示
    await tester.tap(find.text('V4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(_message), findsNothing, reason: 'V4 不该显示 V5 的反馈');

    // 切回 V5：V5 那份反馈必须还在
    await tester.tap(find.text('V5'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(_message), findsOneWidget, reason: '切回 V5 反馈不该丢');

    await tester.pumpWidget(const SizedBox());
    // 冲刷 TonApiGate 的 1 req/s 节流延迟（无 key 档间隔 1200ms，两个查询
    // 串行排队约 2.4s），否则测试结束时有 Timer 挂起
    await tester.pump(const Duration(seconds: 5));
  });
}

// 发送钮可用态（2026-12-14 老板拍板）：只判「必填项非空」挡不住半成品输入——
// "."、"1..3"、"0" 都点得动，只能等发送时报错。改成金额必须能解析出 > 0。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/busy_button.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

const _eth = WalletCoin(
  chain: 'ethereum',
  symbol: 'ETH',
  name: 'Ethereum',
  custom: false,
);

const _btc = WalletCoin(
  chain: 'bitcoin',
  symbol: 'BTC',
  name: 'Bitcoin',
  custom: false,
);

Future<void> _openTransferTab(WidgetTester tester, {WalletCoin coin = _eth}) async {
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
  await tester.tap(find.text('转账'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// 转账 tab 的可编辑输入框：0=收款地址 1=金额（只读的「我的地址」等
/// readOnly 字段跳过；收款/历史 tab 没有可编辑输入框）。
Future<void> _fillForm(
  WidgetTester tester, {
  required String to,
  required String amount,
}) async {
  final editable = find.byWidgetPredicate(
    (w) => w is TextField && !w.readOnly,
  );
  await tester.enterText(editable.at(0), to);
  await tester.enterText(editable.at(1), amount);
  await tester.pump();
}

bool _sendEnabled(WidgetTester tester) =>
    tester.widget<BusyFilledButton>(find.byType(BusyFilledButton)).onPressed !=
    null;

void main() {
  testWidgets('金额为空/0/半成品时发送钮禁用，能解析出正数才启用', (tester) async {
    await _openTransferTab(tester);

    // 地址填了、金额还没填：禁用
    await _fillForm(tester, to: '0xabc', amount: '');
    expect(_sendEnabled(tester), isFalse, reason: '金额为空不该可点');

    // 地址没填、金额有效：禁用
    await _fillForm(tester, to: '', amount: '0.5');
    expect(_sendEnabled(tester), isFalse, reason: '地址为空不该可点');

    // 半成品输入一律禁用：只有小数点 / 多个小数点 / 全零
    await _fillForm(tester, to: '0xabc', amount: '.');
    expect(_sendEnabled(tester), isFalse, reason: '单独的小数点不该可点');
    await _fillForm(tester, to: '0xabc', amount: '1..3');
    expect(_sendEnabled(tester), isFalse, reason: '多个小数点不该可点');
    await _fillForm(tester, to: '0xabc', amount: '0');
    expect(_sendEnabled(tester), isFalse, reason: '0 不该可点');
    await _fillForm(tester, to: '0xabc', amount: '0.000');
    expect(_sendEnabled(tester), isFalse, reason: '0.000 等价于 0，不该可点');

    // 有效正数：启用
    await _fillForm(tester, to: '0xabc', amount: '0.5');
    expect(_sendEnabled(tester), isTrue);
    await _fillForm(tester, to: '0xabc', amount: '.5');
    expect(_sendEnabled(tester), isTrue, reason: '省略整数部分的 .5 也是有效金额');

    // 收尾：拆掉弹层，别把 31s 刷新定时器留到测试结束
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('按币种精度解析：BTC 第 9 位小数不可发送', (tester) async {
    await _openTransferTab(tester, coin: _btc);

    await _fillForm(tester, to: 'bc1qexample', amount: '0.000000001');
    expect(
      _sendEnabled(tester),
      isFalse,
      reason: 'BTC 只到 8 位小数，超出精度不该可点',
    );

    await _fillForm(tester, to: 'bc1qexample', amount: '0.00000001');
    expect(_sendEnabled(tester), isTrue, reason: '1 satoshi 是有效金额');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  // Taproot 抽屉能发送（2026-12-14 三期：P2TR 输入走 BIP341 摘要 + BIP340
  // Schnorr 签名，UTXO 扫描含 Taproot 地址）——表单校验与其它抽屉同一套。
  testWidgets('Taproot 抽屉：金额有效即可发送', (tester) async {
    await _openTransferTab(tester, coin: _btc);

    // 切到收款 tab 把抽屉换成 Taproot，再回转账 tab
    await tester.tap(find.text('收款'));
    await tester.pump();
    await tester.tap(find.text('Taproot'));
    await tester.pump();
    await tester.tap(find.text('转账'));
    await tester.pump();

    await _fillForm(tester, to: 'bc1qexample', amount: '0.1');
    expect(_sendEnabled(tester), isTrue, reason: 'Taproot 抽屉可以发送');
    await _fillForm(tester, to: 'bc1qexample', amount: '0');
    expect(_sendEnabled(tester), isFalse, reason: '金额校验对 Taproot 同样生效');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

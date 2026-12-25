// 链上授权提示的展示位置（老板 2026-12-25）：
// 只在真正发起 ERC-20 approve / NFT setApprovalForAll 的交易批准弹窗里出现。
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/walletconnect/wc_request_models.dart';
import 'package:dawn_wallet/walletconnect/wc_ui.dart';

const _account = WalletAccount(
  id: 'acc-1',
  name: 'Test',
  mnemonic:
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
  nextIndex: 1,
);
const _address = '0x1111111111111111111111111111111111111111';
const _spender = '0x2222222222222222222222222222222222222222';

Future<String> _openRequestSheet(WidgetTester tester, WcRequestInfo request) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showWcRequestSheet(ctx, request: request, account: _account),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(Scaffold)))!.wcDisconnectHint;
}

WcRequestInfo _txRequest(String dataHex) => WcRequestInfo(
      id: 1,
      topic: 'topic-1',
      chainId: 'eip155:1',
      method: 'eth_sendTransaction',
      dappName: 'Demo',
      dappUrl: 'https://demo.reown.com',
      tx: WcTxInfo(
        from: _address,
        to: _spender,
        valueWei: BigInt.zero,
        dataHex: dataHex,
      ),
    );

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    PackageInfo.setMockInitialValues(
      appName: 'test',
      packageName: 'faronear.dawn.test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: 'test',
    );
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('有限额 approve 弹窗显示代币授权风险与链上授权提示', (tester) async {
    final finiteApprove =
        '095ea7b3${_spender.substring(2).padLeft(64, '0')}${'0' * 63}1';
    final hint = await _openRequestSheet(tester, _txRequest(finiteApprove));

    final ctx = tester.element(find.byType(Scaffold));
    final l10n = AppLocalizations.of(ctx)!;
    expect(find.text('• ${l10n.wcRiskTokenApproval}'), findsOneWidget);
    expect(find.text(hint), findsOneWidget);
    expect(find.text('• ${l10n.wcRiskUnlimitedApproval}'), findsNothing);
  });

  testWidgets('普通合约调用不显示链上授权提示', (tester) async {
    final hint = await _openRequestSheet(tester, _txRequest('a9059cbb'));
    expect(find.text(hint), findsNothing);
  });
}

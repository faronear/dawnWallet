// 回归（老板 2026-12-28）：删掉最后一个钱包后直接进入向导页，
// 不再停留在 "No wallet" 空态。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_shared/dawn_shared.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/asset_page.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/wallet/wallet_wizard.dart';

/// 模拟 StartupGate：账户为空直接给 WalletWizard，并在向导完成后重读账户。
class _StartupHost extends StatefulWidget {
  const _StartupHost({required this.db});

  final LocalDatabase db;

  @override
  State<_StartupHost> createState() => _StartupHostState();
}

class _StartupHostState extends State<_StartupHost> {
  Future<Map<String, WalletAccount>>? _accountsFuture;

  @override
  void initState() {
    super.initState();
    _accountsFuture = WalletStore.loadAccounts();
  }

  void _check() {
    _accountsFuture = WalletStore.loadAccounts();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, WalletAccount>>(
      future: _accountsFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Text('loading'));
        }
        final accounts = snap.data ?? {};
        if (accounts.isEmpty) {
          return WalletWizard(onDone: (_) => _check(), db: widget.db);
        }
        return AssetPage(
          initialAccountId: accounts.keys.first,
          onAllAccountsDeleted: _check,
        );
      },
    );
  }
}

Future<void> _pumpRounds(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    await sodium();
  });

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'test',
      packageName: 'faronear.dawn.test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: 'test',
    );
    FlutterSecureStorage.setMockInitialValues({});
    WalletStore.clearInMemory();
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    LocalDatabase.shared = db;
    addTearDown(() {
      WalletStore.clearInMemory();
      db.close();
    });
  });

  testWidgets('删除最后一个钱包直接进入向导页，不停在 No wallet', (tester) async {
    await WalletStore.saveAccount(
      const WalletAccount(
        id: 'acc-1',
        name: 'test-wallet',
        mnemonic: '',
        nextIndex: 0,
      ),
    );
    final db = LocalDatabase.shared;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: _StartupHost(db: db),
      ),
    );
    await _pumpRounds(tester, 15);
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.assetPageNoAccounts), findsNothing);

    // 主菜单 → 删除钱包（无安全码先给知情警告）
    await tester.tap(find.byIcon(Icons.menu));
    await _pumpRounds(tester, 20);
    expect(find.text(l10n.walletDeleteAction), findsOneWidget);
    await tester.tap(find.text(l10n.walletDeleteAction));
    await _pumpRounds(tester, 15);

    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);
    await tester.tap(find.text(l10n.walletDeleteNoPinContinue));
    await _pumpRounds(tester, 12);

    // 名称确认：输入一致后点删除
    expect(find.text(l10n.walletDeleteConfirmTitle), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'test-wallet');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(l10n.walletDeleteConfirmButton));
    await _pumpRounds(tester, 20);

    expect(await WalletStore.loadAccounts(), isEmpty);
    expect(find.text(l10n.wizardWelcomeTitle), findsOneWidget);
    expect(find.text(l10n.assetPageNoAccounts), findsNothing);
  });
}

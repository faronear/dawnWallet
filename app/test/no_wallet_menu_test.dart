// 无钱包空态下主菜单门控回归（老板 2026-12-28）：
// rename / reveal / Add token / WalletConnect 统一提示「请先添加钱包」，
// 不静默无反应、不打开 WalletConnect 会话弹层；Add wallet 照常可用。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_shared/dawn_shared.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/main_menu.dart';
import 'package:dawn_wallet/walletconnect/wc_service.dart';

Future<void> _selectMenu(WidgetTester tester, String label) async {
  final state = tester.state<PopupMenuButtonState<String>>(
    find.byType(PopupMenuButton<String>),
  );
  state.showButtonMenu();
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  // 菜单 onSelected 等 300ms 让 MenuRoute 关闭后再动作
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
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
  });

  testWidgets('无钱包时依赖钱包的菜单项统一提示，Add wallet 仍可用',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var renameCalls = 0;
    var backupCalls = 0;
    var addCoinCalls = 0;
    var addWalletCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          appBar: AppBar(
            actions: [
              WalletMainMenuButton(
                hasWallet: false,
                showWalletConnect: true,
                onRename: () => renameCalls++,
                onBackup: () => backupCalls++,
                onAddCoin: () => addCoinCalls++,
                onAddWallet: () => addWalletCalls++,
              ),
            ],
          ),
          body: const Center(child: Text('No wallet')),
        ),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;

    await _selectMenu(tester, l10n.assetPageRenameTitle);
    expect(find.text(l10n.walletRequiredNotice), findsOneWidget);
    expect(renameCalls, 0);

    await _selectMenu(tester, l10n.walletBackupRevealAction);
    expect(find.text(l10n.walletRequiredNotice), findsOneWidget);
    expect(backupCalls, 0);

    await _selectMenu(tester, l10n.assetPageAddCoin);
    expect(find.text(l10n.walletRequiredNotice), findsOneWidget);
    expect(addCoinCalls, 0);

    // WalletConnect 菜单项仅在配置了 projectId 时出现；出现时也必须被门控
    if (WcService.instance.isAvailable) {
      await _selectMenu(tester, l10n.wcTitle);
      expect(find.text(l10n.walletRequiredNotice), findsOneWidget);
      expect(find.text(l10n.wcScanConnect), findsNothing);
      expect(find.text(l10n.wcNoSessions), findsNothing);
    }

    await _selectMenu(tester, l10n.assetPageMenuAddWallet);
    expect(addWalletCalls, 1);
  });
}

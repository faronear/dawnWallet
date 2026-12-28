// 删除钱包 no PIN 警告弹层的取消语义回归（老板 2026-12-28）：
// Esc / 点弹层外 / 点关闭按钮都静默取消（返回 false），绝不继续进入
// 名称确认弹窗，与复现/转账的 no PIN 警告弹层保持一致。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_shared/dawn_shared.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/wallet_delete_flow.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/widgets/cancel_button.dart';
import 'package:dawn_wallet/widgets/sheet_close_button.dart';

const _account = WalletAccount(
  id: 'acc-1',
  name: 'test-wallet',
  mnemonic: '',
  nextIndex: 0,
);

/// 真实异步（drift + secure storage + route pop 动画）需有限轮 pump
Future<void> _pumpRealAsync(WidgetTester tester) async {
  for (var round = 0; round < 8; round++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _openNoPinWarning(
  WidgetTester tester,
  void Function(bool) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async => onResult(
              await confirmWalletDelete(
                tester.element(find.byType(ElevatedButton)),
                account: _account,
              ),
            ),
            child: const Text('start'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('start'));
  // 真实异步（drift + secure storage）需有限轮 pump，pumpAndSettle 不够
  for (var round = 0; round < 8; round++) {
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
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    LocalDatabase.shared = db;
    addTearDown(db.close);
  });

  testWidgets('Esc 静默取消，不进删除确认弹窗', (tester) async {
    bool? result;
    await _openNoPinWarning(tester, (v) => result = v);
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pumpRealAsync(tester);

    expect(find.text(l10n.walletDeleteNoPinTitle), findsNothing);
    expect(find.text(l10n.walletDeleteConfirmTitle), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('点弹层外静默取消，不进删除确认弹窗', (tester) async {
    bool? result;
    await _openNoPinWarning(tester, (v) => result = v);
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await _pumpRealAsync(tester);

    expect(find.text(l10n.walletDeleteNoPinTitle), findsNothing);
    expect(find.text(l10n.walletDeleteConfirmTitle), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('点关闭按钮静默取消，不进删除确认弹窗', (tester) async {
    bool? result;
    await _openNoPinWarning(tester, (v) => result = v);
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);

    await tester.tap(find.byType(SheetCloseButton));
    await _pumpRealAsync(tester);

    expect(find.text(l10n.walletDeleteNoPinTitle), findsNothing);
    expect(find.text(l10n.walletDeleteConfirmTitle), findsNothing);
    expect(result, isFalse);
  });

  testWidgets('点数「仍然删除」才进入名称确认弹窗', (tester) async {
    bool? result;
    await _openNoPinWarning(tester, (v) => result = v);
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);

    await tester.tap(find.text(l10n.walletDeleteNoPinContinue));
    await _pumpRealAsync(tester);

    expect(find.text(l10n.walletDeleteConfirmTitle), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text(l10n.walletDeleteConfirmTitle),
        matching: find.byType(Center),
      ),
      findsOneWidget,
    );
    // 说明文字沿用 Verify PIN 弹窗的淡色小字样式
    final confirmHintStyle =
        tester.widget<Text>(find.text(l10n.walletDeleteConfirmHint)).style!;
    expect(
      confirmHintStyle.color,
      Theme.of(tester.element(find.byType(Scaffold))).colorScheme.outline,
    );
    expect(confirmHintStyle.fontSize, 12);
    await tester.tap(find.byType(CancelButton));
    await _pumpRealAsync(tester);
    expect(result, isFalse);
  });
}

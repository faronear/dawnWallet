// 发送前确认门 + 锁屏设置弹窗标题（老板 2026-12-15 立，2026-12-28 无 PIN 改弹层）。
// 有 PIN 必须先验证 PIN 才继续发送；无 PIN 弹知情弹层（左 Set PIN / 右继续发送）；
// 安全码设置弹窗标题按有无安全码分「新建安全码 / 更改安全码」两个键。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dawn_wallet/data/app_lock.dart';
import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/widgets/cancel_button.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/send_confirm_dialog.dart';
import 'package:dawn_wallet/widgets/set_lock_dialog.dart';
import 'package:dawn_wallet/widgets/sheet_close_button.dart';
import 'package:dawn_shared/dawn_shared.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'wallet',
  entranceId: 'wallet',
);

/// 挂一张带「发送」按钮的页，点它弹确认框；用户的选择写进 [onResult]。
Future<void> _openConfirm(
  WidgetTester tester,
  LocalDatabase db,
  void Function(bool result) onResult,
) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () async => onResult(
            await confirmBeforeSend(
              tester.element(find.byType(ElevatedButton)),
              db: db,
            ),
          ),
          child: const Text('send'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('send'));
  await tester.pumpAndSettle();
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

  testWidgets('无 PIN：知情弹层左 Set PIN / 右继续发送，关闭不发送',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    bool? result;
    await _openConfirm(tester, db, (v) => result = v);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ElevatedButton)),
    )!;
    expect(find.byType(AlertDialog), findsNothing,
        reason: '无 PIN 警告改弹层，不再是 AlertDialog');
    expect(find.text(l10n.walletSendNoPinTitle), findsOneWidget);
    expect(find.text(l10n.walletBackupNoPinWarning), findsOneWidget,
        reason: '沿用无 PIN 警告文案');
    expect(find.text(l10n.walletBackupSetupPin), findsOneWidget);
    expect(find.text(l10n.transferContinueSend), findsOneWidget);
    expect(find.byType(SheetCloseButton), findsOneWidget);
    // 左蓝（Set PIN）右红（继续发送），两钮等宽
    final setupRect = tester.getRect(find.text(l10n.walletBackupSetupPin));
    final sendRect = tester.getRect(find.text(l10n.transferContinueSend));
    expect(setupRect.center.dx, lessThan(sendRect.center.dx));
    // 窄屏换行时按钮文案仍居中（如 Delete anyway）
    expect(
      tester.widget<Text>(find.text(l10n.walletBackupSetupPin)).textAlign,
      TextAlign.center,
    );
    expect(
      tester.widget<Text>(find.text(l10n.transferContinueSend)).textAlign,
      TextAlign.center,
    );

    await tester.tap(find.byType(SheetCloseButton));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('无 PIN：点继续发送才放行', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    bool? result;
    await _openConfirm(tester, db, (v) => result = v);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ElevatedButton)),
    )!;
    await tester.tap(find.text(l10n.transferContinueSend));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('无 PIN：点 Set PIN 进锁屏设置弹层，取消设置则中止发送',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    bool? result;
    await _openConfirm(tester, db, (v) => result = v);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ElevatedButton)),
    )!;
    await tester.tap(find.text(l10n.walletBackupSetupPin));
    await tester.pumpAndSettle();
    expect(find.text(l10n.setLockDialogTitleNoPin), findsOneWidget);

    await tester.tap(find.byType(CancelButton));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('有 PIN：输错不放行，输对才继续发送', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await AppLockService(db).setPin('123456', payload: _payload);
    bool? result;
    await _openConfirm(tester, db, (v) => result = v);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ElevatedButton)),
    )!;
    expect(find.text(l10n.sendConfirmPinTitle), findsOneWidget);
    expect(find.text(l10n.sendConfirmPinHint), findsOneWidget,
        reason: '发送确认框用专属正文，不复用通用 PIN 提示');
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text(l10n.transferContinueSend), findsOneWidget);

    await tester.enterText(find.byType(TextField), '000000');
    await tester.tap(find.text(l10n.transferContinueSend));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'PIN 错要留在弹窗里');
    expect(find.text(l10n.verifyPinWrong), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text(l10n.transferContinueSend));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('安全码设置弹窗标题：无安全码「新建安全码」、有安全码「更改安全码」',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    Future<void> open() async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showWalletSetLockDialog(
                    tester.element(find.byType(ElevatedButton)),
                    payload: _payload,
                    db: db,
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await open();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ElevatedButton)),
    )!;
    expect(find.text(l10n.setLockDialogTitleNoPin), findsOneWidget);
    expect(find.text(l10n.setLockDialogTitleHasPin), findsNothing);

    await AppLockService(db).setPin('123456', payload: _payload);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await open();
    expect(find.text(l10n.setLockDialogTitleHasPin), findsOneWidget);
    expect(find.text(l10n.setLockDialogTitleNoPin), findsNothing);
  });
}

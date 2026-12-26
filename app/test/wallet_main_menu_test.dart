// WalletMainMenuButton 主菜单「锁屏码」行单测：
// 回归——向导页清 PIN 后资产页没 rebuild，菜单时长必须随执法器广播自查消失。
//（旧版只在 build 时 FutureBuilder 读一次，靠宿主 onPinChanged 回调刷新，
//  向导页那条路径没有回调，时长要等别处 rebuild 才消失，老板 2026-12-07）

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dawn_wallet/app_lock_enforcer.dart';
import 'package:dawn_wallet/data/app_lock.dart';
import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/main_menu.dart';
import 'package:dawn_shared/dawn_shared.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'wallet',
  entranceId: 'wallet',
);

Future<void> _pumpMenu(
  WidgetTester tester, {
  required LocalDatabase db,
  VoidCallback? onBackup,
  bool backupIsPrivateKey = false,
  bool showWalletConnect = false,
}) async {
  await tester.pumpWidget(MaterialApp(
    navigatorKey: AppLockEnforcer.navigatorKey,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(
      appBar: AppBar(actions: [
        WalletMainMenuButton(
          showPin: true,
          db: db,
          onBackup: onBackup,
          backupIsPrivateKey: backupIsPrivateKey,
          showWalletConnect: showWalletConnect,
        ),
      ]),
      body: const SizedBox(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 100)); // 等自查 DB 完成
}

Future<void> _openMenu(WidgetTester tester) async {
  final state = tester.state<PopupMenuButtonState<String>>(
      find.byType(PopupMenuButton<String>));
  state.showButtonMenu();
  await tester.pumpAndSettle();
}

Future<void> _closeMenu(WidgetTester tester) async {
  await tester.tapAt(Offset.zero); // 点 barrier 收起菜单
  await tester.pumpAndSettle();
}

/// 模拟 showWalletSetLockDialog 落盘后的集中回报（写库 → 回报执法器）。
/// 与真实路径一致：setPinStatus + setSeconds 各广播一次。
Future<void> _reportConfigAfterWrite(LocalDatabase db) async {
  final service = AppLockService(db);
  AppLockEnforcer.instance.setPinStatus(await service.isSetup);
  AppLockEnforcer.instance.setSeconds(await service.loadLockSeconds());
}

void main() {
  setUpAll(() async {
    await sodium();
  });

  setUp(() {
    // SecureStore 前缀取自 PackageInfo（bundle id）——widget 测试里平台通道
    // 无回包，不 mock 会挂死（einz 2026-12-10 实测）。
    PackageInfo.setMockInitialValues(
      appName: 'test',
      packageName: 'faronear.dawn.test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: 'test',
    );
    FlutterSecureStorage.setMockInitialValues({});
    AppLockEnforcer.instance.resetForTest();
    addTearDown(AppLockEnforcer.instance.resetForTest);
  });

  testWidgets('外部路径清 PIN → 广播后重开菜单即无时长（无需宿主 rebuild）',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await AppLockService(db).setPin('1234', payload: _payload);

    await _pumpMenu(tester, db: db);
    await _openMenu(tester);
    expect(find.text('1m'), findsOneWidget, reason: '已设 PIN → 菜单 PIN 行带时长');

    await _closeMenu(tester);
    // 模拟向导页清除 PIN：showWalletSetLockDialog 落盘后的同款集中回报
    await AppLockService(db).clearPackage();
    await _reportConfigAfterWrite(db);
    await tester.pumpAndSettle();

    await _openMenu(tester);
    expect(find.text('1m'), findsNothing,
        reason: '广播后菜单自查 DB → 时长消失，不等宿主 rebuild');
    expect(find.byIcon(Icons.lock_outline), findsOneWidget,
        reason: 'PIN 行常驻，只是不再显示时长');
  });

  testWidgets('备份菜单项文案随钱包类型切换：私钥账户显示「复现私钥」', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await _pumpMenu(tester, db: db, onBackup: () {}, backupIsPrivateKey: false);
    await _openMenu(tester);
    expect(find.text('复现助记词'), findsOneWidget);
    expect(find.text('复现私钥'), findsNothing);
    await _closeMenu(tester);

    await _pumpMenu(tester, db: db, onBackup: () {}, backupIsPrivateKey: true);
    await _openMenu(tester);
    expect(find.text('复现私钥'), findsOneWidget);
    expect(find.text('复现助记词'), findsNothing);
  });

  testWidgets('清 PIN 的集中回报只产生两次广播：监听方自查不回报（无回环）',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await AppLockService(db).setPin('1234', payload: _payload);

    await _pumpMenu(tester, db: db);
    final before = AppLockEnforcer.instance.configRevision.value;

    await AppLockService(db).clearPackage();
    await _reportConfigAfterWrite(db);
    // 有限步进而非 pumpAndSettle：若有人把会回报的方法挂到广播监听上，
    // configRevision 会持续自增，下面断言即可捕获，不必等测试超时
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(AppLockEnforcer.instance.configRevision.value - before, 2,
        reason: 'setPinStatus + setSeconds 各广播一次；'
            '监听方只读 DB 不回报，无"广播→回报→广播"回环');
  });

  testWidgets('向导页口径（showWalletConnect=false）主菜单无 WalletConnect 项',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await _pumpMenu(tester, db: db); // 向导页不传 showWalletConnect
    await _openMenu(tester);
    expect(find.text('WalletConnect'), findsNothing);
    expect(find.byIcon(Icons.link_rounded), findsNothing);
  });
}

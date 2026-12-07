// WalletMainMenuButton 主菜单「锁屏码」行单测：
// 回归——向导页清 PIN 后资产页没 rebuild，菜单时长必须随执法器广播自查消失。
//（旧版只在 build 时 FutureBuilder 读一次，靠宿主 onPinChanged 回调刷新，
//  向导页那条路径没有回调，时长要等别处 rebuild 才消失，老板 2026-12-07）

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:einz/app_lock_enforcer.dart';
import 'package:einz/data/app_lock.dart';
import 'package:einz/data/local_database.dart';
import 'package:einz/l10n/app_localizations.dart';
import 'package:einz/widgets/main_menu.dart';
import 'package:einz_shared/einz_shared.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'wallet',
  entranceId: 'wallet',
);

Future<void> _pumpMenu(WidgetTester tester, {required LocalDatabase db}) async {
  await tester.pumpWidget(MaterialApp(
    navigatorKey: AppLockEnforcer.navigatorKey,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(
      appBar: AppBar(actions: [
        WalletMainMenuButton(showPin: true, db: db),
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

void main() {
  setUpAll(() async {
    await sodium();
  });

  setUp(() {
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
    AppLockEnforcer.instance.setPinStatus(false);
    await tester.pumpAndSettle();

    await _openMenu(tester);
    expect(find.text('1m'), findsNothing,
        reason: '广播后菜单自查 DB → 时长消失，不等宿主 rebuild');
    expect(find.byIcon(Icons.lock_outline), findsOneWidget,
        reason: 'PIN 行常驻，只是不再显示时长');
  });
}

// LockAppBarButton（顶栏锁屏按钮共享组件，资产页/向导页共用）单测：
// 1. 已设 PIN → 显示图标+时长标签，单击弹严格覆盖锁屏；
// 2. 未设 PIN → 恒不显示（锁屏不激活，摆着误导）；
// 3. 长按回调触发后组件自动重查状态（清除 PIN 后按钮消失）。

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dawn_wallet/app_lock_enforcer.dart';
import 'package:dawn_wallet/data/app_lock.dart';
import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/lock_page.dart';
import 'package:dawn_wallet/widgets/lock_app_bar_button.dart';
import 'package:einz_shared/einz_shared.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'space-test',
  entranceId: 'dev-a',
  keyVersion: 1,
  token: 'tok-123',
);

Future<void> _pumpButton(
  WidgetTester tester, {
  required LocalDatabase db,
  Future<void> Function()? onConfigure,
}) async {
  await tester.pumpWidget(MaterialApp(
    navigatorKey: AppLockEnforcer.navigatorKey,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(
      appBar: AppBar(actions: [
        LockAppBarButton(db: db, onConfigure: onConfigure),
      ]),
      body: const SizedBox(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300)); // 等 PIN/时长自查完成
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

  testWidgets('已设 PIN → 显示图标+时长标签；单击弹严格覆盖锁屏', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await AppLockService(db).setPin('1234', payload: _payload);
    await _pumpButton(tester, db: db);

    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    // 徽标只用量纲单位（d/h/m/s），与菜单行同规则
    expect(find.text('1m'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsOneWidget);
    expect(find.byType(BackButton), findsNothing); // 严格锁：无返回箭头
    AppLockEnforcer.instance.resetForTest();
  });

  testWidgets('未设 PIN → 恒不显示', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpButton(tester, db: db);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
  });

  testWidgets('外部路径设 PIN（主菜单）→ 执法器广播后按钮自动出现（回归）', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpButton(tester, db: db); // 初始未设 PIN
    expect(find.byIcon(Icons.lock_outline), findsNothing);

    // 模拟主菜单「锁屏码」路径：写库后集中回报执法器
    //（showWalletSetLockDialog 落盘后的同款回报，走的是 setPinStatus 而非按钮长按回调）
    await AppLockService(db).setPin('123456', payload: _payload);
    AppLockEnforcer.instance.setPinStatus(true);
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.lock_outline), findsOneWidget,
        reason: '主菜单设 PIN 后执法器广播，按钮监听自查 DB → 自动出现');
  });

  testWidgets('长按回调落盘后组件自动重查：PIN 被清除 → 按钮消失', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await AppLockService(db).setPin('1234', payload: _payload);

    // 模拟宿主的"长按弹窗"：清除 PIN（真实路径走 set lock dialog 清除页）
    Future<void> onConfigure() async {
      await AppLockService(db).clearPackage();
    }

    await _pumpButton(tester, db: db, onConfigure: onConfigure);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);

    await tester.longPress(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_outline), findsNothing,
        reason: '长按回调清除 PIN 后，组件自查刷新 → 按钮消失');
  });
}

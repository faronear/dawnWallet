// 根部锁屏执法器回归（2026-12-07 方案 A）：
// 安全洞——原来锁屏逻辑住在资产页，被向导/新建账户弹窗/任何路由式弹层盖住时
// 只重排不硬锁，停在弹窗上永不锁屏。这里验证盖着也照锁 + 冷启动不叠层。
//
// 计时用 FakeAsync 逻辑时钟（tester.pump 推进），无需真实等待。

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:dawn_wallet/app_lock_enforcer.dart';
import 'package:dawn_wallet/data/app_lock.dart';
import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/data/lock_timer.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/lock_page.dart';
import 'package:dawn_shared/dawn_shared.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'space-test',
  entranceId: 'dev-a',
  keyVersion: 1,
  token: 'tok-123',
);

Future<LocalDatabase> _setupDb({required bool withPin}) async {
  FlutterSecureStorage.setMockInitialValues({});
  final db = LocalDatabase.forTesting(NativeDatabase.memory());
  if (withPin) {
    await AppLockService(db).setPin('1234', payload: _payload);
  }
  return db;
}

Future<void> _pumpApp(WidgetTester tester, LocalDatabase db, {Widget? home}) async {
  AppLockEnforcer.instance.start(db: db);
  await tester.pumpWidget(MaterialApp(
    navigatorKey: AppLockEnforcer.navigatorKey,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: home ?? const Scaffold(body: Center(child: Text('资产页'))),
  ));
  // 等 enforcer 异步自查 PIN 状态/时长完成
  await tester.pump(const Duration(milliseconds: 500));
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
    AppLockEnforcer.instance.resetForTest();
    addTearDown(AppLockEnforcer.instance.resetForTest);
  });

  testWidgets('闲置到阈值 → 弹严格锁屏', (tester) async {
    final db = await _setupDb(withPin: true);
    addTearDown(db.close);
    await _pumpApp(tester, db);

    await tester.pump(const Duration(seconds: kLockSeconds + 1));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsOneWidget);
  });

  testWidgets('被整页路由盖着（向导/新建账户）→ 照锁（安全洞回归）', (tester) async {
    final db = await _setupDb(withPin: true);
    addTearDown(db.close);
    await _pumpApp(tester, db);

    unawaited(Navigator.of(tester.element(find.byType(Scaffold).first))
        .push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('向导')))));
    await tester.pumpAndSettle();
    expect(find.text('向导'), findsOneWidget);

    await tester.pump(const Duration(seconds: kLockSeconds + 1));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsOneWidget,
        reason: '被整页路由盖着也必须照锁');
  });

  testWidgets('被路由式弹窗盖着（如验证锁屏码）→ 照锁（安全洞回归）', (tester) async {
    final db = await _setupDb(withPin: true);
    addTearDown(db.close);
    await _pumpApp(tester, db);

    unawaited(showDialog<void>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (_) => const AlertDialog(title: Text('验证锁屏码')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('验证锁屏码'), findsOneWidget);

    await tester.pump(const Duration(seconds: kLockSeconds + 1));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsOneWidget,
        reason: '被路由式弹窗盖着也必须照锁');
  });

  testWidgets('没设 PIN → 永不锁', (tester) async {
    final db = await _setupDb(withPin: false);
    addTearDown(db.close);
    await _pumpApp(tester, db);

    await tester.pump(const Duration(seconds: kLockSeconds + 5));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage), findsNothing);
  });

  testWidgets('冷启动锁屏页闲置到点 → 不叠第二层', (tester) async {
    final db = await _setupDb(withPin: true);
    addTearDown(db.close);
    await _pumpApp(tester, db, home: LockPage(canDismiss: false, db: db));
    expect(find.byType(LockPage, skipOffstage: false), findsOneWidget);

    await tester.pump(Duration(seconds: kLockSeconds + 2));
    await tester.pumpAndSettle();
    expect(find.byType(LockPage, skipOffstage: false), findsOneWidget,
        reason: '冷启动锁屏也算屏幕已锁，不能再 push 一层');
    AppLockEnforcer.instance.resetForTest();
  });

  testWidgets('held 归属：离场页 dispose 不清他人豁免', (tester) async {
    final db = await _setupDb(withPin: true);
    addTearDown(db.close);
    await _pumpApp(tester, db);

    final owner = Object();
    AppLockEnforcer.instance.setHeld(true, owner: owner);
    AppLockEnforcer.instance.setHeld(false, owner: Object()); // 不是 owner，不清
    expect(AppLockEnforcer.instance.held, true);
    AppLockEnforcer.instance.setHeld(false, owner: owner);
    expect(AppLockEnforcer.instance.held, false);
    AppLockEnforcer.instance.resetForTest();
  });
}

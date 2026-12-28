import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/data/app_lock.dart';
import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/set_lock_dialog.dart';

const _payload = AppLockPayload(
  spaceKeyB64: 'dGhlLXNwYWNlLWtleQ==',
  spaceId: 'wallet',
  entranceId: 'wallet',
);

Future<AppLocalizations> _pumpDialog(
  WidgetTester tester,
  LocalDatabase db,
  Locale locale,
  Size size, {
  required bool hasPin,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => showDialog<void>(
            context: tester.element(find.byType(ElevatedButton)),
            builder: (_) => SetLockDialog(
              payload: _payload,
              db: db,
              hasPin: hasPin,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(ElevatedButton)))!;
}

Future<AppLocalizations> _pumpOffDialog(
  WidgetTester tester,
  LocalDatabase db,
  Locale locale,
  Size size,
) async {
  final l10n = await _pumpDialog(tester, db, locale, size, hasPin: true);
  // 拖到轴最右端「停用」顶点
  final slider = find.byType(Slider);
  final rect = tester.getRect(slider);
  await tester.drag(slider, Offset(rect.width / 2, 0));
  await tester.pumpAndSettle();
  expect(find.text(l10n.setLockOffExplain), findsOneWidget);
  return l10n;
}

void main() {
  testWidgets('停用说明空间不足时自动换行，时长行不溢出（英文窄窗）',
      (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final l10n = await _pumpOffDialog(
      tester,
      db,
      const Locale('en'),
      const Size(360, 1200),
    );
    expect(tester.takeException(), isNull, reason: '窄弹窗不应有 RenderFlex 溢出');
    final text = find.text(l10n.setLockOffExplain);
    // Ahem 测试字宽于真实字体，窄弹窗下必折行
    expect(tester.getSize(text).height, greaterThan(24),
        reason: '空间不足应自动折成多行');
  });

  testWidgets('中文窄窗停用说明不溢出', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpOffDialog(tester, db, const Locale('zh'), const Size(360, 1200));
    expect(tester.takeException(), isNull, reason: '窄弹窗不应有 RenderFlex 溢出');
  });

  testWidgets('新安全码输入框（首设 / 更改）都带位数 placeholder', (tester) async {
    final db = LocalDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const size = Size(480, 1000);

    for (final hasPin in [false, true]) {
      final l10n = await _pumpDialog(
        tester,
        db,
        const Locale('en'),
        size,
        hasPin: hasPin,
      );
      expect(
        find.text(l10n.setLockNewPinHint),
        findsOneWidget,
        reason: hasPin ? '更改安全码时也要提示位数' : '首设安全码时要提示位数',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}

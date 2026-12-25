// WalletConnect 会话弹层布局回归（老板 2026-12-24）：
// 「扫码连接」固定在弹层底部，连接卡片过多时只滚动中间列表；
// 无连接时的空态也放在与已连接卡片同款的 Card 边框内。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/sheet_close_button.dart';
import 'package:dawn_wallet/walletconnect/wc_models.dart';
import 'package:dawn_wallet/walletconnect/wc_service.dart';
import 'package:dawn_wallet/walletconnect/wc_ui.dart';

Future<void> _openSheet(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showWcSessionsSheet(ctx),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('卡片过多时中间列表滚动，扫码连接按钮固定在底部', (tester) async {
    tester.view.physicalSize = const Size(420, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WcService.instance.sessions.value = [
      for (var index = 0; index < 8; index++)
        WcSessionInfo(
          topic: 'topic-$index',
          name: 'dApp $index',
          url: 'https://example$index.com',
          icons: const [],
          chains: const ['eip155:1'],
          accounts: const ['eip155:1:0xAbCd000000000000000000000000000000000001'],
          expiry: 0,
        ),
    ];
    addTearDown(() => WcService.instance.sessions.value = const []);

    await _openSheet(tester);

    expect(find.byKey(const ValueKey('wcSessionCard')), findsNWidgets(8));
    final scanButton = find.byType(FilledButton);
    expect(scanButton, findsOneWidget);
    final sheet = find.ancestor(
      of: scanButton,
      matching: find.byType(SheetFrame),
    );
    expect(tester.getBottomLeft(scanButton).dy,
        closeTo(tester.getBottomLeft(sheet).dy - 24, 1.5),
        reason: '扫码按钮应固定在弹层底部（底部 padding 24）');

    final firstCardTop = tester.getTopLeft(find.text('dApp 0')).dy;
    final scanButtonTop = tester.getTopLeft(scanButton).dy;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('dApp 0')).dy, lessThan(firstCardTop),
        reason: '卡片列表应可滚动');
    expect(tester.getTopLeft(scanButton).dy, closeTo(scanButtonTop, 1),
        reason: '滚动列表时扫码按钮不应跟着移动');
    expect(tester.takeException(), isNull);
  });

  testWidgets('暂无已连接 dApp 的空态放在卡片边框内', (tester) async {
    WcService.instance.sessions.value = const [];
    await _openSheet(tester);

    final ctx = tester.element(find.byType(SheetFrame));
    final emptyText = find.text(AppLocalizations.of(ctx)!.wcNoSessions);
    expect(emptyText, findsOneWidget);
    expect(
      find.ancestor(
        of: emptyText,
        matching: find.byKey(const ValueKey('wcEmptySessionCard')),
      ),
      findsOneWidget,
      reason: '空态应与已连接会话一样带卡片边框',
    );
    expect(find.text(AppLocalizations.of(ctx)!.wcDisconnectHint), findsNothing,
        reason: '链上授权提示不应常驻在会话弹层底部');
  });
}

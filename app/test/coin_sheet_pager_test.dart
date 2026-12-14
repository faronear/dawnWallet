// 币种弹层左右滑动换币（2026-12-14）：把整列币交给弹层，从点中的那枚开始，
// 横向翻页换币；外框（标题只会跟着内容换，关闭钮/更多菜单固定不动）。
//
// 这里只锁最核心的行为：点第 1 枚打开 → 标题是第 1 枚；向左拖 → 标题变第 2 枚。
// 余额查询在测试环境走 flutter_test 的假 HttpClient（400），失败态被就地吃掉。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

const _eth = WalletCoin(
  chain: 'ethereum',
  symbol: 'ETH',
  name: 'Ethereum',
  custom: false,
);
const _polygon = WalletCoin(
  chain: 'polygon',
  symbol: 'POL',
  name: 'Polygon',
  custom: false,
  sortOrder: 1,
);

Future<void> _openSheet(
  WidgetTester tester, {
  void Function(WalletCoin coin, bool visible)? onVisibilityChanged,
}) async {
  final account = WalletAccount(
    id: 'acc-1',
    name: 'T',
    mnemonic: _mnemonic,
    nextIndex: 1,
    order: 0,
  );
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showCoinSheet(
                context,
                account: account,
                coins: const [_eth, _polygon],
                initialIndex: 0,
                onVisibilityChanged: onVisibilityChanged,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // 弹层动画 + 首轮余额查询（假 HttpClient 直接失败）走有限轮 pump
  for (var round = 0; round < 8; round++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('鼠标按住左右拖也能翻页（桌面端）', (tester) async {
    // 桌面端 MaterialScrollBehavior.dragDevices 默认不含鼠标，翻页层单独
    // 放开了所有指针类型；这条用例守的就是「鼠标拖没反应」那个回归。
    await _openSheet(tester);

    await tester.drag(
      find.byType(PageView),
      const Offset(-600, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('POL @ Polygon', findRichText: true), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('从点中的那枚打开，向左拖翻到下一枚', (tester) async {
    await _openSheet(tester);

    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('ETH @ Ethereum', findRichText: true), findsOneWidget);
    expect(find.text('POL @ Polygon', findRichText: true), findsNothing);

    // 向左拖一整屏（视口宽 800），松手后翻到第 2 页
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('POL @ Polygon', findRichText: true), findsOneWidget);
    expect(find.text('ETH @ Ethereum', findRichText: true), findsNothing);

    // 翻回第 1 页
    await tester.drag(find.byType(PageView), const Offset(600, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('ETH @ Ethereum', findRichText: true), findsOneWidget);

    // 收尾：把弹层连同 31s 自动刷新定时器一起销毁
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('眼睛开关由弹层自己关：调用方只回传状态，不必再 pop', (tester) async {
    // 2026-12-14：曾一度在资产页回调里再加一次 Navigator.pop，靠「命中正在
    // 退场的同一条路由」才没出事——这里锁住「弹层自己关」，两边都 pop 的写法
    // 一旦时序变化就会把资产页弹掉。
    bool? toggled;
    await _openSheet(
      tester,
      onVisibilityChanged: (coin, visible) => toggled = visible,
    );
    expect(find.byIcon(Icons.visibility), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(toggled, isFalse, reason: '原本可见，点一下要回传 false');
    expect(find.byType(PageView), findsNothing, reason: '弹层应当自行关闭');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

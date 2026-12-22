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
import 'package:dawn_wallet/wallet/coin_sheet_draft_store.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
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

/// 从弹层顶部（标题行一带，避开输入框）横向拖一整屏，往返用。
Future<void> _swipe(WidgetTester tester, double dx) async {
  final rect = tester.getRect(find.byType(PageView));
  await tester.dragFrom(
    Offset(rect.center.dx, rect.top + 40),
    Offset(dx, 0),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _openSheet(
  WidgetTester tester, {
  void Function(WalletCoin coin, bool visible)? onVisibilityChanged,
  List<WalletCoin> coins = const [_eth, _polygon],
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
                coins: coins,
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

/// 标题行现在是「币名 Text + @链名灰色胶囊 Text」的 Row 组合（2026-12-17 起），
/// 不再是一个 Text.rich；按标题 Row 内两段文字同时匹配来定位当前页标题。
Finder _coinTitle(String symbol, String chain) {
  return find.byElementPredicate((element) {
    final widget = element.widget;
    if (widget is! Row) return false;
    // 区分外层整行标题 Row（眼睛钮 + 标题 + 徽标）与内层
    // [币名 Flexible, 间距, @链名 Flexible] 组合。
    if (widget.children.length != 3 ||
        widget.children[0] is! Flexible ||
        widget.children[2] is! Flexible) {
      return false;
    }
    final texts = <String>[];
    void collect(Element child) {
      final widget = child.widget;
      if (widget is Text && widget.data != null) texts.add(widget.data!);
      child.visitChildren(collect);
    }

    element.visitChildren(collect);
    return texts.length == 2 && texts[0] == symbol && texts[1] == '/$chain';
  });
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

    expect(_coinTitle('POL', 'Polygon'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('从点中的那枚打开，向左拖翻到下一枚', (tester) async {
    await _openSheet(tester);

    expect(find.byType(PageView), findsOneWidget);
    expect(_coinTitle('ETH', 'Ethereum'), findsOneWidget);
    expect(_coinTitle('POL', 'Polygon'), findsNothing);

    // 向左拖一整屏（视口宽 800），松手后翻到第 2 页
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(_coinTitle('POL', 'Polygon'), findsOneWidget);
    expect(_coinTitle('ETH', 'Ethereum'), findsNothing);

    // 翻回第 1 页
    await tester.drag(find.byType(PageView), const Offset(600, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(_coinTitle('ETH', 'Ethereum'), findsOneWidget);

    // 收尾：把弹层连同 31s 自动刷新定时器一起销毁
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });


  // 跨主网/测试币边界翻页（2026-12-14 老板实测）：弹层外框描边随当前币
  // 是否测试币切换——描边不能改变 Container 的包装层数（曾用
  // foregroundDecoration: null 切换，整棵子树重建、PageView 滚动位置跳回
  // 打开时那一页，左右滑动顺序就乱了）。这里用 [主网 ETH, 测试网 Sepolia,
  // 主网 POL] 三枚币锁住顺序。
  testWidgets('跨主网/测试币边界翻页，顺序与列表一致', (tester) async {
    await _openSheet(
      tester,
      coins: const [
        _eth,
        WalletCoin(
          chain: 'sepolia',
          symbol: 'ETH',
          name: 'Ethereum Sepolia',
          custom: false,
        ),
        _polygon,
      ],
    );
    expect(_coinTitle('ETH', 'Ethereum'), findsOneWidget);

    // 左滑 1：主网 → 测试网（描边出现）：必须真正翻到 Sepolia，不能弹回首页
    await _swipe(tester, -600);
    expect(
      _coinTitle('ETH', 'Ethereum Sepolia'),
      findsOneWidget,
    );

    // 左滑 2：测试网 → 主网（描边消失）：翻到 POL
    await _swipe(tester, -600);
    expect(_coinTitle('POL', 'Polygon'), findsOneWidget);

    // 右滑回退：测试网那页仍在原位（顺序不倒着乱跳）
    await _swipe(tester, 600);
    expect(
      _coinTitle('ETH', 'Ethereum Sepolia'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('眼睛设为隐藏只翻面：弹层留在原地，等用户自行关闭', (tester) async {
    // 2026-12-15：设为隐藏不再关弹层，只换成暖灰蒙版/合眼图标；设为显示也
    // 一样留在弹层里。两端都只回传状态，谁都别 pop——资产页回调里再补一次
    // pop 会命中同一条正在退场的路由，时序一变就把资产页本身弹掉。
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
    expect(find.byType(PageView), findsOneWidget, reason: '弹层不该关闭');
    expect(find.byIcon(Icons.visibility_off), findsOneWidget,
        reason: '设为隐藏后眼睛合上，但弹层仍展开在当前页');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('翻走再翻回：转账表单草稿仍在（不依赖页面保活）', (tester) async {
    // 2026-12-14：页面改成翻走即销毁（无限翻页 + 保活会让每页常驻），
    // 表单内容按地址存在 CoinSheetFormDraftStore（键含派生地址），翻回/
    // 重开都能接着填。
    const key = 'acc-1|ethereum';
    CoinSheetDraftStore.clear(key);
    CoinSheetFormDraftStore.clearAccount('acc-1');
    addTearDown(() {
      CoinSheetDraftStore.clear(key);
      CoinSheetFormDraftStore.clearAccount('acc-1');
    });

    await _openSheet(tester);
    // 切到转账 tab（可编辑输入框只剩收款地址/金额；「我的地址」已改成
    // InputDecorator 纯展示，不算 TextField）
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, '12.5');
    await tester.pump();
    // 输入框有焦点时横向拖动会被文本选择吃掉，先失焦；起点也避开输入框
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    // 左滑到第 2 枚：ETH 页被销毁（本次改动前会因为保活而常驻）
    await _swipe(tester, -600);
    expect(_coinTitle('POL', 'Polygon'), findsOneWidget);
    // 页面确实被销毁了（dispose 落草稿），不是靠保活把状态留在内存里。
    // 表单内容按地址存：断言必须落在「ETH 这个地址」的槽上，别用
    // values.any(...)——两枚币都在时那样抓不到串地址（2026-12-14 评审）。
    final ethKey = buildProgressKey(
      'acc-1',
      'ethereum',
      deriveEthereumAddress(_mnemonic),
    );
    expect(CoinSheetFormDraftStore.get(ethKey)?.amount, '12.5');

    // 翻回第 1 枚：重建后草稿恢复，仍停在转账 tab
    await _swipe(tester, 600);

    expect(find.byType(TextField), findsNWidgets(2), reason: '标签页选择也要恢复');
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '12.5',
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });


  testWidgets('眼睛切换只改当前币：滑到旁边币不跟着翻，滑回保留', (tester) async {
    await _openSheet(tester);
    expect(find.byIcon(Icons.visibility), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);

    await _swipe(tester, -600);
    expect(_coinTitle('POL', 'Polygon'), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsOneWidget,
        reason: '切 ETH 的可见性不应把同列表 POL 也翻成隐藏');
    expect(find.byIcon(Icons.visibility_off), findsNothing);

    await _swipe(tester, 600);
    expect(_coinTitle('ETH', 'Ethereum'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget,
        reason: '滑回 ETH 应保留刚才切换后的隐藏态');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('有顶部/底部安全区的真机（iPhone XR 尺寸）：弹层盖到币种列表', (tester) async {
    // iPhone XR：414×896，状态栏 48、底部小横条 34。弹层 route 会抹掉顶部
    // padding，必须从调用方 context 取真实 topInset。钱包名称行删掉后，
    // 顶部只留「状态栏 + 顶栏 + 8 间距」，弹层升高一个 kToolbarHeight 盖住
    // 币种列表区；底部 34 在弹层固定高度内让给内容做内边距。
    tester.view.physicalSize = const Size(414, 896);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    await _openSheet(tester);
    final pageRect = tester.getRect(find.byType(PageView));
    expect(pageRect.top, 48 + kToolbarHeight + 8);
    expect(pageRect.bottom, 896 - 34);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('键盘弹出时弹层底缘抬到键盘上沿（老板 2026-12-22）', (tester) async {
    // 手机键盘弹出只改 viewInsets.bottom，不改 size.height（adjustPan 语义）。
    // 弹层顶缘保持顶栏下不动，底缘抬到键盘上沿，发送钮可滚入视野不被盖住。
    const keyboardHeight = 300.0;
    tester.view.physicalSize = const Size(414, 896);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 34);
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboardHeight);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);

    await _openSheet(tester);
    final pageRect = tester.getRect(find.byType(PageView));
    // 顶缘仍在「状态栏 + 顶栏 + 8」（键盘不改顶缘）
    expect(pageRect.top, 48 + kToolbarHeight + 8);
    // 底缘 = 屏幕底 − 键盘高 − 底部小横条（SafeArea 仍在固定高度内消化）
    expect(pageRect.bottom, 896 - keyboardHeight - 34);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

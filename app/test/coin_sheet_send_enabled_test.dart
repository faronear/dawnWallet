// 发送钮可用态（2026-12-14 老板拍板）：只判「必填项非空」挡不住半成品输入——
// "."、"1..3"、"0" 都点得动，只能等发送时报错。改成金额必须能解析出 > 0。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/widgets/busy_button.dart';
import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/coin_sheet_draft_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/coin_sheet_runtime_store.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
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

const _btc = WalletCoin(
  chain: 'bitcoin',
  symbol: 'BTC',
  name: 'Bitcoin',
  custom: false,
);

const _ton = WalletCoin(
  chain: 'ton',
  symbol: 'GRAM',
  name: 'Gram',
  custom: false,
  decimals: 9,
);

const _sol = WalletCoin(
  chain: 'solana',
  symbol: 'SOL',
  name: 'Solana',
  custom: false,
  decimals: 9,
);

const _tonJetton = WalletCoin(
  chain: 'ton',
  symbol: 'JET',
  name: 'Test Jetton',
  custom: true,
  contractAddress:
      '0:8a4a297c2cea88109d8ef6ba4e8ec885e6f4e01801a5e26bcd7a0c61dc96c357',
  decimals: 9,
);

/// USDT 类 jetton：6 位小数（审查 P1——不能按 TON 原生 9 位解析）
const _usdtJetton = WalletCoin(
  chain: 'ton',
  symbol: 'USDT',
  name: 'USD Tether',
  custom: true,
  contractAddress:
      '0:8a4a297c2cea88109d8ef6ba4e8ec885e6f4e01801a5e26bcd7a0c61dc96c357',
  decimals: 6,
);

Future<void> _openTransferTab(
  WidgetTester tester, {
  WalletCoin coin = _eth,
  String? initialBalance,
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
                coins: [coin],
                initialBalanceFor: initialBalance == null
                    ? null
                    : (_) => initialBalance,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  // 用底部 tab 的图标定位（按文字会撞上页面标题「转账」；且上一个用例
  // 可能已把同币的 tab 草稿留在转账页，弹层一开就是双份「转账」）。
  await tester.tap(find.byIcon(Icons.send));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// 转账 tab 的可编辑输入框：0=收款地址 1=金额（只读的「我的地址」等
/// readOnly 字段跳过；收款/历史 tab 没有可编辑输入框）。
Future<void> _fillForm(
  WidgetTester tester, {
  required String to,
  required String amount,
}) async {
  final editable = find.byWidgetPredicate((w) => w is TextField && !w.readOnly);
  await tester.enterText(editable.at(0), to);
  await tester.enterText(editable.at(1), amount);
  await tester.pump();
}

bool _sendEnabled(WidgetTester tester) =>
    tester.widget<BusyFilledButton>(find.byType(BusyFilledButton)).onPressed !=
    null;

void main() {
  // 进程级草稿 store 会跨用例残留（例如上一个用例把同币的 tab 停在转账页，
  // 下一个用例弹层一开就在转账页，标题和 tab 都叫「转账」）。
  setUp(() {
    CoinSheetDraftStore.clearAll();
    CoinSheetFormDraftStore.clearAll();
    CoinSheetRuntimeStore.clearAll();
    SendProgressStore.clearAll();
  });

  testWidgets('金额为空/0/半成品时发送钮禁用，能解析出正数才启用', (tester) async {
    await _openTransferTab(tester);

    // 地址填了、金额还没填：禁用
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '');
    expect(_sendEnabled(tester), isFalse, reason: '金额为空不该可点');

    // 地址没填、金额有效：禁用
    await _fillForm(tester, to: '', amount: '0.5');
    expect(_sendEnabled(tester), isFalse, reason: '地址为空不该可点');

    // 半成品输入一律禁用：只有小数点 / 多个小数点 / 全零
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '.');
    expect(_sendEnabled(tester), isFalse, reason: '单独的小数点不该可点');
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '1..3');
    expect(_sendEnabled(tester), isFalse, reason: '多个小数点不该可点');
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '0');
    expect(_sendEnabled(tester), isFalse, reason: '0 不该可点');
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '0.000');
    expect(_sendEnabled(tester), isFalse, reason: '0.000 等价于 0，不该可点');

    // 有效正数：启用
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '0.5');
    expect(_sendEnabled(tester), isTrue);
    await _fillForm(tester, to: '0x1234567890123456789012345678901234567890', amount: '.5');
    expect(_sendEnabled(tester), isTrue, reason: '省略整数部分的 .5 也是有效金额');

    // 收尾：拆掉弹层，别把 31s 刷新定时器留到测试结束
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('按币种精度解析：BTC 第 9 位小数不可发送', (tester) async {
    await _openTransferTab(tester, coin: _btc);

    await _fillForm(tester, to: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', amount: '0.000000001');
    expect(_sendEnabled(tester), isFalse, reason: 'BTC 只到 8 位小数，超出精度不该可点');

    await _fillForm(tester, to: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', amount: '0.00000001');
    expect(_sendEnabled(tester), isTrue, reason: '1 satoshi 是有效金额');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  // Taproot 抽屉能发送（2026-12-14 三期：P2TR 输入走 BIP341 摘要 + BIP340
  // Schnorr 签名，UTXO 扫描含 Taproot 地址）——表单校验与其它抽屉同一套。
  testWidgets('Taproot 抽屉：金额有效即可发送', (tester) async {
    await _openTransferTab(tester, coin: _btc);

    // 切到收款 tab 把抽屉换成 Taproot，再回转账 tab
    await tester.tap(find.text('收款'));
    await tester.pump();
    await tester.tap(find.text('Taproot'));
    await tester.pump();
    await tester.tap(find.text('转账'));
    await tester.pump();

    await _fillForm(tester, to: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', amount: '0.1');
    expect(_sendEnabled(tester), isTrue, reason: 'Taproot 抽屉可以发送');
    await _fillForm(tester, to: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', amount: '0');
    expect(_sendEnabled(tester), isFalse, reason: '金额校验对 Taproot 同样生效');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  // 转账表单右侧图标与边框的间距要一致（2026-12-15 老板实测，2026-12-18
  // 基准更新）：「我的地址」拷贝钮已移入余额胶囊，对齐基准换成 7e285ee 的
  // 金额行币种——Paste/Scan 的可见右缘（suffix right 10 + 图标自带 6 = 16）
  // 应与金额币种 Text 的 right:16 齐平，即三者右缘一致。
  testWidgets('目标地址 Paste/Scan 与金额币种可见右缘对齐', (tester) async {
    await _openTransferTab(tester);

    double rightGap(IconData icon) {
      final iconFinder = find.byIcon(icon);
      final decoratorFinder = find.ancestor(
        of: iconFinder,
        matching: find.byType(InputDecorator),
      );
      final iconRect = tester.getRect(iconFinder);
      final decoratorRect = tester.getRect(decoratorFinder);
      return decoratorRect.right - iconRect.right;
    }

    final pasteGap = rightGap(Icons.content_paste);
    final scanGap = rightGap(Icons.qr_code_scanner);
    // 两钮在同一行，右缘天然不同：扫码钮在最右。iconRect 含 _LabeledIconAction
    // 自带 horizontal:6，可见右缘 = suffix right 10 + 6 = 16，与金额币种
    // Text 的 right:16 齐平（7e285ee 的对齐基准；实测 16.25，浮点误差）。
    expect(scanGap, closeTo(16, 1));
    expect(pasteGap, greaterThan(scanGap));

    // 地址框与金额框同宽的校验在窄窗口资产卡用例覆盖；这里只锁定
    // 扫码钮可见右缘 = 16 的对齐基准（7e285ee）。

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('EVM 手续费轴：三档 gwei 可点，换算原生币手续费', (tester) async {
    await _openTransferTab(tester);
    // RPC 在测试环境取不到 gasPrice → 兜底 1 gwei（前缀 ≈）
    expect(find.textContaining('gwei * 21000 gas ='), findsOneWidget);
    expect(find.text('慢'), findsOneWidget);
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('快'), findsOneWidget);
    // gasPrice 兜底：慢档不再打 0.9 折，慢/标准同为 1 gwei
    expect(find.text('1 gwei'), findsNWidgets(2));
    expect(find.text('1.25 gwei'), findsOneWidget);
    // 三档标注等宽横排，不能再叠在一起；且与滑块轨道上对应位置对齐
    final slowCenter = tester.getCenter(find.text('慢'));
    final normalCenter = tester.getCenter(find.text('标准'));
    final fastCenter = tester.getCenter(find.text('快'));
    expect(normalCenter.dx - slowCenter.dx, greaterThan(30));
    expect(fastCenter.dx - normalCenter.dx, greaterThan(30));
    final sliderRect = tester.getRect(find.byType(Slider));
    expect(slowCenter.dx, closeTo(sliderRect.left + sliderRect.width / 6, 1.0));
    expect(
      normalCenter.dx,
      closeTo(sliderRect.left + sliderRect.width / 2, 1.0),
    );
    expect(
      fastCenter.dx,
      closeTo(sliderRect.left + sliderRect.width * 5 / 6, 1.0),
    );
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      closeTo(0.5, 0.001),
    );

    await tester.ensureVisible(find.text('快'));
    await tester.pump();
    await tester.tap(find.text('快'));
    await tester.pump();
    expect(find.textContaining('≈1.25 gwei * 21000 gas ='), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      closeTo(5 / 6, 0.001),
    );
    expect(
      find.textContaining('ETH'),
      findsWidgets,
      reason: '手续费显示的是链原生币 ETH，不是代币符号',
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('地址行拷贝是「图标 + 复制」胶囊，宽热区但不撑高行高', (tester) async {
    await _openTransferTab(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    )!;
    // IconButton 的 Material 盒（哪怕 shrinkWrap 也 24×24，默认 padded 48）
    // 会把地址行撑高；现在两处拷贝钮都是「图标 + Copy/复制」文字胶囊。
    final copyIconButton = find.byWidgetPredicate(
      (w) =>
          w is IconButton &&
          w.icon is Icon &&
          (w.icon as Icon).icon == Icons.copy_rounded,
    );
    expect(copyIconButton, findsNothing);
    final copyIcon = find.byWidgetPredicate(
      (w) => w is Icon && w.icon == Icons.copy_rounded,
    );
    expect(copyIcon, findsWidgets);
    expect(
      tester.getRect(copyIcon.first).height,
      18,
      reason: '余额胶囊的拷贝图标本身 18px，没有按钮背景盒',
    );
    // 文字胶囊：横向热区够宽方便手机点按，高度仍贴文字行不涨行高。
    final copyLabel = find.text(l10n.assetPageCopyAction);
    expect(copyLabel, findsWidgets);
    final capsule = find.ancestor(
      of: copyIcon.first,
      matching: find.byWidgetPredicate((w) => w is Container),
    );
    final capsuleRect = tester.getRect(capsule.first);
    expect(capsuleRect.width, greaterThan(45));
    expect(capsuleRect.height, lessThan(26));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('TON 手续费只读展示固定网络费与提示', (tester) async {
    await _openTransferTab(tester, coin: _ton);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    )!;
    expect(find.text(l10n.coinSheetTonFeeFixedHint), findsOneWidget);
    expect(find.textContaining('≈ 0.0005'), findsOneWidget);
    expect(find.byType(Slider), findsNothing, reason: 'TON 手续费不可调，不显示费率滑块');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('余额不足时发送按钮禁用（原生 TON 含手续费）', (tester) async {
    await _openTransferTab(tester, coin: _ton, initialBalance: '0.001');

    // 0.01 + 典型 gas 0.0005 远超余额 0.001
    await _fillForm(
      tester,
      to: 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs',
      amount: '0.01',
    );
    expect(_sendEnabled(tester), isFalse, reason: '余额不足不该可点');

    // 地址清空后仍禁用（其它校验照常生效）
    await _fillForm(tester, to: '', amount: '0.0001');
    expect(_sendEnabled(tester), isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('合约代币金额只与代币余额比（不把本币押金混进余额不足）',
      (tester) async {
    await _openTransferTab(
      tester,
      coin: _usdtJetton,
      initialBalance: '1',
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    )!;
    const to = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';

    await _fillForm(tester, to: to, amount: '2');
    expect(find.text(l10n.transferAmountInsufficient), findsOneWidget);
    expect(_sendEnabled(tester), isFalse);

    // 金额在代币余额内：金额框不再报余额不足；原生余额未查到时不误报手续费不足
    await _fillForm(tester, to: to, amount: '0.5');
    expect(find.text(l10n.transferAmountInsufficient), findsNothing);
    expect(find.text(l10n.transferFeeInsufficient('GRAM')), findsNothing);
    expect(_sendEnabled(tester), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('jetton 按各自 decimals 校验金额精度（USDT 6 位）', (tester) async {
    await _openTransferTab(tester, coin: _usdtJetton);

    const to = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
    // 第 7 位小数超出 6 位精度 → 禁用（修复前按 9 位会误放行）
    await _fillForm(tester, to: to, amount: '0.0000001');
    expect(_sendEnabled(tester), isFalse);
    // 6 位精度内 → 可发送
    await _fillForm(tester, to: to, amount: '0.000001');
    expect(_sendEnabled(tester), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('TON jetton 押金轴：低/标准/高三档，默认 0.05 可改', (tester) async {
    await _openTransferTab(tester, coin: _tonJetton);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    )!;
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text(l10n.feeTierLow), findsOneWidget);
    expect(find.text(l10n.feeTierNormal), findsOneWidget);
    expect(find.text(l10n.feeTierHigh), findsOneWidget);
    expect(find.text('≈ 0.05 GRAM'), findsOneWidget); // TON 原生币官方新名 GRAM
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      closeTo(0.5, 0.001),
      reason: '默认停「标准」档 0.05',
    );

    // TON 附言不限长度：UI 默认 1 行，随输入长到最多 3 行再滚动
    final commentField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == l10n.assetPageTonCommentTitle,
      ),
    );
    expect(commentField.minLines, 1);
    expect(commentField.maxLines, 3);
    expect(commentField.maxLength, isNull);

    await tester.ensureVisible(find.text(l10n.feeTierHigh));
    await tester.pump();
    await tester.tap(find.text(l10n.feeTierHigh));
    await tester.pump();
    expect(find.text('≈ 0.2 GRAM'), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      closeTo(5 / 6, 0.001),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('余额不足时发送钮禁用、转账标签仍可点且点击后金额框标红',
      (tester) async {
    await _openTransferTab(tester, coin: _ton, initialBalance: '0.001');
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).last),
    )!;
    await _fillForm(
      tester,
      to: 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs',
      amount: '0.01',
    );
    expect(find.text(l10n.transferAmountInsufficient), findsOneWidget);
    expect(_sendEnabled(tester), isFalse);
    final dockEnabled = tester
            .widget<InkWell>(
              find.ancestor(
                of: find.byIcon(Icons.send),
                matching: find.byType(InkWell),
              ),
            )
            .onTap !=
        null;
    expect(dockEnabled, isTrue);

    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    final amountDecorator = tester.widget<InputDecorator>(
      find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.controller?.text == '0.01',
        ),
        matching: find.byType(InputDecorator),
      ),
    );
    final color =
        (amountDecorator.decoration.enabledBorder! as OutlineInputBorder)
            .borderSide
            .color;
    expect(color.r, greaterThan(0.6));
    expect(color.r, greaterThan(color.g * 3));
    expect(color.r, greaterThan(color.b * 3));
    expect(find.text(l10n.transferAmountInsufficient), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  // Solana 免租下限预检失败走与转账失败同一反馈区（老板 2026-12-27）：
  // 新起一轮把红色失败行落在 Send 按钮下方，不弹 PIN、不改金额。
  testWidgets('Solana 免租下限失败反馈在 Send 按钮下方红色显示', (tester) async {
    const message = '收款地址需至少 0.00065 SOL 才能激活';
    final key = buildProgressKey(
      'acc-1',
      'solana',
      deriveSolanaAddressMemo(_mnemonic, index: 0),
    );
    final round = DateTime.now();
    SendProgressStore.startRound(key, round);
    SendProgressStore.appendForRound(
      key,
      round,
      busy: false,
      failed: true,
      line: message,
    );

    await _openTransferTab(tester, coin: _sol);

    final sendButton = find.byType(BusyFilledButton);
    expect(sendButton, findsOneWidget);
    expect(find.text(message), findsOneWidget);
    expect(
      tester.getRect(find.text(message)).top,
      greaterThan(tester.getRect(sendButton).bottom),
      reason: '免租提示必须在 Send 按钮下方',
    );
    final textStyle = tester.widget<Text>(find.text(message)).style!;
    expect(textStyle.color, Colors.red);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

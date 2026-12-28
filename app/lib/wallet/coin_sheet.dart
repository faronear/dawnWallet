/// 币种弹层（2026-12-05）：点击资产页的币种卡，从底部弹出（einz 弹层同款：
/// 标题行 + 右上关闭钮）。内容 = 余额、收款地址、收款/转账入口。
///
/// 原生币（ETH）与合约代币（ERC-20）共用本弹层：按 [WalletCoin] 是否带
/// 合约地址区分余额/转账路径。交易明细暂未实现（公共 RPC 拉不到历史交易，
/// 后续接浏览器 API 或本地落库）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/secure_store.dart';
import '../l10n/app_localizations.dart';
import '../theme/type_tokens.dart';
import '../widgets/address_scan_dialog.dart';
import '../widgets/breathing_usd_text.dart' show BreathingUsdText;
import '../widgets/busy_button.dart';
import '../widgets/clickable.dart';
import '../widgets/middle_ellipsis_text.dart';
import '../widgets/send_confirm_dialog.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import '../widgets/top_notice.dart';
import 'btc_client.dart';
import 'btc_faucet.dart';
import 'coin_sheet_draft_store.dart';
import 'coin_sheet_history_store.dart';
import 'coin_sheet_runtime_store.dart';
import 'evm_fee.dart';
import 'faucet_feedback_store.dart';
import 'fee_tier.dart';
import 'history_client.dart';
import 'jetton_client.dart';
import 'price_service.dart' show defaultPriceProvider;
import 'recipient_address.dart' show isValidRecipientAddress;
import 'private_key.dart';
import 'ton_client.dart';
import 'ton_faucet.dart';
import 'ton_native.dart';
import 'wallet_error.dart';
import 'ton_wallet_signer.dart';
import 'usd_valuation.dart' show UsdValuation, kBalancePending;
import 'wallet_core.dart';
import 'watch_address.dart'
    show btcWalletForWatch, derivedForWatchAddress, detectWatchAddress, tonWalletForWatch;
import 'rpc_client.dart';
import 'send_progress_store.dart';
import 'solana_client.dart'
    show
        SolanaRentBelowMinimumException,
        SolanaRpcClient,
        SolanaRpcError,
        SolanaSignatureStatus,
        ensureSolanaRentExemptRecipient,
        sendSolanaTokenTransfer,
        sendSolanaTransfer,
        solanaRpcUrl,
        solanaRpcUrls;
import 'solana_core.dart'
    show
        lamportsToSolString,
        parseSolAmountToLamports,
        solanaAtaRentEstimateLamports,
        solanaBaseFeeLamports;
import 'wallet_coin_store.dart';
import 'wallet_store.dart';

/// 余额/历史「尚未获取或正在刷新」的呼吸三点占位（与 asset_page.dart 的
/// balancePending 同款；老板 2026-12-17：统一用常量，别在多处硬编码 '...'）。
const String balancePending = kBalancePending;

/// 抽屉选择器与资产卡「地址类型」小标签共用的命名，统一取 l10n。
/// 之前资产卡把 1 硬编码成 'Legacy'、抽屉已改成 P2PKH，同一地址两处叫法不一致。
String btcAddressTypeLabel(AppLocalizations l10n, int type) => switch (type) {
  0 => l10n.assetPageBtcSegwitLabel,
  1 => l10n.assetPageBtcLegacyLabel,
  2 => l10n.assetPageBtcP2shLabel,
  _ => l10n.assetPageBtcTaprootLabel,
};

/// TON 抽屉与资产卡共用的合约版本命名。
String tonContractVersionLabel(AppLocalizations l10n, int version) =>
    version == 1 ? l10n.assetPageTonV4Label : l10n.assetPageTonV5Label;

/// TON jetton 押金是否超过本币（GRAM）余额（纯函数便于单测，老板 2026-12-23）。
/// 押金之外还得留一点 TON 付外层 gas（典型 ~0.0005 TON），否则余额恰好等于
/// 押金时红字不显示、广播却因 gas 不足失败（主题 C）。
bool tonJettonFeeExceedsNativeBalance(
  int? nativeNanoton,
  double deposit, {
  int typicalGasNanoton = 500000,
}) {
  if (nativeNanoton == null) return false;
  return BigInt.from(nativeNanoton) <
      tonJettonDepositToNanoton(deposit) +
          BigInt.from(typicalGasNanoton);
}

/// 链 id → 区块链浏览器「交易页」基址（老板 2026-12-14：广播成功就挂
/// 链接，用户第一时间去浏览器看进度）；null = 该链未接浏览器。TON 交易
/// 哈希广播时拿不到（sendBoc 无返回），不走这里。
String? explorerTxUrl(String chain, String txid) {
  const bases = <String, String>{
    'ethereum': 'https://etherscan.io/tx/',
    'sepolia': 'https://sepolia.etherscan.io/tx/',
    'bitcoin': 'https://mempool.space/tx/',
    'bitcoin-testnet': 'https://mempool.space/testnet/tx/',
    'polygon': 'https://polygonscan.com/tx/',
    'polygon-amoy': 'https://amoy.polygonscan.com/tx/',
    'bsc': 'https://bscscan.com/tx/',
    // TON 交易页格式与上面不同（/transaction/<hex hash>），用哨兵在下方
    // 单独拼；txid 来自 tonTxHashToHex，已是 hex（tonviewer 不认 base64）。
    'ton': 'https://tonviewer.com/transaction/',
    'ton-testnet': 'https://testnet.tonviewer.com/transaction/',
    'solana': 'https://solscan.io/tx/',
    'solana-devnet': 'https://solscan.io/tx/',
  };
  final base = bases[chain];
  if (base == null) return null;
  return chain == 'solana-devnet' ? '$base$txid?cluster=devnet' : '$base$txid';
}

/// 链 id → 区块链浏览器「地址页」基址（老板 2026-12-12：弹层里的地址
/// 可点击跳浏览器）；null = 该链未接浏览器。
String? explorerAddressUrl(String chain, String address) {
  const bases = <String, String>{
    'ethereum': 'https://etherscan.io/address/',
    'sepolia': 'https://sepolia.etherscan.io/address/',
    'bitcoin': 'https://mempool.space/address/',
    'bitcoin-testnet': 'https://mempool.space/testnet/address/',
    'polygon': 'https://polygonscan.com/address/',
    'polygon-amoy': 'https://amoy.polygonscan.com/address/',
    'bsc': 'https://bscscan.com/address/',
    'ton': 'https://tonviewer.com/',
    'ton-testnet': 'https://testnet.tonviewer.com/',
    'solana': 'https://solscan.io/account/',
    'solana-devnet': 'https://solscan.io/account/',
  };
  final base = bases[chain];
  if (base == null) return null;
  return chain == 'solana-devnet'
      ? '$base$address?cluster=devnet'
      : '$base$address';
}

/// 弹出币种弹层。
///
/// 2026-12-14 起支持左右滑动换币：传入整个 [coins] 列表，弹层内 PageView
/// 横向翻页（外框/关闭钮固定不动，只有内容跟着换）。隐藏币与可见币各自
/// 一套列表，不混在一起翻。
Future<void> showCoinSheet(
  BuildContext context, {
  required WalletAccount account,

  /// 可翻页的币种列表（通常就是资产页当前那一列：可见币列表或隐藏币托盘）。
  required List<WalletCoin> coins,

  /// 打开时停在第几页（点哪枚就从哪枚开始）。
  int initialIndex = 0,
  bool hidden = false,

  /// 显示开关切换（按枚回调）。
  void Function(WalletCoin coin, bool visible)? onVisibilityChanged,

  /// 每枚币的初值（列表页已知的余额/失败态，老板 2026-12-11 / 2026-12-13）：
  /// 打开弹层那一下就和列表一致，不用先看三个点。按枚回调，翻页时各取各的。
  String? Function(WalletCoin coin)? initialBalanceFor,
  bool Function(WalletCoin coin)? initialFailedFor,

  /// 资产页共用的 USD 估值快照（老板 2026-12-25）：弹层余额胶囊按同一份
  /// 币价实时算单价与资产价；null = 不显示美元价行。
  UsdValuation? valuation,

  /// 弹层刷新余额时顺带触发资产页取价（老板 2026-12-25）：让单价与资产价
  /// 在弹层刷新期间同步呼吸，复用资产页同一份币价快照与在途守卫。
  VoidCallback? onRefreshPrices,

  /// 弹层内一次刷新的结果（按枚回调，老板 2026-12-11 起为「金额回传」，
  /// 2026-12-13 扩成「金额 + 失败态」）：列表页据此同步数字与颜色。
  void Function(WalletCoin coin, String value, {required bool failed})?
  onBalanceResult,

  /// 抽屉切换（TON V5/V4、BTC SegWit/...）即时回传：列表页据此立刻同步
  /// 新地址的余额槽位与抽屉标签，不等余额查询回来（老板 2026-12-18）。
  void Function(WalletCoin coin, String value, {required bool failed})?
  onDrawerChanged,
}) {
  // 弹层 route 的 builder context 已被 removePadding(removeTop: true) 抹掉
  // 顶部安全区（showModalBottomSheet 内部行为），必须从调用方 context 取
  // 真实顶部安全区，否则计算高度时少减一个状态栏高度，真机（如 iPhone XR）
  // 上弹层会顶到钱包信息栏、遮住钱包名称。
  // 弹层上沿留「顶部安全区 + 顶栏标题条 + 8 间距」。原先还要再留一条钱包
  // 名称条（共 2 × kToolbarHeight），老板 2026-12-21 删掉那一行后改为只留
  // 顶栏，弹层升高一个 kToolbarHeight，直接盖到币种列表区。
  final topInset = MediaQuery.paddingOf(context).top;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _CoinSheetPager(
      account: account,
      coins: coins,
      initialIndex: initialIndex,
      hidden: hidden,
      topInset: topInset,
      initialBalanceFor: initialBalanceFor,
      initialFailedFor: initialFailedFor,
      valuation: valuation,
      onRefreshPrices: onRefreshPrices,
      onVisibilityChanged: onVisibilityChanged,
      onBalanceResult: onBalanceResult,
      onDrawerChanged: onDrawerChanged,
    ),
  );
}

/// 弹层外框 + 横向翻页（2026-12-14）：外框（高度/底色/圆角/关闭钮/更多
/// 菜单）固定不动，PageView 里每页是一枚币的 [_CoinSheetBody]。
///
/// 每页**不**保活（2026-12-14 改）：虚拟副本可以无限翻，保活会让访问过的
/// 每一页常驻；翻走即销毁，表单草稿按「账户|coin.key」存在
/// CoinSheetDraftStore，翻回时恢复。31s 自动刷新只跑在当前页（active）。
class _CoinSheetPager extends StatefulWidget {
  const _CoinSheetPager({
    required this.account,
    required this.coins,
    this.initialIndex = 0,
    this.hidden = false,
    required this.topInset,
    this.initialBalanceFor,
    this.initialFailedFor,
    this.valuation,
    this.onRefreshPrices,
    this.onVisibilityChanged,
    this.onBalanceResult,
    this.onDrawerChanged,
  });

  final WalletAccount account;
  final List<WalletCoin> coins;
  final int initialIndex;
  final bool hidden;

  /// 调用方测得的顶部安全区高度（弹层 route 内会被抹成 0）。
  final double topInset;
  final String? Function(WalletCoin coin)? initialBalanceFor;
  final bool Function(WalletCoin coin)? initialFailedFor;
  final UsdValuation? valuation;
  final VoidCallback? onRefreshPrices;
  final void Function(WalletCoin coin, bool visible)? onVisibilityChanged;
  final void Function(WalletCoin coin, String value, {required bool failed})?
  onBalanceResult;
  final void Function(WalletCoin coin, String value, {required bool failed})?
  onDrawerChanged;

  @override
  State<_CoinSheetPager> createState() => _CoinSheetPagerState();
}

class _CoinSheetPagerState extends State<_CoinSheetPager> {
  // 币种列表可能在「打开弹层」到「点按」之间被后台重载，而 WalletCoin 未
  // 覆写 ==（indexOf 走 identity 比较）——过期实例会拿到 -1，导致没有任何
  // 页 active 的静默死弹层。钳进合法范围，越界回退 0（评审 P2）。
  late final int _initialIndex = widget.coins.isEmpty
      ? 0
      : widget.initialIndex.clamp(0, widget.coins.length - 1);

  /// 无限循环翻页（老板 2026-12-14）：PageView 摆 [copies] 份列表的虚拟页，
  /// 起点放正中那份，itemBuilder/onPageChanged 按取模映射回真实币种——
  /// 两头都翻不出去，转一整圈回到同一枚币。虚拟页只按需构建，无额外开销；
  /// 同一枚币的草稿按「账户|coin.key」存在 CoinSheetDraftStore，翻回/重开都恢复。
  static const int _copies = 20001;
  late final int _startPage =
      (_copies ~/ 2) * widget.coins.length + _initialIndex;

  late final PageController _controller = PageController(
    initialPage: _startPage,
  );

  /// 当前停在第几页（真实币种下标，已取模）：只有这一页算「活跃」
  /// （呼吸/自动刷新/定时器按它开关）。
  late int _index = _initialIndex;

  /// 弹层内各币自己的隐藏态覆盖（老板 2026-12-15）：眼睛切换只改当前这枚币，
  /// 同列表其他币维持各自状态；键是 coin.key，缺省用打开弹层时的 widget.hidden。
  /// 旧列表不随切换重建，滑走再滑回也能保持刚才切过的状态，直到重开弹层。
  final Map<String, bool> _hiddenByKey = {};

  bool _hiddenFor(WalletCoin coin) => _hiddenByKey[coin.key] ?? widget.hidden;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 右上角更多菜单钮（老板 2026-12-11）：目前是占位，将来放「编辑/删除
  /// 币种」等菜单项。样式与关闭钮同款圆形淡灰底。
  Widget _moreMenuButton() {
    return IconButton(
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.05),
        shape: const CircleBorder(),
      ),
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      iconSize: 18,
      color: Theme.of(context).colorScheme.outline,
      icon: Icon(
        Icons.more_horiz,
        semanticLabel: AppLocalizations.of(context)?.more,
      ),
      onPressed: () {
        // 占位：尚未接菜单
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // 底色恒白（老板 2026-12-15）：隐藏币弹层不再加暖灰蒙版——旧列表切换
    // 可见性后不会整组变色，隐藏态由合眼图标/币名删除线/二维码透明底区分。
    final bg = Colors.white;
    // 测试币的详情弹层加同色（亮青绿 #00BFA5）外边框（老板 2026-12-14），
    // 与资产页测试币卡片描边呼应；按当前翻到的币种实时切换。
    final borderColor = widget.coins[_index].isTestnet
        ? const Color(0xFF00E676)
        : null;
    // 键盘弹出时把弹层抬到键盘上沿（老板 2026-12-22）：showModalBottomSheet
    // 不会自动加 viewInsets 底部内边距，固定高度的弹层底缘仍钉在屏幕底，
    // 手机键盘会盖住手续费与发送钮。做法：容器高度减键盘高 + 底部补同高
    // Padding——弹层顶缘保持原位（仍在顶栏下），底缘抬到键盘上沿，内容区
    // 随之缩短，发送钮可随滚动进入视野。adjustResize 平台 size 已缩小、
    // viewInsets.bottom=0，此式自然退化为原高度，不会重复扣减。
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // 点弹层内非输入区收键盘由根部 DismissKeyboard 统一处理（老板 2026-12-22），
    // 这里只负责把弹层抬到键盘上沿。
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Container(
      // 撑满遮住整个列表（老板 2026-12-13）：顶部只留状态栏 + 顶栏标题条
      // + 8 间距。原先还留一条钱包名称条（Logo/账户名所在行），那行已删，
      // 2026-12-21 改为只扣一个 kToolbarHeight，弹层升高盖到币种列表区。
      // 高度只扣顶部安全区；底部安全区由容器内的 SafeArea 在固定高度内
      // 消化（原先把 SafeArea 包在容器外，会把整个弹层再向上推一个底部
      // 安全区的距离，iPhone XR 等有底部小横条的机型因此遮住钱包名称栏）。
      height: kSheetMaxHeight(MediaQuery.sizeOf(context).height, widget.topInset) -
          keyboardInset,
      // 圆角与 Material 3 bottom sheet 默认值一致
      decoration: ShapeDecoration(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      // 描边放 foregroundDecoration 而不是 decoration 的 side（2026-12-14）：
      // Container 会把 decoration 的 border 当成内边距 inset 子内容（2.6px
      // 两侧 → 子树尺寸从 640×480 变 634.8×474.8 的分数值），而无限循环
      // PageView（20001 页）在分数 itemExtent 下会踩 Flutter 的
      // 「scrollExtent 不是 itemExtent 整数倍」精度断言，测试直接挂；
      // foreground 只画不收边，内容尺寸与加描边前完全一致。
      //
      // 且**不能写成 borderColor == null ? null : ...**：传 null 时 Container
      // 少包一层 DecoratedBox，整棵子树会被重建——PageView 的 ScrollPosition
      // 与各页 State 全丢，翻到测试币那一刻滚动位置跳回打开时那一页，左右
      // 滑动的顺序就乱了（2026-12-14 老板实测）。side 在 BorderSide.none 与
      // 有色之间切换只是属性变化，树形不变。
      foregroundDecoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          side: borderColor == null
              ? BorderSide.none
              : BorderSide(color: borderColor, width: 2.6),
        ),
      ),
      child: SafeArea(
        child: SheetFrame(
          topRight: _moreMenuButton(),
          // 桌面端默认不把鼠标计入滚动手势（MaterialScrollBehavior.dragDevices
          // 只有 touch/stylus/trackpad），结果就是「鼠标按住左右拖没反应」；
          // 触控板双指滑动是另一条路径（PointerPanZoomEvent），本来就能翻。
          // ScrollConfiguration 会传给整个子树：弹层内的纵向滚动区也一并
          // 放开鼠标拖动——上下/左右都能拖着走，体验一致（老板 2026-12-14
          // 拍板保留，勿收窄作用域）。
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.coins.length * _copies,
              onPageChanged: (page) =>
                  setState(() => _index = page % widget.coins.length),
              itemBuilder: (context, page) {
                final index = page % widget.coins.length;
                final coin = widget.coins[index];
                return _CoinSheetBody(
                  account: widget.account,
                  coin: coin,
                  hidden: _hiddenFor(coin),
                  active: index == _index,
                  initialBalance: widget.initialBalanceFor?.call(coin),
                  initialFailed: widget.initialFailedFor?.call(coin) ?? false,
                  valuation: widget.valuation,
                  onRefreshPrices: widget.onRefreshPrices,
                  onVisibilityChanged: (visible) {
                    widget.onVisibilityChanged?.call(coin, visible);
                    // 老板 2026-12-15：眼睛切换不再关弹层，留在原地等用户
                    // 自行关闭；只改当前这枚币的隐藏态，同列表其他币不跟着翻。
                    setState(() => _hiddenByKey[coin.key] = !visible);
                  },
                  onBalanceResult: (value, {required failed}) =>
                      widget.onBalanceResult?.call(coin, value, failed: failed),
                  onDrawerChanged: (value, {required failed}) =>
                      widget.onDrawerChanged?.call(coin, value, failed: failed),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  }
}

class _CoinSheetBody extends StatefulWidget {
  const _CoinSheetBody({
    required this.account,
    required this.coin,
    this.hidden = false,
    this.active = true,
    this.initialBalance,
    this.initialFailed = false,
    this.valuation,
    this.onRefreshPrices,
    this.onVisibilityChanged,
    this.onBalanceResult,
    this.onDrawerChanged,
  });

  final WalletAccount account;
  final WalletCoin coin;

  /// 是否是当前正在看的那一页（2026-12-14 翻页）：只有活跃页跑 31s 自动
  /// 刷新；翻走时停表，翻回来立刻查一次。
  final bool active;

  /// 币种当前处于隐藏态（老板 2026-12-08）：隐藏弹层只显示信息 + 显示开关，
  /// 无地址/收款/转账。
  final bool hidden;

  /// 列表页已知的余额（老板 2026-12-11）：弹层初值直接采用，省去"打开先
  /// 看三个点"的等待；null = 列表也未抓到，初始三个点。
  final String? initialBalance;

  /// 列表页该币当前是否处于「获取失败」态（2026-12-13）：弹层初值同样染红。
  final bool initialFailed;

  /// 资产页共用的 USD 估值快照；弹层余额胶囊据此显示单价与资产价。
  final UsdValuation? valuation;

  /// 余额刷新时顺带触发资产页取价，让单价同步呼吸。
  final VoidCallback? onRefreshPrices;

  /// 显示开关切换回调（隐藏币恢复显示时当场展开完整 UI）。
  final ValueChanged<bool>? onVisibilityChanged;

  /// 一次刷新的结果回传（金额 + 失败态）：列表页即时同步显示与颜色。
  final void Function(String value, {required bool failed})? onBalanceResult;

  /// 抽屉切换即时回传（金额 + 失败态）：列表页不等查询就同步新地址槽位。
  final void Function(String value, {required bool failed})? onDrawerChanged;

  @override
  State<_CoinSheetBody> createState() => _CoinSheetBodyState();
}

class _CoinSheetBodyState extends State<_CoinSheetBody>
    with TickerProviderStateMixin {
  /// 币种级草稿（2026-12-14）：地址格式/合约版本**选择器**、tab、费率档位。
  /// 页面翻走即销毁（虚拟副本可以无限翻，保活会让访问过的每一页常驻）。
  /// 选择器必须在币种级——读草稿时还不知道地址，键里带地址就查不到它。
  late final CoinSheetDraft _draft = CoinSheetDraftStore.ensure(_storeKey);

  /// 转账表单内容（收款地址/金额/附言）：地址级草稿，随 SegWit/Legacy、
  /// V5/V4 各存各的（2026-12-14 老板拍板：表单也跟随地址类别）。
  CoinSheetFormDraft get _formDraft =>
      CoinSheetFormDraftStore.ensure(_feedbackKey);

  /// 币种级键（账户|coin.key）：仅选择器类状态（草稿选择器/排序）用。
  /// 必须带账户——原生币的 `coin.key` 就是链名，只按它存会把 A 钱包的
  /// 状态串到 B 钱包。
  String get _storeKey => buildProgressKey(widget.account.id, widget.coin.key);

  /// 当前选中的地址（EVM 每币种一个；TON/BTC 随版本/格式切换）。
  String get _currentAddress =>
      _isBtc ? _btcAddress : (_isTon ? _tonSelectedAddress : _address);

  /// 地址级键 `账户|coin.key|地址`：转账进度、领水反馈、余额槽共用——
  /// BTC 的 SegWit/Legacy 是两套独立 UTXO，TON 的 V5/V4 是两个不同账户，
  /// 这些状态不能串标签（2026-12-14）。
  String get _feedbackKey =>
      buildProgressKey(widget.account.id, widget.coin.key, _currentAddress);

  EthRpcClient? _rpc;

  /// 初值优先级：列表页已知余额 → 三个点占位。地址槽位的结果在
  /// initState 里等版本/格式草稿恢复后再取（槽键依赖地址类型）。
  late String _balance = widget.initialBalance ?? balancePending;

  /// 当前 TON 地址的原生余额（nanoton）。jetton 表单的 [_balance] 是代币
  /// 余额（按代币 decimals），押金却从 TON 原生余额扣——另存一份供
  /// 「余额不足」校验（审查 P3，老板 2026-12-16）。null = 还没查到。
  int? _tonNativeBalanceNanoton;

  /// 当前地址的原生 EVM 余额（wei）。ERC-20 的 gas 从原生币扣：代币余额
  /// 够但原生币不够付 gas 时同样发不出去（如 USDT 有量、ETH 为 0），
  /// 必须与代币余额分开比（单位不同）。另存一份供「余额不足」校验；
  /// null = 还没查到，不拦以免误报（老板 2026-12-19）。
  BigInt? _evmNativeBalanceWei;

  /// 当前 Solana 地址的原生 SOL 余额（lamports）。SPL 代币的手续费/ATA 押金
  /// 从 SOL 扣，与代币余额分开比（同 _evmNativeBalanceWei 的用途）。
  int? _solanaNativeBalanceLamports;

  /// 当前 TON 地址在该 jetton master 下的 wallet 合约地址（raw `0:<hex>`，
  /// 老板 2026-12-19）。由 jetton 余额查询顺带算出，和余额同槽/同代次守卫，
  /// 只在 jetton 弹层有意义。收款 tab 作「查询用」地址展示，可跳浏览器查余额。
  String? _jettonWalletAddress;

  /// 在途余额查询所属的地址槽：切换版本/格式后，旧地址的在途查询既不拦住
  /// 新地址的查询，也不覆盖新地址的显示（2026-12-14 老板实测：SegWit 未
  /// 结束切 Legacy，Legacy 余额被覆盖）。
  String? _loadingSlotKey;
  bool _loading = false;

  /// 余额获取失败标记（2026-12-13 拍板）：失败时保留数字/占位符原样、
  /// 只把余额染红，直到下次获取成功才恢复品牌蓝。只是状态位——失败原因
  /// 不在这里展示（转账失败走 _sendProgress，领水/刷新失败走顶部通知条）。
  late bool _balanceFailed = widget.initialFailed;

  /// 余额查询来源与更新时间（老板 2026-12-16）：显示在余额卡原领水位置，
  /// 成功「Updated at HH:MM:SS by\n网址」，失败/兜底翻红。
  String? _balanceSource;
  DateTime? _balanceUpdatedAt;

  /// 正在查询的接口（查询发起时已知，老板 2026-12-19）：首次成功前占位行
  /// 显示它，成功后换回 [_balanceSource]。
  String? _balanceProbingSource;

  /// 呼吸变色循环计数（老板 2026-12-12 修）：TweenAnimationBuilder 的
  /// tween.end 恒为 1 时 onEnd 的 setState 不会重启动画、呼吸会定格。
  /// 每轮在 1↔2 之间切换让 end 变化，_constructTweens 才重新起播；
  /// cos(value*2π) 每跨 1 个整数都是完整一周期，故速率恒定（每 900ms 一轮）。
  int _breathCycle = 0;

  /// 自动刷新（老板 2026-12-11：余额行去掉手动刷新钮，太挤）：弹层打开
  /// 期间每 31s 拉一次余额（质数秒数，老板 2026-12-11），弹层关闭 dispose 时停止。
  Timer? _autoRefresh;

  /// 翻到本页的激活刷新去抖（2026-12-14 评审 #3）：半拖过阈值又弹回的
  /// peek 手势不白发查询。
  Timer? _activationDebounce;

  /// 余额行悬浮态（老板 2026-12-11）：悬浮时余额+币名变色，点击强制刷新。
  bool _hoverBalance = false;

  /// 弹层内的显示状态（老板 2026-12-08）：初值取传入的 hidden。眼睛切换
  /// 由外层 _CoinSheetPager 翻状态（老板 2026-12-14：隐藏即关弹层，开启留
  /// 在弹层内展开完整 UI），随 widget.hidden 重建走到新值。
  bool get _visible => !widget.hidden;

  /// BTC 收款地址类型：0 = Native SegWit（bc1...，默认，费率低），
  /// 1 = Legacy（1...，老服务兼容）。
  int _btcAddressType = 0;

  /// 当前账户是否私钥导入（EVM + BTC 同把 key，无 index 概念）。
  bool get _isPrivateKeyAccount => isPrivateKeyAccount(widget.account);

  /// 当前账户是否观察地址（只读，无凭据不可签名）。
  bool get _isWatchOnly => isWatchOnlyAccount(widget.account);

  /// 观察账户的派生地址集（纯字符串构造，无密钥派生）。
  late final DerivedAddressSet? _watchDerived = _isWatchOnly
      ? (() {
          final info = detectWatchAddress(widget.account.watchAddress);
          return info == null ? null : derivedForWatchAddress(info);
        })()
      : null;

  /// 默认卡号地址（BIP44 index 0）。
  /// 走缓存：弹层每次打开都要地址，BIP39 种子（PBKDF2 2048 轮）不该每帧重算。
  /// 私钥账户直接从导入的 key 构造，走单独的缓存 kind；观察账户直接取公开地址。
  String get _address => _isWatchOnly
      ? widget.account.watchAddress
      : _isPrivateKeyAccount
      ? deriveEthereumAddressFromKeyMemo(widget.account.mnemonic)
      : _isSolana
      ? deriveSolanaAddressMemo(widget.account.mnemonic, index: 0)
      : deriveEthereumAddressMemo(widget.account.mnemonic, index: 0);

  /// EVM 签名凭据：私钥账户直接由导入 key 构造，走不到 BIP39/BIP32。
  /// 观察账户无凭据，任何调用都是 bug，直接抛错兜底。
  EthWallet get _evmWallet {
    if (_isWatchOnly) throw StateError('Watch-only account cannot sign');
    return _isPrivateKeyAccount
        ? ethWalletFromKeyHex(widget.account.mnemonic)
        : deriveEthereumCredentials(widget.account.mnemonic);
  }

  /// 转账手续费档位，默认「标准」。TON jetton 的标准档是 0.05 TON——满足
  /// 大多数场景，也是 Tonkeeper 等钱包的默认（老板 2026-12-16）。
  FeeTier _feeTier = FeeTier.normal;

  /// 自定义费率（sat/vB）输入（老板 2026-12-15）：仅 FeeTier.custom 时生效。
  final _customFeeCtrl = TextEditingController();

  /// 解析后的自定义费率：小数 sat/vB（下限 0.1，老板 2026-12-15）；不合法
  /// （空/0/非数字）返回 null，此时发送钮禁用（见 _canSend）。
  double? get _customFeeRate => double.tryParse(_customFeeCtrl.text.trim());

  /// EVM 自定义 gas price（gwei）；与 [_customFeeRate] 按链二选一。
  double? get _customEvmFeeGwei => double.tryParse(_customFeeCtrl.text.trim());

  /// TON jetton 自定义押金（TON）；与上面两个按链二选一，共用同一输入框。
  double? get _customTonDeposit => double.tryParse(_customFeeCtrl.text.trim());

  /// EVM 自定义 gas 的下限（gwei，向上量化到 0.01）：必须 ≥ baseFee + 最小
  /// tip，否则交易永远进不了块却报广播成功（审查 P2，老板 2026-12-16）。
  /// 校验与滑块量化共用同一口径，避免显示值与实付费率分叉。
  double get _evmCustomFeeMinGwei {
    final rates = _evmFeeRates ?? EvmFeeRates.fallback();
    return ((evmAxisMinGwei(rates) * 100).ceil()) / 100;
  }

  /// 自定义档是否合法（BTC >=0.1 sat/vB / EVM >= baseFee+tip / TON jetton
  /// 押金在 0.01..0.5 TON 之间）。注意 0.01–0.03 低于标准 jetton 的 709
  /// 门槛，选了会失败——老板拍板保留最大自由度，这里只校验区间不拦截。
  bool get _customFeeValid {
    if (_feeTier != FeeTier.custom) return true;
    if (_isBtc) return (_customFeeRate ?? 0) >= btcMinFeeRate;
    if (_isEvm) return (_customEvmFeeGwei ?? 0) >= _evmCustomFeeMinGwei;
    if (_isTon && _isToken) {
      final deposit = _customTonDeposit ?? 0;
      return deposit >= tonJettonDepositMin && deposit <= tonJettonDepositMax;
    }
    return true;
  }

  /// 当前 jetton 押金（TON）：固定档取三档值，自定义档取输入框（越界回退默认档）。
  double get _currentTonJettonDeposit {
    if (_feeTier == FeeTier.custom) {
      final custom = _customTonDeposit;
      if (custom != null &&
          custom >= tonJettonDepositMin &&
          custom <= tonJettonDepositMax) {
        return custom;
      }
      return tonJettonDepositNormal;
    }
    return switch (_feeTier) {
      FeeTier.slow => tonJettonDepositLow,
      FeeTier.normal => tonJettonDepositNormal,
      FeeTier.fast => tonJettonDepositHigh,
      FeeTier.custom => tonJettonDepositNormal,
    };
  }

  /// BTC 三档费率缓存；null = 从没取到（显示兜底档 ≈ + 红色）。
  BtcFeeRates? _btcFeeRates;

  /// 曾经取到过行情，但最近一次（借余额刷新的）拉取失败：按余额的显示
  /// 规则——数值继承上一次成功的，只翻红，不回退成兜底值（老板 2026-12-16）。
  bool _btcFeeRatesStale = false;

  /// 本次费率来自哪个 API（官方 / 社区 mempool / Blockstream），成功时
  /// 在费率框底部明示（老板 2026-12-16）。
  String? _btcFeeSource;

  /// 最近一次成功取到费率的时间；余额同款语义：刷新失败时保留旧值。
  DateTime? _btcFeeUpdatedAt;

  /// EVM 三档 gas price（wei）缓存；null = 还没取到（显示兜底≈，发送交给节点）。
  EvmFeeRates? _evmFeeRates;

  /// EVM 行情来源与更新时间（与 BTC 同款展示）；失败时保留旧值翻红。
  String? _evmFeeSource;
  DateTime? _evmFeeUpdatedAt;
  bool _evmFeeRatesStale = false;

  /// BTC 地址对（legacy + segwit，主网/测试网各一套，index 0）。
  /// 缓存一次：每次 build 重算是 BIP39 种子（PBKDF2 2048 轮）+ BIP32，
  /// 200ms 级别的开销砸在 UI 线程上（2026-12-13 评审 P2）。弹层生命周期内
  /// 账户不会变，与 [_ton] 同策略。
  late final BtcWallet _btc = _isWatchOnly
      ? btcWalletForWatch(widget.account.watchAddress)
      : _isPrivateKeyAccount
      ? deriveBtcAddressFromKeyMemo(widget.account.mnemonic)
      : deriveBtcAddressMemo(widget.account.mnemonic, index: 0);

  bool get _isBtcTestnet => isTestnetChain(widget.coin.chain);

  /// 当前链的 BTC legacy 地址（主网 `1...` / 测试网 `m,n...`）。
  String get _btcLegacyAddress =>
      _isBtcTestnet ? _btc.testnetLegacyAddress : _btc.legacyAddress;

  /// 当前链的 BTC segwit 地址（主网 `bc1...` / 测试网 `tb1...`）。
  String get _btcSegwitAddress =>
      _isBtcTestnet ? _btc.testnetSegwitAddress : _btc.segwitAddress;

  /// 当前链的 BTC P2SH-P2WPKH 地址（主网 `3...` / 测试网 `2...`）。
  String get _btcP2shAddress =>
      _isBtcTestnet ? _btc.testnetP2shAddress : _btc.p2shAddress;

  /// 当前链的 BTC Taproot 地址（主网 `bc1p...` / 测试网 `tb1p...`）。
  String get _btcTaprootAddress =>
      _isBtcTestnet ? _btc.testnetTaprootAddress : _btc.taprootAddress;

  /// 当前展示的 BTC 收款地址（按 [_btcAddressType] 选格式）。
  String get _btcAddress => switch (_btcAddressType) {
    0 => _btcSegwitAddress,
    1 => _btcLegacyAddress,
    2 => _btcP2shAddress,
    _ => _btcTaprootAddress,
  };

  /// TON 合约版本标签：0 = V5R1（默认，Tonkeeper 同款），1 = V4R2（老合约，
  /// 部分交易所/老服务仍只认）。两者是不同账户哈希，均有效（老板 2026-12-07：
  /// 只分 V5/V4 两个标签，标签下列出该版本的全部三种地址写法）。
  int _tonContractVersion = 0;

  /// 当前地址的余额查询槽（数字/失败色/查询代次都在槽里，按
  /// `账户|币种|地址` 隔离，翻走再翻回也还在）。
  CoinSheetRuntimeSlot? get _currentSlot =>
      CoinSheetRuntimeStore.get(_feedbackKey);

  /// 当前「版本/格式」上次查询是否失败；null = 这一档还没查过。
  bool? get _storedFailedForCurrentAddress => _currentSlot?.lastFailed;

  /// 当前版本/格式槽位里最近一次查询结果。
  String? get _storedBalanceForCurrentAddress => _currentSlot?.lastText;

  /// 当前地址槽位里「Updated at + 来源」说明（老板 2026-12-19）：和余额同槽，
  /// 切回/重开直接回放，不因清空重取导致跳格。
  String? get _storedBalanceSource => _currentSlot?.lastSource;
  DateTime? get _storedBalanceUpdatedAt => _currentSlot?.lastUpdatedAt;

  /// 底部切换标签（老板 2026-12-13）：0=收款 1=转账 2=交易历史（暂留白）。
  /// IndexedStack 各 tab 独立保状态——转账表单填一半切走再切回不丢。
  int _sheetTab = 0;

  /// 弹层内容滚动控制器（老板 2026-12-19）：余额胶囊与三个 tab 同在一个
  /// 滚动区（最顶端标题、最底部标签条固定不动），手机上键盘弹出时胶囊可
  /// 滚出视野给表单让位；切 tab 归零，避免沿用上一个 tab 的滚动位置。
  final ScrollController _sheetScrollCtrl = ScrollController();

  /// 转账 tab 表单控制器（老板 2026-12-13）：提为实例字段，随 IndexedStack
  /// 保状态——切走再切回表单内容不丢；弹层关闭统一 dispose。
  final _toController = TextEditingController();
  final _amountController = TextEditingController();
  final _commentController = TextEditingController();

  /// 转账广播进行中：发送钮转圈禁用、进度行显示实时状态。
  bool _sendBusy = false;

  /// 收款地址就绪后的 gas 实时预估（老板 2026-12-19）：地址/金额变化即后台
  /// 估一次，费轴手续费文本用它（正常 EOA = 21000 与常量一致；异常账户如
  /// Sepolia 实测 ~20 万则费轴立刻显示真实手续费）。null = 还没估到/估算
  /// 失败（展示回退常量口径，发送时再兜底 21000）。
  int? _evmEstimatedGas;
  String? _evmEstimatedGasKey; // 防抖/去重：本次估算对应的「地址|金额」

  /// 发送前确认框弹着：挡住双击在弹框出现前重入，避免两次确认/两轮发送。
  bool _sendConfirming = false;

  /// 点底部「转账」标签时条件不足：在各不足条目上红字报错（老板
  /// 2026-12-25：发送钮保持灰禁，转账标签仍可点并给出即时反馈）。
  /// 用户一改表单就清掉，避免旧报错跟着新输入。
  bool _showTransferValidationErrors = false;

  /// 地址实时校验的延迟标红（老板 2026-12-25 方案 1）：停手 500ms 后
  /// 才亮红框/红字，避免输入过程中一路被红框追着；_canSend 仍逐字实时算。
  Timer? _addressInvalidDebounce;
  bool _showAddressInvalid = false;

  /// 金额非法数字表达（"."、"1..3"、"0"、超精度）同样停手 500ms 后亮
  /// 红框与行内红字；_canSend 里的 _parsesPositiveAmount() 仍实时逐字算。
  Timer? _amountInvalidDebounce;
  bool _showAmountInvalid = false;

  /// 必填项（收款地址/金额）都非空、且金额能解析出正数才允许发送
  /// （2026-12-14 老板拍板：只判空挡不住 "."、"1..3"、"0" 这类半成品，
  /// 点下去只能等发送时再报错）。
  bool get _canSend =>
      !_isWatchOnly &&
      isValidRecipientAddress(_toController.text, widget.coin) &&
      _parsesPositiveAmount() &&
      // 自定义档合法性按链校验（BTC ≥0.1 sat/vB / EVM ≥ baseFee+tip /
      // TON 押金 0.01..0.5 TON）
      _customFeeValid &&
      // 余额（含手续费/押金）不足时禁用发送（老板 2026-12-16）
      !_amountExceedsBalance &&
      // 合约代币还需原生币付手续费/押金，不足同样禁用（老板 2026-12-23）
      !_feeExceedsNativeBalance;

  /// 点转账标签时条件不足的条目红字报错（仅 [_showTransferValidationErrors]
  /// 为真时显示；余额不足/手续费不足已由各自条目常显的红字表达）。
  String? _transferAddressError(AppLocalizations l10n) =>
      _showTransferValidationErrors && _toController.text.trim().isEmpty
          ? l10n.transferAddressRequired
          : null;

  /// 金额为空时点转账标签：框内红字 hint（label 升为 title）。
  String? _amountEmptyError(AppLocalizations l10n) =>
      _showTransferValidationErrors && _amountController.text.trim().isEmpty
          ? l10n.transferAmountRequired
          : null;

  /// 金额栏行内红字（与「余额不足」同位置、在 symbol 左侧）：余额不足常显；
  /// 非法输入（如 "."、"1..3"、"0"、超精度）停手 500ms 后实时报，
  /// 不自动清空用户输入（老板 2026-12-25）。
  String? _amountInlineError(AppLocalizations l10n) {
    if (_amountExceedsBalance) return l10n.transferAmountInsufficient;
    if ((_showAmountInvalid || _showTransferValidationErrors) &&
        _amountController.text.trim().isNotEmpty &&
        !_parsesPositiveAmount()) {
      return l10n.walletErrorBadAmount;
    }
    return null;
  }

  /// 金额能否解析成「> 0」的最小单位：解析器与真正发送时用的是同一套
  /// （BTC satoshi / TON nanoton / 代币按 decimals / EVM wei），解析失败或
  /// 结果为 0 一律不可发送。小数位超出币种精度（如 BTC 写 9 位）也归入
  /// 解析失败——真正的错误文案仍由发送流程给出，这里只决定按钮可用态。
  bool _parsesPositiveAmount() {
    final text = _amountController.text.trim();
    if (text.isEmpty) return false;
    try {
      if (_isBtc) return parseBtcAmountToSats(text) > 0;
      if (_isTon) {
        return parseTonAmountToNanoton(text, decimals: widget.coin.decimals) >
            BigInt.zero;
      }
      if (_isSolana) {
        return _parseAmount(text, widget.coin.decimals) > BigInt.zero;
      }
      if (_isToken) {
        return _parseAmount(text, widget.coin.decimals) > BigInt.zero;
      }
      return WeiFormatting.fromEtherString(text) > BigInt.zero;
    } catch (_) {
      // 非数字/多个小数点/超出精度：解析器抛 FormatException（BTC 的超大
      // 整数还可能落在 toInt 上），一律按不可发送处理。
      return false;
    }
  }

  /// 地址输入：实时联动按钮可用态，红框/红字延迟 500ms 才亮。
  void _onAddressChanged() {
    _scheduleAddressInvalidCheck();
    _onRequiredChanged();
  }

  void _scheduleAddressInvalidCheck() {
    _addressInvalidDebounce?.cancel();
    final text = _toController.text.trim();
    if (text.isEmpty || isValidRecipientAddress(text, widget.coin)) {
      if (mounted && _showAddressInvalid) {
        setState(() => _showAddressInvalid = false);
      }
      return;
    }
    _addressInvalidDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      final current = _toController.text.trim();
      if (current.isNotEmpty &&
          !isValidRecipientAddress(current, widget.coin)) {
        setState(() => _showAddressInvalid = true);
      }
    });
  }

  /// 金额输入：实时联动按钮可用态，非法数字表达延迟 500ms 才标红。
  void _onAmountChanged() {
    _scheduleAmountInvalidCheck();
    _onRequiredChanged();
  }

  void _scheduleAmountInvalidCheck() {
    _amountInvalidDebounce?.cancel();
    final text = _amountController.text.trim();
    if (text.isEmpty || _parsesPositiveAmount()) {
      if (mounted && _showAmountInvalid) {
        setState(() => _showAmountInvalid = false);
      }
      return;
    }
    _amountInvalidDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      final current = _amountController.text.trim();
      if (current.isNotEmpty && !_parsesPositiveAmount()) {
        setState(() => _showAmountInvalid = true);
      }
    });
  }

  /// 必填项变化时刷新发送钮可用态。
  void _onRequiredChanged() {
    _showTransferValidationErrors = false;
    if (mounted) setState(() {});
    // 收款地址/金额就绪后做一次 gas 预估（仅 EVM 原生转账）：费轴手续费
    // 用真实估算值，异常收款方（~20 万 gas）当场看对（老板 2026-12-19）
    if (_isEvm) unawaited(_estimateEvmGasForFee());
  }

  /// 点转账标签条件不足时把条目描边标红（老板 2026-12-25）：余额不足这类
  /// 条目已有行内红字，不需要 errorText，只靠描边报错。InputDecoration 在
  /// errorText 为空时不会启用 errorBorder，故 border/enabledBorder/
  /// focusedBorder 也要一起覆盖。
  InputDecoration _markFieldError(
    InputDecoration decoration,
    bool error,
    ColorScheme colors,
  ) {
    if (!error) return decoration;
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.error, width: 1.6),
    );
    return decoration.copyWith(
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline,
      errorBorder: outline,
      focusedErrorBorder: outline,
    );
  }

  /// 必填项 label：红色星号在最前（中文表单惯例，2026-12-14 老板确认）；
  /// 标题加粗（2026-12-16 老板要求，各框统一）。
  Widget _requiredLabel(String text) => Text.rich(
    TextSpan(
      children: [
        const TextSpan(
          text: '* ',
          style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600),
        ),
        TextSpan(
          text: text,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  /// EVM 确认轮询进行中（2026-12-14）：轮询持有页级 EthRpcClient，且刻意
  /// 在弹层关闭后继续跑（方案 2：终态仍要发通知）。dispose 里据此跳过回收。
  bool _evmTracking = false;

  /// 转账进度文案（老板 2026-12-13：实时跟踪进度显示在转账 tab 里）：
  /// null = 无进行中任务；值如「正在签名…」「已广播，等待确认…」。
  /// 每条写入时经 [_stamp] 打上时间戳前缀（老板 2026-12-14）。
  String? _sendProgress;

  /// 进度所属的地址键（2026-12-16 评审）：发送发起/回放时钉住当时的
  /// [_feedbackKey]，渲染行数据（[_buildProgressText]）与 [_sendProgress]
  /// 文本必须同源——广播途中切 V5/V4、SegWit/Legacy 时，实时 key 已指向
  /// 别的地址，不能拿它读进度行（会串位/丢失失败红字）。
  String? _sendProgressKey;

  /// 原生 TON 转账典型 gas（~0.0005 TON）：余额充足性校验的统一余量，
  /// 押金校验与原生 TON 花费估算共用同一来源，避免两处数字各自漂移。
  static const int _tonTypicalGasNanoton = 500000;

  /// 进度行时间戳前缀（老板 2026-12-14）：弹层内转账/领水每条反馈带上生成
  /// 时刻 `[yyyy-MM-dd HH:MM:SS]`，关掉重开回放（SendProgressStore /
  /// FaucetFeedbackStore 存的是已打戳的文案）能分辨先后；顶部通知条不改
  /// 时间戳、统一加 [币种] 前缀。写入时打一次戳，setState 与 store 写入
  /// 共用同一份，保证两处显示一致。
  ///
  /// 实现上「共用同一份」靠 [Duration] 内的同文案缓存：一条反馈在 setState
  /// 与 store 各取一次戳时，两次调用相距微秒级，缓存保证拿到完全相同的
  /// 文本（否则跨秒会差 1 秒，回放时间与当时看到的不一致，2026-12-14 评审）。
  /// [withDate] 为 false 时只保留 `HH:MM:SS`（领水反馈，老板 2026-12-17），
  /// 转账进度行仍带完整日期。
  String _stamp(String message, {bool withDate = true}) {
    final now = DateTime.now();
    final memoAt = _stampMemoAt;
    if (message == _stampMemoMessage &&
        memoAt != null &&
        now.difference(memoAt) < const Duration(seconds: 1)) {
      return _stampMemoText!;
    }
    String p(int v) => v.toString().padLeft(2, '0');
    final clock = '${p(now.hour)}:${p(now.minute)}:${p(now.second)}';
    final text = withDate
        ? '[${now.year}-${p(now.month)}-${p(now.day)} $clock] $message'
        : '[$clock] $message';
    _stampMemoMessage = message;
    _stampMemoText = text;
    _stampMemoAt = now;
    return text;
  }

  /// 同一秒内同文案的戳缓存（见 [_stamp]）。
  String? _stampMemoMessage;
  String? _stampMemoText;
  DateTime? _stampMemoAt;

  /// 转账上次失败：进度行红色显示错误信息（成功/进行中为青色，与领水
  /// 消息同款配色，老板 2026-12-13）。

  /// 确认成功的交易：区块浏览器链接 + 显示文本（完整 txid/hash；TON 的
  /// sendBoc 拿不到哈希，退而显示钱包地址的 tonviewer 页）。null = 无。
  String? _txExplorerUrl;
  String? _txExplorerText;

  /// 交易历史（老板 2026-12-15 起，2026-12-17 改刷新机制）：stale-while-
  /// revalidate——旧列表先显示，静默重拉后原地更新。刷新并入余额 31s tick：
  /// ① 余额数值变化 → 强刷；
  /// ② 余额没变但 history tab 激活 → 周期静默刷（补 mempool 盲区：pending
  ///    不改 confirmed 余额，只靠余额变化探测会漏掉未确认交易）；
  /// ③ 发送广播成功 / 确认追踪到状态变化（事件兜底）；
  /// ④ 切进 history 标签 / 首次进入时补拉。
  /// 拉回首页后按 txid 合并进现有列表顶部：新记录在前、已加载的后续页保留，
  /// 不再整体替换——用户翻的页不会被打回第一页（老板 2026-12-17 拍板）。
  List<AddressTx>? _historyTxs;
  String? _historyTxsAddress;
  bool _historyFailed = false;
  bool _historyRefreshing = false;
  bool _historyStale = false;

  /// 历史进程级缓存（老板 2026-12-19）：按 `账户|币种|地址` 分键，和余额槽同
  /// 生命周期——切抽屉、切币种（PageView 销毁页）、关弹层重开都保留。State 字段
  /// 是当前地址的镜像，stash 写回 store、restore 从 store 读。
  String _historyKey(String addr) =>
      buildProgressKey(widget.account.id, widget.coin.key, addr);

  /// 把当前历史字段存进 store（key = 当前列表所属地址）。
  void _stashHistory() {
    final addr = _historyTxsAddress ?? _selectedAddress;
    CoinSheetHistoryStore.put(
      _historyKey(addr),
      CoinSheetHistorySlot(
        txs: _historyTxs,
        nextCursor: _historyNextCursor,
        failed: _historyFailed,
        refreshFailed: _historyRefreshFailed,
        stale: _historyStale,
        hasGap: _historyHasGap,
        gapCursor: _historyGapCursor,
      ),
    );
  }

  /// 切到新地址后恢复它的历史槽；没有缓存则清空、从头拉。
  void _restoreHistory(String addr) {
    final slot = CoinSheetHistoryStore.get(_historyKey(addr));
    _historyTxs = slot?.txs;
    // 空槽位（没拉过数据或拉取失败）不认领地址，否则拉取触发条件
    // 「地址变了或 stale」不成立，历史页既不请求也空白（老板 2026-12-19）。
    _historyTxsAddress = (slot != null && slot.txs != null) ? addr : null;
    _historyNextCursor = slot?.nextCursor;
    _historyFailed = slot?.failed ?? false;
    _historyRefreshFailed = slot?.refreshFailed ?? false;
    _historyStale = slot?.stale ?? false;
    _historyHasGap = slot?.hasGap ?? false;
    _historyGapCursor = slot?.gapCursor;
  }

  /// 历史刷新指示（老板 2026-12-17）：标题/地址下方的三点图标——
  /// 正在刷时呼吸、最近一次失败翻红、成功后回品牌蓝。
  /// 独立于 [_historyFailed]（那个只在「无旧数据」时切错误重试态），
  /// 有缓存数据时周期刷失败也要让三点翻红。
  bool _historyRefreshFailed = false;

  /// 三点呼吸的循环计数（同余额 [_breathCycle]）：onEnd 时 ++ 让 tween 的
  /// end 变化、动画重播，否则定格。
  int _historyBreathCycle = 0;

  /// 下一页游标（Esplora 确认历史 25 条/页）：null = 没有更多确认历史。
  /// 首页由 /txs 取，续页靠它走 /txs/chain/{last_seen_txid}。
  String? _historyNextCursor;

  /// 「加载更多」进行中：按钮换成转圈，防重复点。
  bool _historyLoadingMore = false;

  /// 断档补齐拉满上限仍未接上旧列表：中间还有交易没显示，UI 显示「加载空缺」
  /// 按钮（老板 2026-12-19 审查 P3）。随历史槽一起缓存。
  bool _historyHasGap = false;

  /// 断档补齐停下的游标，「加载空缺」从此处继续拉。
  String? _historyGapCursor;

  /// 「加载空缺」进行中：按钮转圈、防重复点、与加载更多互斥。
  bool _historyGapLoading = false;

  /// 转账标签的 UTXO 缓存（老板 2026-12-15）：档位下显示「具体手续费金额」
  /// 需要按当前金额选币算体积，UTXO 集合在切进转账标签时拉一次（四种地址
  /// 格式合并，与发送流程同一取法）。null = 还没拉或失败。
  List<BtcUtxo>? _feeUtxos;
  bool _feeUtxosLoading = false;

  /// 手续费估算缓存（审查 P3）：estimateBtcDisplayFee 会跑最多 4 轮选币，
  /// 放在 build 路径上、UTXO 多时会卡。参数没变就复用上次结果。
  List<BtcUtxo>? _cachedFeeUtxos;
  String? _cachedFeeTo;
  int? _cachedFeeAmount;
  double? _cachedFeeRate;
  bool? _cachedFeeTestnet;
  bool _hasCachedBtcFeeDetail = false;
  ({int vsize, int fee})? _cachedBtcFeeDetail;

  ({int vsize, int fee})? _btcFeeDetailFor(double rate) {
    final to = _toController.text.trim();
    final amount = _amountSatsForEstimate;
    final testnet = isTestnetChain(widget.coin.chain);
    if (_hasCachedBtcFeeDetail &&
        identical(_cachedFeeUtxos, _feeUtxos) &&
        _cachedFeeTo == to &&
        _cachedFeeAmount == amount &&
        _cachedFeeRate == rate &&
        _cachedFeeTestnet == testnet) {
      return _cachedBtcFeeDetail;
    }
    final detail = estimateBtcDisplayFee(
      utxos: _feeUtxos,
      fallbackAddress: _btcSegwitAddress,
      toAddress: to,
      amountSats: amount,
      feeRate: rate,
      testnet: testnet,
    );
    _cachedFeeUtxos = _feeUtxos;
    _cachedFeeTo = to;
    _cachedFeeAmount = amount;
    _cachedFeeRate = rate;
    _cachedFeeTestnet = testnet;
    _cachedBtcFeeDetail = detail;
    _hasCachedBtcFeeDetail = true;
    return detail;
  }

  /// 拉当前卡号四种地址格式的 UTXO（与发送流程同一取法），供费率估算。
  Future<void> _loadFeeUtxos() async {
    if (_feeUtxosLoading) return;
    _feeUtxosLoading = true;
    try {
      final testnet = isTestnetChain(widget.coin.chain);
      final byAddress = await Future.wait([
        fetchBtcUtxos(_btcLegacyAddress, testnet: testnet),
        fetchBtcUtxos(_btcSegwitAddress, testnet: testnet),
        fetchBtcUtxos(_btcP2shAddress, testnet: testnet),
        fetchBtcUtxos(_btcTaprootAddress, testnet: testnet),
      ]);
      if (!mounted) return;
      setState(() {
        _feeUtxos = [
          ...byAddress[0],
          ...byAddress[1],
          ...byAddress[2],
          ...byAddress[3],
        ];
      });
    } catch (_) {
      // 静默失败：估算退回只显示 sat/vB，不影响发送（发送时会重新拉）
    } finally {
      _feeUtxosLoading = false;
    }
  }

  /// 当前转账金额对应的 satoshi 数（解析不出返回 null）。
  int? get _amountSatsForEstimate {
    if (!_isBtc) return null;
    final text = _amountController.text.trim();
    if (text.isEmpty) return null;
    try {
      return _parseAmount(text, widget.coin.decimals).toInt();
    } catch (_) {
      return null;
    }
  }

  /// 当前档位的 EVM 手续费（wei）：费轴展示、原生币余额校验共用同一口径。
  /// gas 数走 [_evmGasUnits]（优先 eth_estimateGas 实测值，代币按 65000 兜底）。
  BigInt? get _evmFeeWeiForCurrentTier {
    final rates = _evmFeeRates ?? EvmFeeRates.fallback();
    final gwei = _feeTier == FeeTier.custom
        ? (_customEvmFeeGwei ?? evmWeiToGwei(rates.normalWei))
        : evmWeiToGwei(rates.rateFor(_feeTier));
    return _estimatedEvmFeeWei(gwei);
  }

  /// 原生币转账要额外付的手续费/押金（以该币最小单位计），金额框「余额不足」
  /// 校验用。代币不叠加——它的手续费走链原生币，单位不同（老板 2026-12-16）。
  BigInt? get _spendExtraBaseUnits {
    if (_isBtc) {
      final utxos = _feeUtxos;
      final to = _toController.text.trim();
      final amount = _amountSatsForEstimate;
      if (utxos == null ||
          utxos.isEmpty ||
          to.isEmpty ||
          amount == null ||
          amount <= 0) {
        return null;
      }
      final rates =
          _btcFeeRates ?? BtcFeeRates.fallback(testnet: _isBtcTestnet);
      final rate = _feeTier == FeeTier.custom
          ? (_customFeeRate ?? rates.normal)
          : rates.rateFor(_feeTier);
      // 复用 build 路径的估算缓存（审查 P3）：这里已确认 UTXO/地址/金额
      // 齐全，_btcFeeDetailFor 走的就是真实选币，不会退到模拟 UTXO。
      final detail = _btcFeeDetailFor(rate);
      return detail == null ? null : BigInt.from(detail.fee);
    }
    if (_isEvm && !_isToken) return _evmFeeWeiForCurrentTier;
    if (_isSolana && !_isToken) return BigInt.from(solanaBaseFeeLamports);
    if (_isTon && !_isToken) {
      return BigInt.from(_tonTypicalGasNanoton);
    }
    return null;
  }

  /// 合约代币所需手续费/押金是否超过本币（链原生币）余额（老板 2026-12-23）。
  /// 与 [_amountExceedsBalance] 分开：代币金额只跟代币余额比，原生币不够付
  /// 手续费时在手续费卡片里报「手续费不足」，不混进金额框的「余额不足」。
  /// 没查到原生余额时不拦，避免首轮查询中误报。
  bool get _feeExceedsNativeBalance {
    if (!_isToken) return false;
    if (_isEvm) {
      final native = _evmNativeBalanceWei;
      final fee = _evmFeeWeiForCurrentTier;
      return native != null && fee != null && native < fee;
    }
    if (_isSolana) {
      final native = _solanaNativeBalanceLamports;
      // 基础费 + 最坏情况的一次性 ATA rent 押金（收款方未开 ATA 时由发送方垫付）
      final fee = solanaBaseFeeLamports + solanaAtaRentEstimateLamports;
      return native != null && native < fee;
    }
    if (_isTon) {
      final tonBalance = _tonNativeBalanceNanoton ??
          CoinSheetRuntimeStore.tonNativeBalanceNanoton[
              CoinSheetRuntimeStore.tonNativeBalanceKey(
                  widget.account.id, _tonSelectedAddress)];
      return tonJettonFeeExceedsNativeBalance(
        tonBalance,
        _currentTonJettonDeposit,
        typicalGasNanoton: _tonTypicalGasNanoton,
      );
    }
    return false;
  }

  /// 输入金额是否超过当前可用余额：金额框右侧直接给红字「余额不足」，
  /// 避免用户等发送时才收到「余额不足」（老板 2026-12-16）。
  /// - 本币：金额 + 手续费/押金 > 本币余额；
  /// - 合约代币：金额 > 合约币余额（手续费另由 [_feeExceedsNativeBalance] 判）。
  bool get _amountExceedsBalance {
    final amountText = _amountController.text.trim();
    if (amountText.isEmpty || _balanceFailed) return false;
    try {
      final entered = _parseAmount(amountText, widget.coin.decimals);
      final available = _parseAmount(_balance, widget.coin.decimals);
      if (entered > available) return true;
      // 代币金额与手续费单位不同，不叠加；本币 sat / wei / nanoton 同单位
      final extra = _spendExtraBaseUnits;
      return extra != null && entered + extra > available;
    } catch (_) {
      // 余额还是 '...' 占位或格式异常时不要误报
      return false;
    }
  }

  /// 上一轮余额查询的 BTC 数值（satoshi）：余额 tick 用它探测变化，变化即
  /// 历史过期（见 _markBtcHistoryStaleOnBalance）。
  int? _lastBalanceSats;

  /// 费率轴固定档标注的呼吸动画（老板 2026-12-15 拍板）：呼吸统一表示
  /// 「正在拉数据」——只在拉取/刷新手续费行情期间 repeat，结束即停；静止时
  /// 选中档实心、未选中档半透明，不再用呼吸暗示可点击。
  late final AnimationController _feePulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  /// 正在拉取/刷新费率行情（BTC/EVM）：驱动 [_feePulse] 与档位标注呼吸。
  bool _feeRatesLoading = false;

  /// 呼吸只在「正在拉费率 + 当前页活跃 + 停在转账 tab」时转；其余停。
  void _syncFeePulse() {
    final shouldAnimate = _feeRatesLoading && widget.active && _sheetTab == 1;
    if (shouldAnimate) {
      if (!_feePulse.isAnimating) _feePulse.repeat(reverse: true);
    } else {
      _feePulse.stop();
    }
  }

  void _beginFeeRatesLoad() {
    // 对称防护：_endFeeRatesLoad 已有 mounted 检查，begin 也要挡住 dispose
    // 后的异步回调——否则会碰已释放的 _feePulse（审查 P3 备注，低风险）。
    if (!mounted) return;
    _feeRatesLoading = true;
    _syncFeePulse();
  }

  void _endFeeRatesLoad() {
    if (!_feeRatesLoading) return;
    _feeRatesLoading = false;
    if (!mounted) return;
    _feePulse.stop();
    _feePulse.value = 0;
    setState(() {});
  }

  /// BTC 余额 tick 的数值变化探测：sats 变了就给历史打 stale 标记（供 tab
  /// 未激活时入场补拉）。只做这一件事——"每 tick 周期刷历史"是全链共享逻辑，
  /// 统一放在余额查询的成功出口（见下方 [_refreshHistory] 调用），不在这里。
  /// BTC 专用（sats 是 int、BTC 确认余额变化可探测新交易），其他币种不进。
  void _markBtcHistoryStaleOnBalance(int sats) {
    // 首次观测只记基准值，不做变化判断（否则基准永远 null，变化检测成死代码）
    if (_lastBalanceSats == null) {
      _lastBalanceSats = sats;
      return;
    }
    if (_lastBalanceSats != sats) {
      _lastBalanceSats = sats;
      // tab 未激活时周期刷不跑；靠这个标记，切进 history 时补拉一次
      _historyStale = true;
    }
  }

  /// 静默重拉当前地址的交易历史首页：旧数据保留显示，只有失败才置错误态
  /// （首次拉取除外——没有旧数据可保时按加载态转圈）。
  ///
  /// 全局避让（老板 2026-12-17 定）：任何刷新入口——余额 tick 周期刷、切 tab、
  /// 首次进入、广播/确认事件——都经过这里，顶部守卫保证同一时刻只刷一次，
  /// 后来的直接让位给正在跑的那次（不再排队补刷）。
  ///
  /// [periodic]=true 余额 tick 的静默刷：不触发呼吸（31s 一次太频繁，且逐帧
  /// 重建有 mouse_tracker 断言风险）。[force]=true 切进 history tab 的无条件
  /// 刷：跳过 stale 判断以覆盖「停在别的 tab 时来了 pending 交易」的盲区。
  /// 所有刷法都拉首页并按 txid 合并进现有列表——用户翻的页不会被打回首页。
  ///
  /// 标志复位放在**所有**出口（2026-12-15 审查）：此前两个早退分支漏放
  /// `_historyRefreshing`——拉取途中切地址格式（SegWit/Legacy/P2SH/Taproot）
  /// 会让它永远为 true，列表永久转圈、呼吸不停，且此后再也不重拉。
  Future<void> _refreshHistory({
    bool periodic = false,
    bool force = false,
  }) async {
    // 全局避让：已在刷（周期刷/强刷/加载更多/补空缺）时，后来的一律让位
    if (_historyRefreshing || _historyLoadingMore || _historyGapLoading) return;
    final addr = _selectedAddress;
    if (!periodic && !force && _historyTxsAddress == addr && !_historyStale) {
      return;
    }
    _historyStale = false;
    setState(() {
      _historyRefreshing = true;
      _historyFailed = false;
    });
    AddressTxsPage? page;
    try {
      page = await fetchAddressTxs(
        addr,
        chain: widget.coin.chain,
        symbol: widget.coin.symbol,
        contractAddress: widget.coin.contractAddress,
        decimals: widget.coin.decimals,
      );
    } catch (_) {
      page = null; // 失败：旧列表保留显示，只标记失败态
    }
    // 页面已销毁：标志随 State 一起没了，无需收尾
    if (!mounted) return;
    if (addr != _selectedAddress) {
      // 拉取途中换了地址：这一页作废，下一次 build 会按新地址重新发起
      // （先把标志放掉，别被防重入挡住）
      if (mounted) {
        setState(() {
          _historyRefreshing = false;
          _historyLoadingMore = false;
        });
      }
      return;
    }

    // 合并放在 setState 外（要 await 补齐断档）。旧列表存在时，若首页没接上
    // 旧列表头部（期间新增超过一页），从首页游标续拉补齐这段新交易，避免断档
    // （老板 2026-12-19）；游标保持用户翻到的最深处不变。
    List<AddressTx>? mergedTxs;
    bool hadPrevious = false;
    bool hasGap = false;
    String? gapCursor;
    if (page != null) {
      final previous = _historyTxsAddress == addr ? _historyTxs : null;
      hadPrevious = previous != null && previous.isNotEmpty;
      if (hadPrevious) {
        try {
          final result = await mergeWithGapFill(
            fresh: page,
            previous: previous,
            fetchMore: (cursor) => fetchAddressTxs(
              addr,
              chain: widget.coin.chain,
              symbol: widget.coin.symbol,
              contractAddress: widget.coin.contractAddress,
              decimals: widget.coin.decimals,
              cursor: cursor,
            ),
          );
          mergedTxs = result.txs;
          hasGap = result.hasGap;
          gapCursor = result.gapCursor;
        } catch (_) {
          // 补齐拉取失败（临时网络错误）：退回普通合并不丢数据。不标 hasGap
          // ——没有可用游标、点了「加载空缺」也没用；下次周期刷会重新补齐。
          mergedTxs = mergeAddressTxs(page.txs, previous);
        }
      } else {
        mergedTxs = page.txs;
      }
    }
    // await 补齐期间页面可能被销毁 / 地址可能又变了
    if (!mounted || addr != _selectedAddress) {
      if (mounted) {
        setState(() {
          _historyRefreshing = false;
          _historyLoadingMore = false;
        });
      }
      return;
    }
    setState(() {
      _historyRefreshing = false;
      _historyLoadingMore = false;
      if (page != null) {
        _historyTxs = mergedTxs;
        _historyHasGap = hasGap;
        _historyGapCursor = gapCursor;
        // 合并分支刻意不碰 _historyNextCursor：游标停在用户翻到的最深处，
        // 首页/补齐页只补新交易，不把「加载更多」打回第一页。
        // 只有整体替换（无旧列表）时才用首页游标。
        if (!hadPrevious) _historyNextCursor = page.nextCursor;
        _historyTxsAddress = addr;
        _historyRefreshFailed = false; // 成功→三点回品牌蓝
      } else {
        // 失败→三点翻红（独立于 _historyFailed，有缓存也翻）
        _historyRefreshFailed = true;
        // 认领地址（老板 2026-12-19 修复）：断网首次拉取失败时若 _historyTxsAddress
        // 仍为 null，_buildBtcHistoryTab 的「地址变了」条件恒成立 → 每次 build 都
        // post-frame 重拉 → 失败 → rebuild → 无限循环，错误态与 loading 快速交替
        // 表现为「Failed to load 不断晃动」。认领后条件不再成立，停在错误态；
        // 用户点 retry 走 _historyStale 仍会重拉。
        _historyTxsAddress = addr;
        // 旧数据保留显示：有数据只标记失败不覆盖；没数据才走错误重试态
        _historyFailed = _historyTxs == null;
      }
    });
    // 写回进程级 store：地址没变才算这次结果有效（老板 2026-12-19）。
    if (addr == _selectedAddress) _stashHistory();
  }

  /// 追加下一页确认历史（「加载更多」）：Esplora 确认历史 25 条/页，
  /// 靠上一页返回的游标续拉，接在现有列表后面。
  Future<void> _loadMoreHistory() async {
    final cursor = _historyNextCursor;
    final addr = _historyTxsAddress;
    // _historyRefreshing 也要挡：断档补齐要 await 多页，期间 _historyRefreshing
    // 为 true 而 _historyLoadingMore 为 false；若此时允许加载更多，两路异步会
    // 并发写 _historyTxs——refresh 的 await 回来后用旧数据整体覆盖，把 loadMore
    // 刚追加的页冲掉（老板 2026-12-19 审查 P2）。
    if (cursor == null ||
        addr == null ||
        _historyLoadingMore ||
        _historyRefreshing ||
        _historyGapLoading) {
      return;
    }
    setState(() => _historyLoadingMore = true);
    try {
      final page = await fetchAddressTxs(
        addr,
        chain: widget.coin.chain,
        symbol: widget.coin.symbol,
        contractAddress: widget.coin.contractAddress,
        decimals: widget.coin.decimals,
        cursor: cursor,
      );
      if (!mounted) return;
      setState(() {
        _historyLoadingMore = false;
        // 期间发生过静默重拉（游标已换）：这一页作废，别把旧页接在
        // 新列表后面，否则会出现重复/错位的交易
        if (_historyNextCursor != cursor) return;
        // 按 txid 去重追加：续页端点常把游标那笔（已显示）也带回来，EVM
        // 某一路翻完后从首页重取也会带回旧交易——不去重就会反复添加同一笔。
        _historyTxs = mergeLoadMorePage(
          _historyTxs ?? const <AddressTx>[],
          page.txs,
        );
        _historyNextCursor = page.nextCursor;
        // 翻页结果写回进程级 store（老板 2026-12-19）
        _stashHistory();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _historyLoadingMore = false);
    }
  }

  /// 「加载空缺」（老板 2026-12-19）：从断档补齐停下的 [_historyGapCursor]
  /// 继续拉，把中间没显示的交易按时间并回列表。每次点击最多拉一批（20 页），
  /// 拉完仍有游标就保持 hasGap、可再点；拉到链头则清除断档标记。
  Future<void> _loadGap() async {
    final startCursor = _historyGapCursor;
    final addr = _historyTxsAddress;
    if (startCursor == null ||
        addr == null ||
        _historyGapLoading ||
        _historyRefreshing ||
        _historyLoadingMore) {
      return;
    }
    setState(() => _historyGapLoading = true);
    var cursor = startCursor;
    var allNew = <AddressTx>[];
    var reachedHead = false;
    try {
      // 一批最多 20 页，和首次补齐同量级；避免一次点击卡太久
      for (var i = 0; i < 20 && cursor.isNotEmpty; i++) {
        final page = await fetchAddressTxs(
          addr,
          chain: widget.coin.chain,
          symbol: widget.coin.symbol,
          contractAddress: widget.coin.contractAddress,
          decimals: widget.coin.decimals,
          cursor: cursor,
        );
        allNew.addAll(page.txs);
        final next = page.nextCursor;
        if (next == null) {
          reachedHead = true;
          cursor = '';
          break;
        }
        cursor = next;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _historyGapLoading = false);
      return;
    }
    if (!mounted || addr != _selectedAddress) {
      if (mounted) {
        setState(() => _historyGapLoading = false);
      }
      return;
    }
    setState(() {
      _historyGapLoading = false;
      _historyTxs = mergeGapPage(_historyTxs ?? const <AddressTx>[], allNew);
      _historyGapCursor = reachedHead ? null : cursor;
      _historyHasGap = !reachedHead && cursor.isNotEmpty;
      _stashHistory();
    });
  }

  /// 发送开始时同步捕获的根 Overlay（2026-12-14）：弹层关闭后确认轮询
  /// 仍在跑，最终结果靠它发通知条——`showTopNotice(context, …)` 用弹层
  /// context，dispose 后不可用。
  OverlayState? _rootOverlay;

  bool get _isBtc => widget.coin.chain.startsWith('bitcoin');

  bool get _isTon => widget.coin.chain.startsWith('ton');

  /// EVM 系列（ethereum / sepolia / polygon / polygon-amoy / bsc，含 ERC-20）。
  bool get _isEvm => isEvmChain(widget.coin.chain);

  /// Solana 系列（solana / solana-devnet，含 SPL 代币）。
  bool get _isSolana => widget.coin.chain.startsWith('solana');

  /// Solana 签名私钥（32 字节 Ed25519，仅内存、不落盘）。
  /// 观察账户与私钥账户都没有 Solana 凭据，直接抛错兜底。
  List<int> get _solanaPrivateKeyBytes {
    if (_isWatchOnly || _isPrivateKeyAccount) {
      throw StateError('This account cannot sign Solana transactions');
    }
    return deriveSolanaPrivateKeyBytes(widget.account.mnemonic);
  }

  /// 领水按钮可见条件：所有测试网**原生币**（2026-12-14 扩展到 EVM/BTC）：
  /// - TON / BTC：应用内免 key PoW 自动领取（ton_faucet / btc_faucet）；
  /// - Sepolia / Amoy：没有合适的免登录 API，复制地址并打开水龙头网页。
  /// 主网币与合约代币不适用（测试标记的唯一来源见 isTestnetChain）。
  bool get _isFaucetAvailable =>
      !_isWatchOnly && isTestnetChain(widget.coin.chain) && !_isToken;

  /// 这些测试网走「复制地址 + 打开网页」而不是应用内领取。
  bool get _isEvmFaucetLink =>
      widget.coin.chain == 'sepolia' ||
      widget.coin.chain == 'polygon-amoy' ||
      widget.coin.chain == 'solana-devnet';

  /// 测试网水龙头网页（Alchemy/Solana 免登录，页面有 eligibility/captcha，
  /// 所以只能开网页让人自己点，地址由我们复制好）。
  String? _faucetUrlFor(String chain) => switch (chain) {
    'sepolia' => 'https://www.alchemy.com/faucets/ethereum-sepolia',
    'polygon-amoy' => 'https://www.alchemy.com/faucets/polygon-amoy',
    'solana-devnet' => 'https://faucet.solana.com/',
    _ => null,
  };

  /// 领水进行中：按钮替换为转圈 + 进度文案，防重复提交。初始值由
  /// initState 从 FaucetFeedbackStore 回放（跨关-开留存，2026-12-14）。
  bool _faucetBusy = false;

  /// 领水逐步累积的进度行（收款 tab 底部逐行显示）：跨关-开由
  /// FaucetFeedbackStore 回放，新行在前，每行带自己的失败/警示态。
  List<ProgressLine> _faucetLines = const [];

  /// 一键领水（2026-12-13）：取 PoW challenge → isolate 解算 → 提交 claim，
  /// 入队后延时两轮刷新余额（faucet 转账通常数秒到账）。
  /// 领水设备标识（2026-12-13 评审 P2）：持久化在 SecureStore。
  /// 服务端按 device 维度限流（24h 2 次），原来每次冷启动换随机 uid 等于
  /// 把限额变成摆设；存储不可用时退回到「本进程内固定」的 uid。
  String? _faucetUidFallback;
  Future<String> _faucetDeviceId() async {
    const key = 'faucetDeviceUid';
    try {
      final stored = await SecureStore.read(key);
      if (stored != null && stored.length >= 32) return stored;
      final uid = generateFaucetDeviceUid();
      await SecureStore.write(key, uid);
      return uid;
    } catch (_) {
      return _faucetUidFallback ??= generateFaucetDeviceUid();
    }
  }

  Future<void> _requestFaucet() async {
    if (_isWatchOnly || _faucetBusy) return;
    final l10n = AppLocalizations.of(context)!;
    // 同步捕获根 Overlay：弹层关掉后终态通知仍送达（方案 2）
    _rootOverlay = Overlay.of(context, rootOverlay: true);
    // 反馈写进程级 store（与 SendProgressStore 同款）：弹层中途关掉，
    // 完成时人已不挂在树上（mounted=false）也照写，重开即回放。
    // 本轮领水的代次标识：后续所有写回都带 round，appendForRound 校验
    // 不匹配就拒绝——防旧挂死轮覆盖新一轮状态（评审 2026-12-14）。
    final round = DateTime.now();
    // 整轮写回都钉在发起时的地址上：用户若在申请途中切到 V4/Legacy，
    // 结果也不能跑到那个地址的条目里（2026-12-14 评审）
    final targetKey = _feedbackKey;
    // 新一轮认领：无条件覆盖旧条目并清空累积进度行，与转账 startRound 同款。
    FaucetFeedbackStore.startRound(targetKey, round);

    /// 追加一条进度行（老板 2026-12-23：像转账一样每步有反馈），
    /// 打戳一次供 store 与 UI 共用。
    void step(String label, {required bool busy, bool failed = false}) {
      final stamped = _stamp(label, withDate: false);
      FaucetFeedbackStore.appendForRound(
        targetKey,
        round,
        stamped,
        busy: busy,
        failed: failed,
      );
      if (mounted) {
        setState(() {
          _faucetBusy = busy;
          _faucetLines = FaucetFeedbackStore.get(targetKey)?.lines ?? const [];
        });
      }
    }

    /// 阶段枚举 → l10n 文案（与转账进度行同款，老板 2026-12-24）；
    /// TON 的 PoW 约需数十秒，单独用一条更具体的提示。
    String stepLabel(FaucetStep s) => switch (s) {
      FaucetStep.challenge => l10n.coinSheetFaucetProgressChallenge,
      FaucetStep.pow => _isTon
          ? l10n.coinSheetFaucetProgressPowSlow
          : l10n.coinSheetFaucetProgressPow,
      FaucetStep.claim => l10n.coinSheetFaucetProgressClaim,
    };

    // 首条进度行由 onStep 的第一个回调写入（老板 2026-12-24：起始含义由
    // InputDecorator 标题 coinSheetFaucetTitle 表达，不再单列一条 Start 行）。
    try {
      final String successMessage;
      if (_isTon) {
        await requestTonTestnetFaucet(
          _tonSelectedAddress,
          deviceId: _faucetDeviceId,
          onStep: (s) => step(stepLabel(s), busy: true),
        );
        successMessage = l10n.coinSheetFaucetQueued;
      } else if (_isBtc) {
        // BTC testnet3：Satloot 免 key PoW，应用内直接领（与 TON 同款体验）
        await requestBtcTestnetFaucet(
          _btcAddress,
          onStep: (s) => step(stepLabel(s), busy: true),
          lang: Localizations.localeOf(context).languageCode,
        );
        successMessage = l10n.coinSheetFaucetQueued;
      } else {
        // EVM 测试网没有合适的免登录 API（Alchemy 要主网余额、Google 要登录），
        // 退化为「复制地址 + 打开水龙头网页」，用户在网页自己点（2026-12-14）
        final url = _faucetUrlFor(widget.coin.chain);
        if (url == null) {
          throw WalletError(
            WalletErrorCode.requestFailed,
            'no faucet for ${widget.coin.chain}',
          );
        }
        step(l10n.coinSheetFaucetProgressCopyAddress, busy: true);
        await Clipboard.setData(ClipboardData(text: _address));
        step(l10n.coinSheetFaucetProgressOpenLink, busy: true);
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        successMessage = l10n.coinSheetFaucetCopied;
      }
      step(successMessage, busy: false);
      // 关掉弹层也送达的顶部通知（EVM 那条文案本身就说了「已复制」）
      // 领水结果停留 10s（老板 2026-12-19）：比默认 4s 长，用户来不及看
      showTopNoticeOn(
        _rootOverlay!,
        '[${widget.coin.symbol}] $successMessage',
        duration: const Duration(seconds: 10),
      );
      // 到账跟踪：仅应用内领取的两条链需要（EVM 是用户自己在网页点）
      if (!_isEvmFaucetLink) {
        unawaited(
          Future<void>(() async {
            await Future<void>.delayed(const Duration(seconds: 5));
            if (mounted) _refreshBalance();
            await Future<void>.delayed(const Duration(seconds: 15));
            if (mounted) _refreshBalance();
          }),
        );
      }
    } catch (e) {
      final error = _errorText(l10n, e);
      showTopNoticeOn(
        _rootOverlay!,
        '[${widget.coin.symbol}] $error',
        duration: const Duration(seconds: 10),
        failed: true,
      );
      step(error, busy: false, failed: true);
    } finally {
      // 终态已由 step 写入；兜底把 busy 清掉（挂死/异常路径也不留转圈）
      final current = FaucetFeedbackStore.get(targetKey);
      if (current != null && current.busy) {
        FaucetFeedbackStore.putForRound(
          targetKey,
          round,
          FaucetFeedback(
            busy: false,
            message: current.message,
            failed: current.failed,
            at: DateTime.now(),
            round: round,
            lines: current.lines,
          ),
        );
      }
      if (mounted) setState(() => _faucetBusy = false);
    }
  }

  /// TON 派生结果缓存（SLIP-0010 派生 + StateInit 计算不便宜，派生一次供
  /// 格式列表/展示/二维码复用，避免每次 build/切档重复执行（评审 P3））。
  /// TON 原生助记词账户走原生算法派生（2026-12-13 并列账户方案）。
  late final TonWallet _ton = _isWatchOnly
      ? () {
          final derived = _watchDerived;
          // 持久化的 watchAddress 重新检测失败（数据损坏/格式演进）时降级：
          // 直接用原始地址构造，不让弹层 build 崩掉（评审 2026-12-26）
          if (derived == null) {
            final fallback = widget.account.watchAddress;
            return tonWalletForWatch(fallback, fallback, fallback);
          }
          return tonWalletForWatch(
            derived.tonMainnetFriendly.isNotEmpty
                ? derived.tonMainnetFriendly
                : derived.tonTestnetFriendly,
            derived.tonV5MainnetBounce.isNotEmpty
                ? derived.tonV5MainnetBounce
                : derived.tonV5TestnetBounce,
            derived.tonRaw.isNotEmpty ? derived.tonRaw : derived.tonTestnetRaw,
          );
        }()
      : deriveTonAddressMemo(
          widget.account.mnemonic,
          tonNative: widget.account.credentialType == credentialTypeTonNative,
        );

  /// 当前标签（合约版本）下的三种地址写法，一行一个：friendly
  /// non-bounceable（主网 UQ / 测试网 0Q）、friendly bounceable（EQ / kQ）、
  /// raw（`0:<64 hex>`）。主网/测试网按币种 chain 选。
  List<String> get _tonAddressList {
    final set = _tonContractVersion == 0 ? _ton.v5 : _ton.v4;
    return isTestnetChain(widget.coin.chain)
        ? [
            set.testnetAddress,
            set.testnetBounceableAddress,
            set.testnetRawAddress,
          ]
        : [set.mainnetAddress, set.mainnetBounceableAddress, set.rawAddress];
  }

  /// 余额查询/二维码用的地址：取第一条 friendly non-bounceable。三种写法是
  /// 同一个账户哈希的不同编码（UQ/EQ 只差 bounceable 旗，raw 是原始格式），
  /// 查余额、出二维码用哪个都等价。
  String get _tonSelectedAddress => _tonAddressList.first;

  /// 当前 jetton 钱包地址的三种写法（与 [_tonAddressList] 同口径）：friendly
  /// non-bounceable（主网 UQ / 测试网 0Q）、friendly bounceable（EQ / kQ）、
  /// raw（`0:<64hex>`）。供收款 tab「查询用地址」逐行显示（老板 2026-12-19）。
  List<String> get _jettonWalletAddressList {
    final raw = _jettonWalletAddress;
    if (raw == null) return const [];
    final address = TonAddress(raw);
    final testOnly = isTestnetChain(widget.coin.chain);
    return [
      address.toFriendly(bounceable: false, testOnly: testOnly).toString(),
      address.toFriendly(bounceable: true, testOnly: testOnly).toString(),
      raw,
    ];
  }

  bool get _isToken => widget.coin.contractAddress != null;

  /// 按当前币种链构造 RPC（sepolia 走测试网端点 + chainId）。
  EthRpcClient get _client => _rpc ??= rpcClientForChain(widget.coin.chain);

  /// 表单内容写回当前地址的草稿槽（切换地址类型/销毁页面前调用）。
  void _saveFormDraft() {
    _formDraft
      ..to = _toController.text
      ..amount = _amountController.text
      ..comment = _commentController.text;
  }

  /// 从剪贴板粘贴对方地址（老板 2026-12-15）：读系统剪贴板整串写入地址框
  /// （覆盖已有内容）；剪贴板为空静默返回，不用弹提示。
  Future<void> _pasteFromClipboard() async {
    final text = await Clipboard.getData(Clipboard.kTextPlain);
    final value = text?.text?.trim();
    if (value == null || value.isEmpty || !mounted) return;
    setState(() => _toController.text = value);
  }

  /// 从当前地址的草稿槽恢复表单内容（切换地址类型/打开弹层时调用）。
  void _loadFormDraft() {
    _toController.text = _formDraft.to ?? '';
    _amountController.text = _formDraft.amount ?? '';
    _commentController.text = _formDraft.comment ?? '';
    _scheduleAddressInvalidCheck();
    _scheduleAmountInvalidCheck();
  }

  /// 反馈区摘要（老板 2026-12-14 建、2026-12-19 结构化）：From/To/Amount/
  /// Notes 单独成块、用标签样式渲染，不再塞进进度文本区。
  /// 收发地址/金额/备注一律由调用方传入发起瞬间的快照，不读控制器——
  /// 弹层中途关掉时控制器已被 dispose（2026-12-14 评审）。
  TransferSummary _transferSummary({
    required String to,
    required String amount,
    required String comment,
  }) {
    return TransferSummary(
      from: _currentAddress,
      to: to,
      amount: amount,
      symbol: widget.coin.symbol,
      note: comment.isNotEmpty ? comment : null,
    );
  }

  /// 按当前地址（[_feedbackKey]）回传转账进度与领水反馈到 UI（2026-12-14）：
  /// 同一币种不同地址是不同账户，切换 BTC SegWit/Legacy、TON V5/V4 时必须
  /// 换成对应地址的那份，不能沿用上一个地址的提示。
  void _replayFeedback() {
    final replay = SendProgressStore.get(_feedbackKey);
    // busy 超时按失效处理（2026-12-14 评审）：广播 future 若挂死，死认 store
    // 里的 busy 会让重开的弹层发送钮永久禁用，只能重启进程。
    _sendBusy = (replay?.busy ?? false) && !isStaleBusy(replay);
    _sendProgress = replay?.text;
    _sendProgressKey = _feedbackKey;
    _txExplorerUrl = replay?.explorerUrl;
    _txExplorerText = replay?.explorerText;

    final faucet = FaucetFeedbackStore.get(_feedbackKey);
    // busy 超过 3 分钟按失效处理：进程内请求挂死时不会永远转圈点不了
    final staleBusy =
        faucet != null &&
        faucet.busy &&
        DateTime.now().difference(faucet.at) > const Duration(minutes: 3);
    _faucetBusy = faucet != null && faucet.busy && !staleBusy;
    _faucetLines = faucet?.lines ?? const [];
  }

  /// 资产页币价状态变化（询价中/取价完成/失败）时同步刷新胶囊美元行。
  void _onValuationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.valuation?.addListener(_onValuationChanged);
    // 恢复顺序（2026-12-14 重构）：先恢复地址类型**选择器**（币种级草稿），
    // 得知当前地址后再取地址级草稿（表单内容）与余额槽——键都依赖地址。
    _sheetTab = _draft.tab ?? _sheetTab;
    // 观察账户没有转账标签：草稿里残留的 tab=1 回落到收款页
    if (_isWatchOnly && _sheetTab == 1) _sheetTab = 0;
    _feeTier = _draft.feeTier ?? _feeTier;
    // 自定义费率随草稿一起恢复（2026-12-15 审查）：只回来的档位没有数字
    // 就用不了；兜底仍回退 normal，避免发送钮被禁且显示费率与实际不符。
    final draftCustomRate = _draft.customFeeRate;
    if (_isBtc && draftCustomRate != null && draftCustomRate >= btcMinFeeRate) {
      _customFeeCtrl.text = _formatBtcFeeRate(draftCustomRate);
    }
    final draftEvmGwei = _draft.customEvmFeeGwei;
    if (_isEvm && draftEvmGwei != null && draftEvmGwei > 0) {
      _customFeeCtrl.text = _formatGwei(draftEvmGwei);
    }
    final draftTonDeposit = _draft.customTonDeposit;
    if (_isTon &&
        _isToken &&
        draftTonDeposit != null &&
        draftTonDeposit >= tonJettonDepositMin &&
        draftTonDeposit <= tonJettonDepositMax) {
      _customFeeCtrl.text = _formatTonDeposit(draftTonDeposit);
    }
    if (_feeTier == FeeTier.custom && !_customFeeValid) {
      _feeTier = FeeTier.normal;
    }
    _btcAddressType = _draft.btcAddressType ?? _btcAddressType;
    // 默认版本与资产页共用 [WalletStore.tonVersionFor]（2026-12-14 评审，
    // 此前两处各自写死默认值，原生账户列表查 V5、弹层走 V4 而错位）：
    // TON 原生助记词账户默认 V4R2（wallet.ton.org 同源口径），多链 BIP39
    // 账户维持 V5R1（Tonkeeper 风格）；用户切过版本则以草稿为准。
    _tonContractVersion = WalletStore.tonVersionFor(
      widget.account,
      widget.coin.key,
    );
    _loadFormDraft();
    // 失败色与余额按当前地址槽位取：BTC SegWit/Legacy、TON V5/V4 各看各的
    _balanceFailed = _storedFailedForCurrentAddress ?? widget.initialFailed;
    _balance =
        _storedBalanceForCurrentAddress ?? widget.initialBalance ?? _balance;
    // TON 原生余额跨币种共享：原生 GRAM 弹层查过的值，jetton 弹层打开即能
    // 用于押金/手续费不足判断，不必等本轮余额查询回来（老板 2026-12-23）。
    if (_isTon) {
      _tonNativeBalanceNanoton = CoinSheetRuntimeStore.tonNativeBalanceNanoton[
          CoinSheetRuntimeStore.tonNativeBalanceKey(
              widget.account.id, _tonSelectedAddress)];
    }
    // 来源说明与余额同槽回放（老板 2026-12-19）：切回/重开既有余额就有一行
    // Updated at，不再清空重取导致屏幕跳格。
    _balanceSource = _storedBalanceSource;
    _balanceUpdatedAt = _storedBalanceUpdatedAt;
    // 方案 1（老板 2026-12-14）：进度/结果从 store 回放——弹层中途关掉后
    // 重开，仍能看到上一笔的进度与终态（busy 时发送钮保持禁用）。
    _replayFeedback();
    // 历史从进程级 store 回放（老板 2026-12-19）：切换币种/关弹层重开时
    // 直接显示已翻页的列表，不再从头拉（_buildBtcHistoryTab 见地址匹配不补拉）。
    _restoreHistory(_selectedAddress);
    // 只有当前页才立刻查余额（2026-12-14 翻页）：PageView 在拖动时会预建
    // 相邻页，那些页先显示列表带过来的初值，等真正翻到再查。
    if (widget.active) _refreshBalance();
    if (_isBtc) unawaited(_loadBtcFeeRates());
    if (_isEvm) unawaited(_loadEvmFeeRates());
    // 草稿直开转账 tab 时也要拉 UTXO 缓存：否则费率估算整程为 null，
    // 只显示 sat/vB 没有具体金额（切走再切回才触发）
    if (_sheetTab == 1 && _isBtc) unawaited(_loadFeeUtxos());
    _startAutoRefresh();
    // 必填项变化时刷新发送钮可用态（2026-12-14 老板拍板）
    _toController.addListener(_onAddressChanged);
    _amountController.addListener(_onAmountChanged);
    // 自定义费率变化同样要刷新发送钮可用态（老板 2026-12-15）
    _customFeeCtrl.addListener(_onRequiredChanged);
    // 草稿恢复的 to/amount 不会触发 listener（controller 赋值不触发），
    // 主动估一次 gas，让重进弹层时费轴就显示真实手续费（审查 P3）。
    if (_isEvm) unawaited(_estimateEvmGasForFee());
  }

  @override
  void didUpdateWidget(covariant _CoinSheetBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // valuation 实例被父层换新时跟随重挂监听（评审 2026-12-25）：否则旧
    // notifier 上挂着本页 listener 泄漏，新实例永不被监听，美元行染红失效
    if (widget.valuation != oldWidget.valuation) {
      oldWidget.valuation?.removeListener(_onValuationChanged);
      widget.valuation?.addListener(_onValuationChanged);
    }
    if (widget.active == oldWidget.active) return;
    // 翻到这一页：重新计时并去抖查一次（离屏期间余额可能已变）；
    // 翻走：停表（多页同时 31s 轮询会把 RPC 额度浪费在没有人在看的币上）。
    // 翻走**不** dispose 页级 EthRpcClient（2026-12-14 老板拍板）：一个
    // http.Client 的连接池代价很小，而 EthRpcClient.dispose 等于
    // HttpClient.close(force: true)——会把正在广播的转账请求掐断，用户
    // 看到「广播失败」但链上可能已经发出。宁可每页留一个连接池。
    _startAutoRefresh();
    _activationDebounce?.cancel();
    // 费率档位标注的呼吸 = 正在拉费率；翻走/切走时停，回到本页且仍在拉时续上
    _syncFeePulse();
    if (widget.active) {
      // onPageChanged 在拖过 0.5 阈值时即触发——拖一半又弹回的 peek 手势
      // 不该白发一次余额查询，去抖到翻页动画结束后仍停在页上才查（评审 #3）
      _activationDebounce = Timer(const Duration(milliseconds: 600), () {
        if (mounted && widget.active) _refreshBalance();
      });
    }
  }

  /// 31s 自动刷新（老板 2026-12-11：质数秒数）：只在当前页跑。
  void _startAutoRefresh() {
    _autoRefresh?.cancel();
    _autoRefresh = null;
    if (!widget.active) return;
    _autoRefresh = Timer.periodic(
      const Duration(seconds: 31),
      (_) => _refreshBalance(),
    );
  }

  @override
  void dispose() {
    widget.valuation?.removeListener(_onValuationChanged);
    // 落草稿：页面被销毁（翻走/关弹层）后，下次进来能接着填。表单内容
    // 写当前地址的槽，选择器/tab/费率档写币种级草稿（2026-12-14 拆两层）。
    _saveFormDraft();
    // 历史写回进程级 store（老板 2026-12-19）：PageView 翻走/关弹层销毁页时
    // 保住已翻页列表，切回/重开时由 initState 回放。
    _stashHistory();
    _draft
      ..tab = _sheetTab
      ..feeTier = _feeTier
      ..customFeeRate = _isBtc ? _customFeeRate : null
      ..customEvmFeeGwei = _isEvm ? _customEvmFeeGwei : null
      ..customTonDeposit = (_isTon && _isToken) ? _customTonDeposit : null
      ..btcAddressType = _btcAddressType
      ..tonContractVersion = _tonContractVersion;
    // 选择器持久化：下次启动弹层停在上次选的抽屉（2026-12-14 老板拍板）
    unawaited(CoinSheetDraftStore.persistSelector(_storeKey));
    _autoRefresh?.cancel();
    _activationDebounce?.cancel();
    _addressInvalidDebounce?.cancel();
    _amountInvalidDebounce?.cancel();
    // 收掉页级 RPC 客户端（2026-12-14）：页面现在翻走即销毁，不收的话每次
    // 进出都会新建一个 http.Client。三种「忙」都不能收：发送中收会把正在
    // 广播的请求掐断（用户看到失败、链上可能已发出）；查询中收会让那一轮
    // 变成伪失败（翻回来整张卡变红）；EVM 确认轮询持有同一个 client 且要在
    // 弹层关闭后继续跑（方案 2 的终态通知）。忙就留着等 GC。
    if (!_sendBusy && !_loading && !_evmTracking) {
      _rpc?.dispose();
      _rpc = null;
    }
    // 忙着收不了的情况，由 _disposeRpcIfIdle 在忙态结束时补收。
    // 转账 tab 表单控制器（老板 2026-12-13）：随弹层销毁统一释放
    _toController.removeListener(_onAddressChanged);
    _amountController.removeListener(_onAmountChanged);
    _toController.dispose();
    _amountController.dispose();
    _commentController.dispose();
    _customFeeCtrl.dispose();
    _sheetScrollCtrl.dispose();
    _feePulse.dispose();
    super.dispose();
  }

  /// 忙态结束后的延迟回收（2026-12-14 评审）：dispose 时若正处于发送/查询/
  /// 确认轮询，页级 EthRpcClient 不能当场收（会掐断广播、制造伪失败）；
  /// 但页面已销毁后不再有 dispose 兜底，每处忙态结束时调这里补收一次，
  /// 否则每次「带忙关弹层」都会漏一个持 socket 的 http.Client。
  void _disposeRpcIfIdle() {
    if (mounted || _rpc == null) return;
    if (_sendBusy || _loading || _evmTracking) return;
    _rpc!.dispose();
    _rpc = null;
  }

  /// 刷新余额。
  ///
  /// 守护只在**本页实例**内生效（刷新中点余额/定时器到期一律忽略，老板
  /// 2026-12-11）。翻走会销毁页面，翻回来是新一轮查询——旧那一轮不会取消，
  /// 会跑完并把结果写回地址槽与列表。多一次请求换掉「跨页面在途管理」
  /// 的复杂度，老板 2026-12-14 拍板接受。
  Future<void> _refreshBalance() async {
    // 按地址槽区分在途查询：SegWit 未结束就切到 Legacy 时，Legacy 的查询
    // 要照常发起（只拦同一地址的重复查询），否则旧地址的结果晚到会覆盖
    // 新地址的显示（2026-12-14 老板实测）。
    final slotKey = _feedbackKey;
    if (_loadingSlotKey == slotKey) return;
    _loadingSlotKey = slotKey;
    // 币价借余额刷新一起拉（老板 2026-12-25）：弹层单价与资产价同步呼吸，
    // 复用资产页同一份取价与在途守卫，不另发重复请求。
    // 延到本帧结束后触发：弹层 initState 期间资产页可能正在 build，
    // 直接回调会让资产页 setState 撞「called during build」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onRefreshPrices?.call();
    });
    // 费率借余额刷新一起拉（老板 2026-12-16）：31s tick / 手动点刷 / 下拉
    // 都走这里，费率呼吸与余额刷新同步；并发由 _feeRatesLoading 挡住。
    if (_isBtc) unawaited(_loadBtcFeeRates());
    if (_isEvm) unawaited(_loadEvmFeeRates());
    // _balanceFailed 不在开始时清空（2026-12-13 拍板）：失败态（余额染红）
    // 保留到下次获取成功，刷新过程中红色持续可见。
    setState(() {
      _loading = true;
    });
    try {
      await _runBalanceQuery(slotKey);
    } finally {
      // 只有仍是本地址在途时才收忙态：已被别的地址顶掉时由那边的查询管理。
      if (_loadingSlotKey == slotKey) {
        _loadingSlotKey = null;
        _loading = false;
        if (mounted) setState(() {});
      }
      _disposeRpcIfIdle();
    }
  }

  /// 真正发一次余额查询：结果先落进程级状态（页面可能已销毁，列表和翻回来
  /// 的新页都要这份），再更新本页 UI。
  Future<void> _runBalanceQuery(String slotKey) async {
    // 代次校验（评审 2026-12-14）：查询期间同一地址可能又发起一轮（翻走再
    // 翻回），新一轮已把槽内 seq 推高；旧轮晚到不得覆盖新写回（同
    // SendProgressStore.putForTx）。
    final slot = CoinSheetRuntimeStore.ensure(slotKey);
    final seq = ++slot.balanceQuerySeq;
    // 写回纪律：记录查询时的地址；在途查询返回后必须确认仍是同一地址、
    // 同一槽位、同一代次才允许覆盖字段（TON V5/V4 是不同账户）。
    final queryAddress = _currentAddress;
    int? freshTonNativeBalance;
    BigInt? freshEvmNativeBalanceWei;
    int? freshSolanaNativeBalanceLamports;
    String? freshJettonWalletAddress;
    String? freshBalanceSource;
    // 查询发起时先记下首选端点（老板 2026-12-19）：首次成功前占位行显示
    // 「正在查的接口」；失败换备用端点/成功后都会被真实来源覆盖。
    setState(() {
      _balanceProbingSource = _isBtc
          ? (_isBtcTestnet ? btcTestnetApiBases : btcApiBases).first
          : _isTon
          ? (isTestnetChain(widget.coin.chain)
                    ? tonTestnetApis
                    : tonMainnetApis)
                .first
          : _isSolana
          ? solanaRpcUrl(widget.coin.chain)
          : _client.currentUrlMasked;
    });
    try {
      String display;
      if (_isBtc) {
        // BTC：blockstream/mempool 公共 API。segwit/legacy 是同一把私钥的
        // 两种脚本锁法，但链上余额分开记（UTXO 各自独立），按标签各查各的。
        final sats = await fetchBtcBalanceSats(
          _btcAddress,
          testnet: _isBtcTestnet,
          onSource: (source) => freshBalanceSource = source,
        );
        // 余额变化即历史过期（老板 2026-12-15 构想）：余额 31s tick 顺带
        // 探测，历史不再自己轮询
        _markBtcHistoryStaleOnBalance(sats);
        display = satoshiToBtcString(sats);
      } else if (_isTon) {
        final testnet = isTestnetChain(widget.coin.chain);
        if (_isToken) {
          // TON 合约代币（jetton）：master.get_wallet_address → jetton wallet
          // 的 get_wallet_data；持有者地址沿用当前 V5 收款地址
          final jetton = TonJettonClient(testnet: testnet);
          late final BigInt raw;
          try {
            raw = await jetton.fetchBalance(
              widget.coin.contractAddress!,
              _tonSelectedAddress,
              onWalletAddress: (wallet) => freshJettonWalletAddress = wallet,
            );
            freshBalanceSource = jetton.sourceUrl;
          } finally {
            jetton.dispose();
          }
          display = formatTokenAmount(raw, widget.coin.decimals);
          // 顺带查原生 TON 余额供押金校验；失败不影响代币余额显示/红字。
          // 偶发限流/超时重试一次，再退回跨币种共享缓存（老板 2026-12-23）：
          // 否则原生余额为 0 却因这一路静默失败而漏掉「手续费不足」。
          // 先存局部变量，等下面 seq/槽位守卫通过后再写回字段——否则
          // V5↔V4 切换时在途的旧查询会拿别人账户的余额覆盖当前值。
          // 地址同样在 await 前捕获：查询 key/写回都要用发起时的地址，
          // 避免在途时切账户导致 A 的余额缓存进 B 的键（老板 2026-12-25 评审）。
          final queryTonAddress = _tonSelectedAddress;
          try {
            freshTonNativeBalance = await fetchTonBalanceNanoton(
              queryTonAddress,
              testnet: testnet,
            );
          } catch (_) {
            try {
              freshTonNativeBalance = await fetchTonBalanceNanoton(
                queryTonAddress,
                testnet: testnet,
              );
            } catch (_) {}
          }
          final tonNativeKey = CoinSheetRuntimeStore.tonNativeBalanceKey(
            widget.account.id,
            queryTonAddress,
          );
          // 地址在查询期间被切换则不写缓存（同下面槽位守卫的口径），
          // 防止在途旧结果毒化新地址的共享缓存。
          if (_tonSelectedAddress == queryTonAddress) {
            if (freshTonNativeBalance != null) {
              CoinSheetRuntimeStore.tonNativeBalanceNanoton[tonNativeKey] =
                  freshTonNativeBalance;
            } else {
              freshTonNativeBalance =
                  CoinSheetRuntimeStore.tonNativeBalanceNanoton[tonNativeKey];
            }
          }
        } else {
          // 原生 TON：toncenter v2（主网/测试网端点按 chain 选）
          // 地址在 await 前捕获，缓存 key 用发起查询时的地址
          final queryTonAddress = _tonSelectedAddress;
          final nanoton = await fetchTonBalanceNanoton(
            queryTonAddress,
            testnet: testnet,
            onSource: (source) => freshBalanceSource = source,
          );
          if (_tonSelectedAddress == queryTonAddress) {
            CoinSheetRuntimeStore.tonNativeBalanceNanoton[
                CoinSheetRuntimeStore.tonNativeBalanceKey(
                    widget.account.id, queryTonAddress)] = nanoton;
          }
          display = nanotonToTonString(nanoton);
        }
      } else if (_isSolana) {
        final client = SolanaRpcClient(
          urls: solanaRpcUrls(widget.coin.chain),
        );
        try {
          if (_isToken) {
            final raw = await client.getTokenBalanceRaw(
              _currentAddress,
              widget.coin.contractAddress!,
            );
            display = formatTokenAmount(raw, widget.coin.decimals);
            freshBalanceSource = client.currentUrl;
            // 顺带查 SOL 原生余额供手续费/ATA 押金校验（失败不拦代币余额）
            try {
              freshSolanaNativeBalanceLamports =
                  await client.getBalanceLamports(_currentAddress);
            } catch (_) {}
          } else {
            final lamports = await client.getBalanceLamports(_currentAddress);
            freshSolanaNativeBalanceLamports = lamports;
            freshBalanceSource = client.currentUrl;
            display = lamportsToSolString(lamports);
          }
        } finally {
          client.dispose();
        }
      } else if (_isToken) {
        // 合约代币：balanceOf（最小单位）→ 按 decimals 换算显示
        final raw = await _client.getTokenBalance(
          widget.coin.contractAddress!,
          _address,
        );
        freshBalanceSource = _client.currentUrlMasked;
        display = formatTokenAmount(raw, widget.coin.decimals);
        // 顺带查原生 EVM 余额供 gas 不足校验（老板 2026-12-19）：gas 从原生币
        // 扣，代币余额够而原生币为 0 时也要报「余额不足」，否则点发送才失败。
        // 与 TON 押金一样先存局部变量，等下面 seq/槽位守卫通过后再写回。
        try {
          final wei = await _client.getBalance(_address);
          freshEvmNativeBalanceWei = wei.getInWei;
        } catch (_) {}
      } else {
        // 原生币（ETH）：getBalance
        final wei = await _client.getBalance(_address);
        freshBalanceSource = _client.currentUrlMasked;
        display = wei.getInWei.toEtherString();
      }
      // 槽位写回永远安全：查询钉在自己的地址槽上。代次已过期（同一地址
      // 有更新的查询在先）则整段跳过，旧数据不写回。
      if (seq != slot.balanceQuerySeq) return;
      // 原生 TON 余额同样过守卫：只接受「本轮、本地址」的结果，且当前
      // 显示的仍是发起查询时的地址（主题 A，老板 2026-12-16）。
      if (freshTonNativeBalance != null &&
          _feedbackKey == slotKey &&
          queryAddress == _currentAddress) {
        _tonNativeBalanceNanoton = freshTonNativeBalance;
      }
      // 原生 EVM 余额同样过守卫：只收本轮、本地址的结果（老板 2026-12-19）
      if (freshEvmNativeBalanceWei != null &&
          _feedbackKey == slotKey &&
          queryAddress == _currentAddress) {
        _evmNativeBalanceWei = freshEvmNativeBalanceWei;
      }
      if (freshSolanaNativeBalanceLamports != null &&
          _feedbackKey == slotKey &&
          queryAddress == _currentAddress) {
        _solanaNativeBalanceLamports = freshSolanaNativeBalanceLamports;
      }
      // jetton wallet 地址随余额查询顺带算出，同槽/同代次守卫才写回，
      // 与余额共用本方法末尾的 setState 触发 rebuild（老板 2026-12-19）。
      if (freshJettonWalletAddress != null &&
          _feedbackKey == slotKey &&
          queryAddress == _currentAddress) {
        _jettonWalletAddress = freshJettonWalletAddress;
      }
      if (freshBalanceSource != null &&
          _feedbackKey == slotKey &&
          queryAddress == _currentAddress) {
        _balanceSource = freshBalanceSource;
        _balanceUpdatedAt = DateTime.now();
        // 同槽保存来源/时间（老板 2026-12-19）：切回/重开时回放，不跳格
        slot.lastSource = _balanceSource;
        slot.lastUpdatedAt = _balanceUpdatedAt;
      }
      slot.lastText = display;
      slot.lastFailed = false;
      // 当前显示与列表回传只在查询的地址仍是当前选中地址时才允许覆盖——
      // 否则切到 Legacy 后，晚到的 SegWit 结果会把 Legacy 的余额数字和
      // 失败色一起盖掉（2026-12-14 老板实测）。
      if (_feedbackKey != slotKey) return;
      // 成功即回传列表页（老板 2026-12-11）：卡片显示与 session 缓存同步，
      // 关掉弹层后列表金额不会短暂停留在旧值；同时清掉失败色（2026-12-13：
      // 列表与弹层同一个币的状态必须一致，弹层成功了列表不该还红着）
      widget.onBalanceResult?.call(display, failed: false);
      if (!mounted) return;
      setState(() {
        _balance = display;
        _balanceFailed = false; // 成功即清除失败态（余额恢复品牌蓝）
      });
      // 全链共享：每 31s 余额 tick 顺带静默刷一次历史（history tab 激活时），
      // 补 mempool/pending 等不改确认余额的盲区。所有币种统一在这里驱动，
      // 不再按链分叉（BTC 的余额数值变化单独标 stale，见上面 BTC 分支）。
      // 内部靠全局避让守卫防重叠重复刷。
      if (_sheetTab == 2 && widget.active) {
        _refreshHistory(periodic: true);
      }
    } catch (_) {
      // 代次已过期：失败也不写回，避免旧轮把新轮的正常状态染红。
      if (seq != slot.balanceQuerySeq) return;
      slot.lastFailed = true;
      if (_feedbackKey != slotKey) return;
      // 失败同样回传：列表卡片跟着染红。数字只用「明确按当前地址存过的值」
      // （_storedBalanceForCurrentAddress），没有则回传 ... 占位——绝不能兜底
      // _balance（那可能是上一个地址的数字，切抽屉+查询失败时会串到新地址卡片）。
      widget.onBalanceResult?.call(
        _storedBalanceForCurrentAddress ?? balancePending,
        failed: true,
      );
      if (!mounted) return;
      setState(() => _balanceFailed = true);
    }
  }

  /// 金额输入（小数字符串）→ 最小单位 BigInt（按币种 decimals）。
  BigInt _parseAmount(String input, int decimals) {
    final parts = input.trim().split('.');
    if (parts.length > 2) throw const FormatException('too many dots');
    final whole = parts[0].isEmpty ? '0' : parts[0];
    final frac = (parts.length == 2 ? parts[1] : '').padRight(decimals, '0');
    if (parts.length == 2 && parts[1].length > decimals) {
      throw const FormatException('too many fraction digits');
    }
    return BigInt.parse('$whole$frac');
  }

  /// 标题旁小徽标（测试/合约）：与 asset_page 卡片徽标同风格——
  /// 测试绿色系、合约偏黄系（老板 2026-12-10：两处对调，自添币卡已是浅黄）。
  Widget _coinBadge(String label, {required bool contract}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: contract
            ? const Color(0xFFFFB930).withValues(alpha: 0.30)
            : Colors.green.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: contract ? const Color(0xFF6B4400) : Colors.green.shade800,
        ),
      ),
    );
  }

  /// 显示状态眼钮（老板 2026-12-11）：无底色，融入标题行放在币名前；眼睛
  /// 开/合表达币种在资产页列表/托盘的可见状态，点按切换并回调持久化。
  Widget _visibilityEyeButton({
    required bool visible,
    required ValueChanged<bool> onChanged,
  }) {
    return IconButton(
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      iconSize: 18,
      color: Theme.of(context).colorScheme.outline,
      icon: Icon(visible ? Icons.visibility : Icons.visibility_off),
      onPressed: () => onChanged(!visible),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    // 外框（高度/底色/圆角/关闭钮/更多菜单）在 _CoinSheetPager 里，翻页时
    // 固定不动；这里只是这一枚币的内容列（2026-12-14 左右滑动换币）。
    // 隐藏币的暖灰蒙版也在外框上（整张弹层统一）。
    return SafeArea(
      child: Column(
        // 撑满（老板 2026-12-13）：SheetFrame 的 Stack 传的是松约束，
        // min 会让 Expanded 拿不到多余空间、底部标签条贴不到弹层底。
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 最顶端标题固定不动（老板 2026-12-19 钉死）：只有余额胶囊进
          // 滚动区，键盘弹出时可随表单滚出视野给表单让位；最底部标签条也
          // 留在滚动区外固定。浅灰底铺满滚动视口（隐藏币仍走透明透出蒙版），
          // IndexedStack 各 tab 独立保状态。
          _buildTopPanel(colors, l10n),
          Expanded(
            child: Container(
              color: widget.hidden
                  ? Colors.transparent
                  : const Color(0xFFF5F6F8),
              child: SingleChildScrollView(
                controller: _sheetScrollCtrl,
                // iOS 默认 BouncingScrollPhysics：滚到底继续上拉会橡皮筋式
                // 拉长内容、露出空白（老板 2026-12-23 报「能不断拉长页面」）。
                // 弹层是固定高度的表单/账单，不需要回弹，夹住边界即可。
                physics: const ClampingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildBalanceCapsule(colors, l10n),
                    Padding(
                      // 余额胶囊到 tab 标题的间距 16+14=30 → 8+6=14，
                      // 减半（老板 2026-12-20）
                      padding: const EdgeInsets.only(top: 6),
                      child: IndexedStack(
                        index: _sheetTab,
                        // 只布局当前 tab，非当前 tab 用零尺寸占位（老板 2026-12-23）：
                        // IndexedStack 会把所有子节点都布局并按最大子节点定高，
                        // Activity 历史一长，Receive/Transfer 就继承它的滚动高度，
                        // 上滑能滑进一大片空白、iOS 回弹时像「页面被不断拉长」。
                        // 各 tab 的持久状态都在 _CoinSheetBodyState 里，不靠
                        // 非当前 tab 保活；切回时按当前状态重建即可。
                        children: [
                          // ── 收款 tab：二维码 + 地址行（原常驻块整体迁入）──
                          // CenterMinScroll（老板 2026-12-14）：内容纵向对齐顶部，
                          // 超出时可滚动。
                          _sheetTab == 0
                              ? Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 收款 tab 内容标题：标题居中；Test coins 链接放
                                // 标题行右侧（Stack 定位，不挤偏标题），反馈在
                                // 标题行下方右对齐（老板 2026-12-16）。
                                Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Text(
                                      l10n.assetPageReceiveAddress,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E2A44),
                                      ),
                                    ),
                                    // 用 Positioned 贴 Stack 底部——Align 在 Stack 里
                                    // 仍会被 Stack.alignment:center 居中，bottomRight
                                    // 不生效（Test coins 偏高就是这个原因）
                                    if (_isFaucetAvailable)
                                      Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: _buildFaucetButton(l10n, colors),
                                      ),
                                  ],
                                ),
                                // 领水反馈不再显示在标题下（老板 2026-12-19）：
                                // 只在顶部通知条播报（成功/失败各 10s），避免重复占位。
                                const SizedBox(height: 16),
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      // 隐藏币弹层是暖灰蒙版：二维码跟底色一起变
                                      // 透明，别留一块白底抢眼（老板 2026-12-15）。
                                      // QrPainter 不传 emptyColor 时空格本就不绘制，
                                      // 透明底直接透出蒙版，深色码点仍可扫。
                                      color: widget.hidden
                                          ? Colors.transparent
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: colors.outlineVariant,
                                        width: 1,
                                      ),
                                    ),
                                    child: SizedBox(
                                      // 200→160（老板 2026-12-19：二维码缩小，省空间）
                                      width: 160,
                                      height: 160,
                                      child: CustomPaint(
                                        painter: QrPainter.withQr(
                                          qr: QrCode.fromData(
                                            data: _selectedAddress,
                                            errorCorrectLevel:
                                                QrErrorCorrectLevel.L,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                // 二维码下地址行（老板 2026-12-12）：可点跳区块链浏览器 +
                                // 拷贝钮。TON 把该版本的三种地址写法全列出来，一行一个
                                // （跳转统一用 friendly 地址）；BTC/其他链单行显示当前
                                // 选中地址。
                                if (_isTon)
                                  for (final address in _tonAddressList)
                                    Center(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: _AddressRow(
                                          address,
                                          chain: widget.coin.chain,
                                          // tonviewer 不认 raw `0:` 格式：三种写法同
                                          // 账户，跳转统一用 friendly 地址
                                          linkAddress: _tonSelectedAddress,
                                        ),
                                      ),
                                    )
                                else
                                  Center(
                                    child: _AddressRow(
                                      _selectedAddress,
                                      chain: widget.coin.chain,
                                    ),
                                  ),
                                // jetton 代币：本地址在该代币下的 wallet 合约地址
                                // （老板 2026-12-19）。明确标注「查询用、非收款地址」
                                // ——别人转代币仍扫上面的 owner 地址，wallet 地址只用于
                                // 在浏览器查这个代币的余额/持仓。随余额查询顺带算出。
                                if (_isTon &&
                                    _isToken &&
                                    _jettonWalletAddress != null) ...[
                                  const SizedBox(height: 12),
                                  Center(
                                    child: Text(
                                      l10n.coinSheetJettonWalletLabel,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  // 三种写法逐行显示（UQ/0Q、EQ/kQ、raw）；
                                  // tonviewer 不认 raw，跳转统一用 friendly
                                  // non-bounceable（与 owner 地址行同口径）
                                  for (final walletAddress
                                      in _jettonWalletAddressList)
                                    Center(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: _AddressRow(
                                          walletAddress,
                                          chain: widget.coin.chain,
                                          linkAddress:
                                              _jettonWalletAddressList.first,
                                        ),
                                      ),
                                    ),
                                ],
                                // 领水进度行（老板 2026-12-23）：像转账进度行一样
                                // 逐行累积落在收款 tab 底部、地址下面，新行在前；
                                // 成功青 / 失败红，跨关-开由 FaucetFeedbackStore 回放。
                                if (_faucetLines.isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  _buildFaucetProgressText(),
                                ],
                              ],
                            ),
                              )
                              : const SizedBox.shrink(),
                          // ── 转账 tab：表单迁入（原 _showSendDialog AlertDialog）──
                          _sheetTab == 1
                              ? _buildSendTab()
                              : const SizedBox.shrink(),
                          // ── 交易历史 tab：BTC 走 Esplora；EVM 走 Alchemy
                          // getAssetTransfers（代币跟自己合约 erc20）；TON 走
                          // toncenter getTransactions；Solana 走 getSignaturesForAddress
                          // ──
                          _sheetTab == 2
                              ? (_isBtc || _isEvm || _isTon || _isSolana
                                  ? _buildBtcHistoryTab(colors)
                                  : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      l10n.assetPageHistory,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E2A44),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      l10n.assetPageHistorySoon,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ))
                              : const SizedBox.shrink(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 底部标签栏外部跟着内容区的浅灰底，只有三个标签的
          // 圆角胶囊保持白底（老板 2026-12-16）；钉在滚动区外固定
          Container(
            color: widget.hidden ? Colors.transparent : const Color(0xFFF5F6F8),
            child: _buildBottomTabBar(l10n),
          ),
        ],
      ),
    );
  }

  /// 领水入口（老板 2026-12-16：放 Receive 标题行右侧，纯链接样式）。
  /// 点击后文字不变，只在前面加旋转图标；图标位常驻以免文字左右晃动。
  Widget _buildFaucetButton(AppLocalizations l10n, ColorScheme colors) {
    final textColor = widget.hidden
        ? colors.onSurface
        : const Color(0xFF2271F7);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _faucetBusy ? null : _requestFaucet,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 常驻 14px 图标位：忙时放 spinner，否则留空，文字位置不跳
              SizedBox(
                width: 14,
                height: 14,
                child: _faucetBusy
                    ? CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor,
                      )
                    : null,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.coinSheetFaucetButton,
                style: TextStyle(fontSize: 13, color: textColor),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 余额卡内展示的余额查询来源：成功「Updated at HH:MM:SS by\n网址」，
  /// 余额下的注解行：更新时间/查询接口。始终用原色不翻红（老板 2026-12-19
  /// 定稿）——失败态由余额数字自身的红色表达，注解只是辅助信息，不抢目光。
  /// [-formatFeeClock] 是通用 HH:MM:SS 格式化器，这里借来显示余额更新时间。
  String? _balanceSourceNote(AppLocalizations l10n) {
    if (_balanceSource == null) {
      // 从没成功取到过余额：占位行显示正在查的接口，高度与成功后一致，
      // 避免取到后胶囊突然撑大跳格（老板 2026-12-19）。
      return '${l10n.coinSheetBalanceProbing}\n${_balanceProbingSource ?? ''}';
    }
    return '${l10n.coinSheetFeeUpdatedAt(_formatFeeClock(_balanceUpdatedAt))}\n'
        '$_balanceSource';
  }

  /// 上方板块：标题栏 + 抽屉标签 / 余额卡（老板 2026-12-16：领水已移到
  /// Receive 标题行右侧，余额卡内显示余额来源）。
  /// 顶部用淡蓝渐变收圆角，和下方浅灰内容区一眼分开，层次感更清楚。
  Widget _buildTopPanel(ColorScheme colors, AppLocalizations l10n) {
    final hidden = widget.hidden;
    return Container(
      decoration: BoxDecoration(
        gradient: hidden
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // 下半内容区改浅灰后，这里加深一档蓝才能拉开层次
                // （老板 2026-12-16：原 EAF2FF→F6FAFF 太淡）
                colors: [Color(0xFFD6E5FF), Color(0xFFE9F1FF)],
              ),
        color: hidden ? Colors.white.withValues(alpha: 0.06) : null,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(28),
          bottom: Radius.circular(28),
        ),
        boxShadow: hidden
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF1E2A44).withValues(alpha: 0.07),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── 分组一：标题栏 + 抽屉标签 ──
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              children: [
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 显示状态眼钮（老板 2026-12-11）：与币名连在一起放标题
                      // 行最前，眼睛开/合表达资产页列表/托盘的可见状态。
                      _visibilityEyeButton(
                        visible: _visible,
                        onChanged: (v) {
                          // 状态翻面由外层 _CoinSheetPager 统一处理（老板
                          // 2026-12-15：不再关弹层），这里只回调。
                          widget.onVisibilityChanged?.call(v);
                        },
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        // 标题 SYMBOL @ chain name（老板 2026-12-08，与资产页
                        // 卡片同款）；@ 链名部分小字。老板 2026-12-17：与
                        // 资产页卡片一致，@ 链名包成灰色胶囊（Text.rich
                        // 无法嵌容器，标题改为 Row 组合）。
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                widget.coin.symbol,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 17,
                                  // 隐藏币：币名加删除线（老板 2026-12-11）
                                  decoration: _visible
                                      ? null
                                      : TextDecoration.lineThrough,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '/${chainDisplayName(widget.coin.chain)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurfaceVariant,
                                    // 隐藏币：@ chain 同加删除线（老板 2026-12-11）
                                    decoration: _visible
                                        ? null
                                        : TextDecoration.lineThrough,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.coin.isTestnet) ...[
                        const SizedBox(width: 6),
                        _coinBadge(l10n.assetPageTestnetBadge, contract: false),
                      ],
                      if (widget.coin.contractAddress != null) ...[
                        const SizedBox(width: 6),
                        _coinBadge(l10n.assetPageContractBadge, contract: true),
                      ],
                    ],
                  ),
                ),
                // 合约地址：作为标题的副标题/备注紧跟标题（老板 2026-12-11）
                // 上下间距 6/10→3/5（老板 2026-12-19：缩小一半）
                if (_isToken) ...[
                  const SizedBox(height: 3),
                  Center(
                    child: _AddressRow(
                      widget.coin.contractAddress!,
                      chain: widget.coin.chain,
                    ),
                  ),
                ],
                // 抽屉分类标签（TON 合约版本 / BTC 地址格式）：与标题同一
                // 语义组、紧贴在标题下；样式做成浅底胶囊分段，区别于底部
                // 主导航 dock（2026-12-15 设计）。
                // 有合约地址时是「合约地址→抽屉」间距 10→5；无合约地址的
                // 原生币仍是「标题→抽屉」间距，保持 10 不动。
                // 观察地址只有一个身份，不展示 V5/V4 或 BTC 格式切换器
                if (!_isWatchOnly && (_isTon || _isBtc)) ...[
                  SizedBox(height: _isToken ? 5 : 10),
                  _buildDrawerSelector(l10n),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 余额大胶囊（老板 2026-12-19）：原来钉在固定顶栏，键盘弹出时吃掉一大截
  /// 可用高度；拆成独立方法放进滚动区，可随表单滚出视野。最顶端标题与最
  /// 底部标签条仍固定不动。
  Widget _buildBalanceCapsule(ColorScheme colors, AppLocalizations l10n) {
    final hidden = widget.hidden;
    return Padding(
      // 底部 16→8（老板 2026-12-20）：与下方 tab 区的 top 6 合起来，
      // 余额到 Receive/Transfer/Activity 标题的间距从 30 减到 14。
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Container(
        // 胶囊内下 padding 12→6（老板 2026-12-19：默认地址下方间距减半）
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        decoration: BoxDecoration(
          // 余额卡底色用淡蓝渐变而不是纯白（老板 2026-12-15）：白底
          // 在表单式弹层里像可输入框；淡蓝面更像展示/资产金额卡。
          gradient: hidden
              ? null
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFE4EEFF), Color(0xFFF1F6FF)],
                ),
          color: hidden ? Colors.transparent : null,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: hidden
                ? Colors.white.withValues(alpha: 0.20)
                : const Color(0xFFCFE0F8),
          ),
          boxShadow: hidden
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF1E2A44).withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 余额上方的美元价（老板 2026-12-25）：左单价、右资产价；
            // 与资产卡同一份 UsdValuation 快照，无额外请求。
            // 资产价不能计算且初次计算成功前不渲染；成功后按当前余额 × 最近
            // 成功单价重算，不缓存历史文本以免不同抽屉串数。现价或余额任一在
            // 呼吸查询就一起呼吸，任一为旧/失败即染红。
            () {
              final valuation = widget.valuation;
              if (valuation == null ||
                  widget.coin.isTestnet ||
                  !defaultPriceProvider().supports(widget.coin)) {
                return const SizedBox.shrink();
              }
              final unitPrice = valuation.unitPriceTextFor(widget.coin.key);
              final unitFailed = valuation.unitPriceFailedFor(widget.coin.key);
              final assetPrice = valuation.textFor(widget.coin.key, _balance);
              final assetFailed = valuation.failedFor(
                widget.coin.key,
                _balance,
                balanceFailed: _balanceFailed,
              );
              final priceLoading = valuation.loading;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    flex: 2,
                    // 单价是一级数据：只跟自己的币价查询呼吸（与资产卡统一）
                    child: BreathingUsdText(
                      text: unitPrice,
                      animate: priceLoading,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      baseColor: unitFailed ? Colors.red : colors.onSurface,
                    ),
                  ),
                  if (assetPrice != null)
                    Expanded(
                      flex: 1,
                      // 资产价是二级派生量：现价或余额任一询价就呼吸
                      child: BreathingUsdText(
                        text: assetPrice,
                        animate: priceLoading || _loading,
                        textAlign: TextAlign.right,
                        baseColor: assetFailed
                            ? Colors.red
                            : colors.onSurfaceVariant,
                      ),
                    ),
                ],
              );
            }(),
            // 余额：仅大字数字（老板 2026-12-12），整体可点击强制刷新。
            Center(
              child: MouseRegion(
                // 手型常驻（老板 2026-12-11）；刷新中只是点击无效、不变色
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hoverBalance = true),
                onExit: (_) => setState(() => _hoverBalance = false),
                child: GestureDetector(
                  onTap: _loading ? null : () => _refreshBalance(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      // 刷新中的动态反馈（老板 2026-12-11）：余额做
                      // 深蓝↔浅蓝呼吸变色；布局零位移。
                      TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: _breathCycle.isEven ? 0 : 1,
                          end: _breathCycle.isEven ? 1 : 2,
                        ),
                        key: ValueKey(_loading),
                        duration: const Duration(milliseconds: 900),
                        builder: (context, t, _) {
                          final breath = 0.5 - 0.5 * math.cos(t * 2 * math.pi);
                          final base = _balanceFailed
                              ? Colors.red
                              : _hoverBalance && !_loading
                              ? const Color(0xFF1A5BD6)
                              : const Color(0xFF2271F7);
                          final color = _loading
                              ? Color.lerp(
                                  base,
                                  base.withValues(alpha: 0.35),
                                  breath,
                                )!
                              : base;
                          final fractionBase = base.withValues(alpha: 0.4);
                          final fractionColor = _loading
                              ? Color.lerp(
                                  fractionBase,
                                  fractionBase.withValues(alpha: 0.25),
                                  breath,
                                )!
                              : fractionBase;
                          // 只有「点前有整数」才拆大小字号（44/28）。
                          // 占位 '...' 的 dot==0，若也拆分则三个点整体
                          // 落进 28px 分数样式，行高比 44px 数字矮一截，
                          // 余额出来时模块会晃（老板 2026-12-15）。
                          final dot = _balance.indexOf('.');
                          final splitFraction = dot > 0;
                          return Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: !splitFraction
                                      ? _balance
                                      : _balance.substring(0, dot),
                                ),
                                if (splitFraction)
                                  TextSpan(
                                    text: _balance.substring(dot),
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w600,
                                      color: fractionColor,
                                    ),
                                  ),
                              ],
                            ),
                            style: Theme.of(context).textTheme.displayLarge
                                ?.copyWith(
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 44,
                                  // 行高压到 1.0（老板 2026-12-25 方案 1）：
                                  // 去掉 displayLarge 44px 字形自带的约 5px
                                  // 行距，让美元行与余额真正贴近，胶囊也变矮。
                                  height: 1.0,
                                ),
                          );
                        },
                        onEnd: () {
                          if (_loading && mounted) {
                            setState(() => _breathCycle++);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // 领水原位置改放费率来源备注（老板 2026-12-16）：
            // 成功「Updated at HH:MM:SS by\n网址」，兜底/过期翻红。
            () {
              final source = _balanceSourceNote(l10n);
              if (source == null) return const SizedBox.shrink();
              return Padding(
                // 间距 5→2（老板 2026-12-19）：更贴近余额，缩小胶囊高度
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  source,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.35,
                    // 注解始终原色，不随失败翻红（老板 2026-12-19）
                    color: colors.onSurfaceVariant,
                  ),
                ),
              );
            }(),
            // 我的当前地址（老板 2026-12-18）：从转账/账单 tab 移入余额
            // 大胶囊底部，地址归属一眼可见。可点跳浏览器 + 拷贝钮，与
            // 收款区同款 _AddressRow；TON 当前地址即 friendly，跳转同源。
            // 上方间距 8→4（老板 2026-12-19：默认地址上下间距减半）
            const SizedBox(height: 4),
            Center(
              child: _AddressRow(
                _currentAddress,
                chain: widget.coin.chain,
                linkAddress: _currentAddress,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 顶部抽屉分类选择器（TON 合约版本 / BTC 地址格式）：浅蓝底胶囊轨道，
  /// 选中项白底浮起、品牌蓝加粗（区别于底部主导航的实心品牌蓝 dock）。
  Widget _buildDrawerSelector(AppLocalizations l10n) {
    final values = _isTon ? const [0, 1] : const [0, 1, 2, 3];
    final selected = _isTon ? _tonContractVersion : _btcAddressType;
    final hidden = widget.hidden;
    String labelFor(int v) => _isTon
        ? tonContractVersionLabel(l10n, v)
        : btcAddressTypeLabel(l10n, v);

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _isTon ? 220 : 480),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: hidden
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFFE1EBFA),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: hidden
                  ? Colors.white.withValues(alpha: 0.18)
                  : const Color(0xFFD2E1F7),
            ),
          ),
          child: Row(
            children: [
              for (final v in values)
                Expanded(
                  child: _DrawerTab(
                    label: labelFor(v),
                    selected: selected == v,
                    compact: !_isTon,
                    hidden: hidden,
                    onTap: () => _isTon
                        ? _selectTonVersion(v)
                        : _selectBtcAddressType(v),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 切换 TON 合约版本（原 SegmentedButton 回调逻辑）。
  void _selectTonVersion(int value) {
    if (value == _tonContractVersion) return;
    // 旧地址的表单先落回自己的槽；切换后显示新地址槽位的余额/失败色
    _saveFormDraft();
    _stashHistory(); // 旧 V5/V4 的历史（含已翻页）存进自己的槽
    setState(() {
      _tonContractVersion = value;
      _draft.tonContractVersion = value;
      // V5/V4 是不同账户：旧余额作废，只恢复新地址自己的共享缓存
      // （按 owner 地址分键，不串地址；主题 A，老板 2026-12-16）。
      _tonNativeBalanceNanoton = CoinSheetRuntimeStore.tonNativeBalanceNanoton[
          CoinSheetRuntimeStore.tonNativeBalanceKey(
              widget.account.id, _tonSelectedAddress)];
      // V5/V4 是不同 owner → 不同 jetton wallet，旧地址作废等新查询回填
      _jettonWalletAddress = null;
      final slot = CoinSheetRuntimeStore.get(_feedbackKey);
      _balance = slot?.lastText ?? balancePending;
      _balanceFailed = slot?.lastFailed ?? false;
      // 来源说明与余额同槽恢复（老板 2026-12-19）：切回立即有 Updated at，
      // 不再清空重取导致跳格；新地址没查过则自然为 null、不显示。
      _balanceSource = slot?.lastSource;
      _balanceUpdatedAt = slot?.lastUpdatedAt;
      // 恢复新地址的历史槽（老板 2026-12-19）：切回时不再从头刷新
      _restoreHistory(_selectedAddress);
      _replayFeedback();
    });
    // 立刻回传新地址槽位给列表页（老板 2026-12-18）：标签与余额即时同步，
    // 不等 _refreshBalance 结果。草稿已在 setState 里更新，列表页 rebuild 即读到新版本。
    widget.onDrawerChanged?.call(_balance, failed: _balanceFailed);
    _loadFormDraft();
    unawaited(CoinSheetDraftStore.persistSelector(_storeKey));
    _refreshBalance();
  }

  /// 切换 BTC 地址格式（原 SegmentedButton 回调逻辑）。
  void _selectBtcAddressType(int value) {
    if (value == _btcAddressType) return;
    // 旧地址的表单先落回自己的槽（同 TON 切换）
    _saveFormDraft();
    _stashHistory(); // 旧地址格式的历史（含已翻页）存进自己的槽
    setState(() {
      _btcAddressType = value;
      _draft.btcAddressType = value;
      final slot = CoinSheetRuntimeStore.get(_feedbackKey);
      _balance = slot?.lastText ?? balancePending;
      _balanceFailed = slot?.lastFailed ?? false;
      // 来源说明与余额同槽恢复（同 TON，老板 2026-12-19）
      _balanceSource = slot?.lastSource;
      _balanceUpdatedAt = slot?.lastUpdatedAt;
      // 恢复新地址格式的历史槽（同 TON，老板 2026-12-19）
      _restoreHistory(_selectedAddress);
      _replayFeedback();
    });
    // 立刻回传新地址槽位给列表页（同 TON 切换，老板 2026-12-18）
    widget.onDrawerChanged?.call(_balance, failed: _balanceFailed);
    _loadFormDraft();
    // 余额探测的基准属于上一个地址：换格式后别拿它当变更依据
    _lastBalanceSats = null;
    unawaited(CoinSheetDraftStore.persistSelector(_storeKey));
    _refreshBalance();
  }

  /// 底部「转账」标签点击（老板 2026-12-25）：始终可点。已在转账 tab 时
  /// 与「发送」同功能——条件齐备直接发；条件不足则在各不足条目上立即红字/
  /// 红框报错（空地址/空金额、非法地址/金额、余额或手续费不足）。不在这个
  /// tab 时按原样只切换过去。
  void _onTransferDockTap() {
    if (_isWatchOnly) return;
    if (_sheetTab != 1) {
      _selectSheetTab(1);
      return;
    }
    if (_sendBusy || _sendConfirming) return;
    if (_canSend) {
      _showTransferValidationErrors = false;
      unawaited(_sendTransfer());
    } else {
      _addressInvalidDebounce?.cancel();
      _amountInvalidDebounce?.cancel();
      final address = _toController.text.trim();
      final amount = _amountController.text.trim();
      setState(() {
        _showTransferValidationErrors = true;
        // 点标签时跳过 500ms 防抖，非法输入立即亮红
        if (address.isNotEmpty &&
            !isValidRecipientAddress(address, widget.coin)) {
          _showAddressInvalid = true;
        }
        if (amount.isNotEmpty && !_parsesPositiveAmount()) {
          _showAmountInvalid = true;
        }
      });
    }
  }

  /// 底部主导航切换（原 SegmentedButton 回调逻辑）。
  void _selectSheetTab(int index) {
    if (_isWatchOnly && index == 1) return;
    if (index == _sheetTab) return;
    setState(() {
      _sheetTab = index;
      if (index != 1) _showTransferValidationErrors = false;
    });
    // 内容与胶囊共用一个滚动区：切 tab 回顶，不沿用上一 tab 的位置
    // （老板 2026-12-19）
    if (_sheetScrollCtrl.hasClients) _sheetScrollCtrl.jumpTo(0);
    // 费率呼吸只代表「正在拉费率」：切 tab 时按 loading 状态同步启停
    _syncFeePulse();
    // 切进 history 无条件补刷一次（覆盖「停在别的 tab 时来了 pending 交易」
    // 的盲区）；若已有刷新在飞，全局避让守卫会让这次让位，只刷一次。
    if (index == 2 && (_isBtc || _isEvm || _isTon || _isSolana)) {
      _refreshHistory(force: true);
    }
    // 切进转账标签重新取行情 + UTXO 缓存，档位下才能换算出具体手续费金额
    if (index == 1 && _isBtc) {
      unawaited(_loadBtcFeeRates());
      unawaited(_loadFeeUtxos());
    }
    if (index == 1 && _isEvm) unawaited(_loadEvmFeeRates());
  }

  /// 底部切换标签（2026-12-15 重设计）：独立浮起的导航 dock，选中项实心
  /// 品牌蓝+白字、图标在上文字在下——和顶部浅底胶囊的抽屉标签明显区分。
  Widget _buildBottomTabBar(AppLocalizations l10n) {
    final hidden = widget.hidden;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: hidden ? Colors.white.withValues(alpha: 0.10) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: hidden
                ? Colors.white.withValues(alpha: 0.18)
                : const Color(0xFFDCE7F7),
          ),
          boxShadow: hidden
              ? null
              : [
                  BoxShadow(
                    color: const Color(0xFF1E2A44).withValues(alpha: 0.10),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
        ),
        child: Row(
          children: [
            Expanded(
              child: _BottomDockTab(
                icon: Icons.qr_code,
                label: l10n.assetPageReceive,
                selected: _sheetTab == 0,
                hidden: hidden,
                onTap: () => _selectSheetTab(0),
              ),
            ),
            // 观察账户无签名凭据：不给转账标签，只保留收款与历史
            if (!_isWatchOnly)
              Expanded(
                child: _BottomDockTab(
                  icon: Icons.send,
                  label: l10n.assetPageTransfer,
                  selected: _sheetTab == 1,
                  hidden: hidden,
                  // 广播中把小飞机换成 loading（老板 2026-12-25），与发送钮同拍
                  loading: _sendBusy,
                  onTap: _onTransferDockTap,
                ),
              ),
            Expanded(
              child: _BottomDockTab(
                icon: Icons.receipt_long,
                label: l10n.assetPageHistory,
                selected: _sheetTab == 2,
                hidden: hidden,
                onTap: () => _selectSheetTab(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 当前选中的收款地址：BTC 按格式标签，TON 按合约版本，其余用默认地址
  String get _selectedAddress =>
      _isBtc ? _btcAddress : (_isTon ? _tonSelectedAddress : _address);

  /// 扫码识别地址（老板 2026-12-13）：弹全屏扫码层，识别成功回填地址框。
  /// EVM 二维码可能带 `ethereum:` 前缀/参数，TON 可能是 raw/friendly——
  /// 统一剥掉 scheme 后原样回填，交由转账流程的既有校验兜底。
  Future<void> _scanAddress() async {
    final l10n = AppLocalizations.of(context)!;
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AddressScanDialog(title: l10n.assetPageScanTitle),
    );
    if (code == null || code.isEmpty || !mounted) return;
    // 剥 scheme：`ethereum:0x...` → `0x...`；其余（TON raw/friendly、
    // 纯地址）原样取值
    final value = code.contains(':') && !code.startsWith('0:')
        ? code.substring(code.indexOf(':') + 1)
        : code;
    setState(() => _toController.text = value.trim());
  }

  /// 广播后跟踪 BTC 入链（老板 2026-12-13）：每 30s 轮询一次，查到所在区块
  /// 高度即标完成；上限 30 分钟（BTC 出块 ~10 分钟，留 3 个块的余量）。
  /// 注意 fetchBtcIncludedHeight 返回的是区块高度不是确认数——确认数还得再
  /// 查 tip 高度，为一个进度行多花一次往返不值。
  Future<void> _trackBtcConfirmation(
    String txid, {
    required bool testnet,
    required DateTime round,
    required AppLocalizations l10n,
    required String coinKey,
  }) async {
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(seconds: 30));
      try {
        final currentHeight = await fetchBtcIncludedHeight(
          txid,
          testnet: testnet,
        );
        if (currentHeight != null) {
          // 弹层已被关掉也照发通知（方案 2，老板 2026-12-14）
          SendProgressStore.appendForRound(
            coinKey,
            round,
            busy: false,
            failed: false,
            line: _stamp(l10n.assetPageProgressConfirmed),
            txid: txid,
            explorerUrl:
                'https://mempool.space${testnet ? '/testnet' : ''}/tx/$txid',
            explorerText: txid,
          );
          if (mounted) {
            setState(() {
              _sendProgress = SendProgressStore.get(coinKey)?.text;
              _sendProgressKey = coinKey;
              _txExplorerUrl =
                  'https://mempool.space${testnet ? '/testnet' : ''}/tx/$txid';
              _txExplorerText = txid;
            });
          }
          showTopNoticeOn(
            _rootOverlay!,
            '[${widget.coin.symbol}] ${l10n.assetPageProgressConfirmed}',
          );
          if (mounted) _refreshBalance();
          return;
        }
      } catch (_) {
        // 单次查询失败忽略，下一轮再试
      }
    }
    SendProgressStore.appendForRound(
      coinKey,
      round,
      busy: false,
      failed: true,
      line: _stamp(l10n.assetPageProgressTrackTimeout),
      txid: txid,
      warning: true,
    );
    showTopNoticeOn(
      _rootOverlay!,
      '[${widget.coin.symbol}] ${l10n.assetPageProgressTrackTimeout}',
      warning: true,
    );
  }

  /// 广播后跟踪 EVM 入链确认（老板 2026-12-13，2026-12-13 评审后修正）：
  /// waitForReceipt 只是单次 eth_getTransactionReceipt，**没进块就返回 null**，
  /// 所以轮询必须自己写（原来拿 null 当成功，广播后 1 秒就误报已确认）。
  /// 3s × 40 轮 = 2 分钟上限，超时静默停在「等待确认」；receipt.status ==
  /// false 表示已上链但执行失败（revert），单独报失败不报确认。
  Future<void> _trackEvmConfirmation(
    String hash, {
    required AppLocalizations l10n,
    required DateTime round,
    required String coinKey,
  }) async {
    final client = _client; // 弹层 dispose 后不访问 widget
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final receipt = await client.waitForReceipt(hash);
        if (receipt == null) continue; // 还没进块，下一轮再试
        if (receipt.status == false) {
          SendProgressStore.appendForRound(
            coinKey,
            round,
            busy: false,
            failed: true,
            line: _stamp(l10n.assetPageTxReverted),
            txid: hash,
          );
          if (mounted) {
            setState(() {
              _sendProgress = SendProgressStore.get(coinKey)?.text;
              _sendProgressKey = coinKey;
            });
          }
          showTopNoticeOn(
            _rootOverlay!,
            '[${widget.coin.symbol}] ${l10n.assetPageTxReverted}',
            failed: true,
          );
        } else {
          SendProgressStore.appendForRound(
            coinKey,
            round,
            busy: false,
            failed: false,
            line: _stamp(l10n.assetPageProgressConfirmed),
            txid: hash,
            explorerUrl:
                '${widget.coin.chain == 'sepolia' ? 'https://sepolia.etherscan.io' : 'https://etherscan.io'}/tx/$hash',
            explorerText: hash,
          );
          if (mounted) {
            setState(() {
              _sendProgress = SendProgressStore.get(coinKey)?.text;
              _sendProgressKey = coinKey;
              _txExplorerUrl =
                  '${widget.coin.chain == 'sepolia' ? 'https://sepolia.etherscan.io' : 'https://etherscan.io'}/tx/$hash';
              _txExplorerText = hash;
            });
          }
          showTopNoticeOn(
            _rootOverlay!,
            '[${widget.coin.symbol}] ${l10n.assetPageProgressConfirmed}',
          );
        }
        if (mounted) _refreshBalance();
        return;
      } catch (_) {
        // 单次查询失败忽略，下一轮再试
      }
    }
    SendProgressStore.appendForRound(
      coinKey,
      round,
      busy: false,
      failed: true,
      line: _stamp(l10n.assetPageProgressTrackTimeout),
      txid: hash,
      warning: true,
    );
    showTopNoticeOn(
      _rootOverlay!,
      '[${widget.coin.symbol}] ${l10n.assetPageProgressTrackTimeout}',
      warning: true,
    );
  }

  /// 广播后跟踪 Solana 确认：轮询 getSignatureStatuses（2s × 20 次）。
  /// 弹层关掉后仍继续，终态走根 Overlay 通知。
  Future<void> _trackSolanaConfirmation(
    String hash, {
    required AppLocalizations l10n,
    required DateTime round,
    required String coinKey,
  }) async {
    final client = SolanaRpcClient(
      urls: solanaRpcUrls(widget.coin.chain),
    );
    try {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        // 单轮查询失败忽略、下一轮再试（与 _trackEvmConfirmation 同款口径）：
        // 公共端点限流/抖动很常见，一次异常不应中断整轮跟踪（评审 2026-12-26）
        SolanaSignatureStatus? status;
        try {
          status = await client.getSignatureStatus(hash);
        } catch (_) {
          continue;
        }
        if (status == null) continue;
        final failed = status.err != null;
        final done = failed || status.confirmed;
        if (!done) continue;
        SendProgressStore.appendForRound(
          coinKey,
          round,
          busy: false,
          failed: failed,
          line: _stamp(
            failed ? l10n.assetPageTxReverted : l10n.assetPageProgressConfirmed,
          ),
          txid: hash,
          explorerUrl: explorerTxUrl(widget.coin.chain, hash),
          explorerText: hash,
        );
        if (mounted) {
          setState(() {
            _sendProgress = SendProgressStore.get(coinKey)?.text;
            _sendProgressKey = coinKey;
          });
          _refreshBalance();
        }
        showTopNoticeOn(
          _rootOverlay!,
          '[${widget.coin.symbol}] ${failed ? l10n.assetPageTxReverted : l10n.assetPageProgressConfirmed}',
          failed: failed,
        );
        return;
      }
      SendProgressStore.appendForRound(
        coinKey,
        round,
        busy: false,
        failed: true,
        line: _stamp(l10n.assetPageProgressTrackTimeout),
        txid: hash,
        warning: true,
      );
      showTopNoticeOn(
        _rootOverlay!,
        '[${widget.coin.symbol}] ${l10n.assetPageProgressTrackTimeout}',
        warning: true,
      );
    } finally {
      client.dispose();
    }
  }

  /// 广播后跟踪 TON 入链确认（老板 2026-12-13，评审后修正）：轮询**发出交易的
  /// 那个钱包地址**的 seqno，比广播前大才算真的上链。
  ///
  /// 原来查「该地址最新一笔交易」，钱包只要有任何历史交易，广播后第一轮就
  /// 命中 → 旧交易被当成本次转账的确认（对常用钱包 100% 误报）。
  /// 3s × 40 轮 = 2 分钟（toncenter 免费档 1 rps，轮询很省）；超时停在
  /// 「等待确认」，不打扰用户。
  Future<void> _trackTonConfirmation({
    required bool testnet,
    required String address,
    required int seqnoBefore,
    required DateTime round,
    required AppLocalizations l10n,
    required String coinKey,
  }) async {
    // sendBoc 拿不到哈希：seqnoBefore 充当本笔交易的写回校验标识
    final myTxid = 'ton-$seqnoBefore';
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final seqno = await fetchTonSeqno(address, testnet: testnet);
        if (seqno > seqnoBefore) {
          // 链接指向本次转账交易本身（老板 2026-12-14）：seqno 前进后拉
          // 钱包最新一笔交易的哈希；拿不到（端点抖动等）回退地址页。
          String txHash = '';
          try {
            txHash = await fetchTonLastTxHash(address, testnet: testnet);
          } catch (_) {}

          // seqno 前进只说明外部消息被节点接受，不代表链上执行成功：jetton
          // 内部 709、bounce 之类失败照样会推进 seqno。这里校验整条消息链
          // 的 aborted / exit_code / bounced（老板 2026-12-16）。
          ({bool failed, bool verified})? outcome;
          if (txHash.isNotEmpty) {
            // jetton 的下游交易（jetton wallet 执行 / 709 / bounce）可能晚
            // 几秒才被 v3 indexer 收录：trace 未完整时只有外层钱包成功，
            // 直接报「已确认」会与 tonviewer 的 Failed 相反。合约币轮询补查
            // 到 trace 完整或明确失败（最多 5 次 × 3s）；首查 verified 也不
            // 当定论，须连续两次 verified 才确认，复查拿不到完整结果一律降级
            // 「未核实」，绝不报成功（老板 2026-12-24/25）。
            final attempts = _isToken ? 5 : 1;
            var verifiedStreak = 0;
            for (var attempt = 0; attempt < attempts; attempt++) {
              if (attempt > 0) {
                await Future<void>.delayed(const Duration(seconds: 3));
              }
              // 网络抖动/解析异常返回 null：不拿先前的乐观结果冒充「已确认」
              final next = await fetchTonTraceOutcome(txHash, testnet: testnet);
              if (next == null) {
                outcome = (failed: false, verified: false);
                break;
              }
              outcome = next;
              if (outcome.failed) break;
              if (outcome.verified) {
                verifiedStreak++;
                if (!_isToken || verifiedStreak >= 2) break;
              } else {
                verifiedStreak = 0;
              }
            }
          }
          final executionFailed = outcome?.failed ?? false;
          final verified = outcome?.verified ?? false;
          final statusLine = executionFailed
              ? l10n.assetPageProgressTonExecutionFailed
              : (outcome == null || !verified)
              ? l10n.assetPageProgressTonUnverified
              : l10n.assetPageProgressConfirmed;

          final txLink = txHash.isEmpty
              ? 'https://${testnet ? 'testnet.' : ''}tonviewer.com/$address'
              : 'https://${testnet ? 'testnet.' : ''}tonviewer.com/transaction/$txHash';
          // 弹层已被关掉也照发通知（方案 2，老板 2026-12-14）
          SendProgressStore.appendForRound(
            coinKey,
            round,
            busy: false,
            failed: executionFailed,
            line: _stamp(statusLine),
            txid: myTxid,
            explorerUrl: txLink,
            explorerText: txHash.isEmpty ? address : txHash,
          );
          if (mounted) {
            setState(() {
              _sendProgress = SendProgressStore.get(coinKey)?.text;
              _sendProgressKey = coinKey;
              _txExplorerUrl = txLink;
              _txExplorerText = txHash.isEmpty ? address : txHash;
            });
          }
          // 通知条颜色与发送按钮下反馈行一致（老板 2026-12-19）：执行失败红、
          // 未验证橙、确认成功蓝灰。之前漏传导致失败仍显示默认蓝灰。
          showTopNoticeOn(
            _rootOverlay!,
            '[${widget.coin.symbol}] $statusLine',
            failed: executionFailed,
            warning: !executionFailed && (outcome == null || !verified),
          );
          if (mounted) _refreshBalance();
          return;
        }
      } catch (_) {
        // 单次查询失败忽略，下一轮再试
      }
    }
    SendProgressStore.appendForRound(
      coinKey,
      round,
      busy: false,
      failed: true,
      line: _stamp(l10n.assetPageProgressTrackTimeout),
      txid: myTxid,
      warning: true,
    );
    showTopNoticeOn(
      _rootOverlay!,
      '[${widget.coin.symbol}] ${l10n.assetPageProgressTrackTimeout}',
      warning: true,
    );
  }

  /// 拉一次 BTC 三档费率，供档位选择器显示 sat/vB（2026-12-13 框架）。
  /// 取不到就保持 null：选择器只显示档位名，转账时用兜底档，不打扰用户。
  Future<void> _loadBtcFeeRates() async {
    if (_feeRatesLoading) return;
    _beginFeeRatesLoad();
    try {
      final quote = await fetchBtcFeeRates(testnet: _isBtcTestnet);
      if (!mounted) return;
      if (quote == null) {
        if (_btcFeeRates != null) setState(() => _btcFeeRatesStale = true);
        return;
      }
      setState(() {
        _btcFeeRates = quote.rates;
        _btcFeeSource = quote.source;
        _btcFeeUpdatedAt = DateTime.now();
        _btcFeeRatesStale = false;
      });
    } catch (_) {
      // 余额同款语义：失败保留旧数值、只翻红；没旧数值就继续兜底
      if (mounted && _btcFeeRates != null) {
        setState(() => _btcFeeRatesStale = true);
      }
    } finally {
      _endFeeRatesLoad();
    }
  }

  /// 拉一次 EVM gas price 并派生三档（慢 0.9x / 标准节点价 / 快 1.25x）。
  /// 取不到保持 null：UI 用兜底档显示 ≈，发送时传 null 让节点现查。
  Future<void> _loadEvmFeeRates() async {
    if (_feeRatesLoading) return;
    _beginFeeRatesLoad();
    try {
      final quote = await fetchEvmFeeRates(_client);
      if (!mounted) return;
      if (quote == null) {
        if (_evmFeeRates != null) setState(() => _evmFeeRatesStale = true);
        return;
      }
      setState(() {
        _evmFeeRates = quote.rates;
        _evmFeeSource = quote.source;
        _evmFeeUpdatedAt = DateTime.now();
        _evmFeeRatesStale = false;
      });
    } catch (_) {
      if (mounted && _evmFeeRates != null) {
        setState(() => _evmFeeRatesStale = true);
      }
    } finally {
      _endFeeRatesLoad();
    }
  }

  /// TON 押金显示：量化到 0.01，去尾零（0.10 -> 0.1）。
  String _formatTonDeposit(double value) {
    final text = value.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// 费率抓取时间 HH:MM:SS（本地时间，24 小时制）。
  String _formatFeeClock(DateTime? time) {
    final value = time ?? DateTime.now();
    String part(int n) => n.toString().padLeft(2, '0');
    return '${part(value.hour)}:${part(value.minute)}:${part(value.second)}';
  }

  /// BTC 费率显示：最多 2 位小数、去尾零（2.0 -> 2，0.10 -> 0.1）。
  /// 滑块量化到 0.1，这里同时兼容草稿里手工填过的更细数值。
  String _formatBtcFeeRate(double rate) {
    final text = rate.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// gwei 显示：最多 2 位小数、去尾零（12.00 -> 12，0.10 -> 0.1）。
  String _formatGwei(double g) {
    final s = g.toStringAsFixed(2);
    if (!s.contains('.')) return s;
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// EVM 当前选中的 gas price（wei）：自定义档直接用自定义值；其它档在
  /// 行情没取到时返回 null（交给 sendTransfer 现查节点价，避免用兜底价低估）。
  BigInt? get _selectedEvmGasPriceWei {
    if (_feeTier == FeeTier.custom) {
      final gwei = _customEvmFeeGwei;
      return gwei != null && gwei > 0 ? evmGweiToWei(gwei) : null;
    }
    final rates = _evmFeeRates;
    if (rates == null) return null;
    return rates.rateFor(_feeTier);
  }

  /// EVM 估算手续费（wei）：gas 数优先用 eth_estimateGas 实测值（原生/代币
  /// 都估，老板 2026-12-19），未估到时回退常量口径：原生 21000 / ERC-20 65000。
  int get _evmGasUnits {
    if (_evmEstimatedGas != null) return _evmEstimatedGas!;
    return _isToken
        ? kEvmTokenTransferGasUnitsEstimate
        : kEvmNativeTransferGasUnits;
  }

  /// 对当前「收款地址|金额」做一次 gas 预估（原生与 ERC-20 代币都估）。
  /// 结果写入 [_evmEstimatedGas] 供费轴展示与发送共用。地址非法/估算失败
  /// 都静默放弃——展示回退常量口径，不因预估打断输入。
  /// 清空当前 gas 估算，回退常量口径（老板 2026-12-19 审查 P2）：输入变了
  /// 但没估到（半成品/非法地址/网络失败）时必须清掉上一次的旧估算值——
  /// 否则费轴与发送会沿用旧地址/旧金额的 gas，展示与执行都不准。
  void _clearEvmGasEstimate() {
    if (_evmEstimatedGas == null && _evmEstimatedGasKey == null) return;
    _evmEstimatedGas = null;
    _evmEstimatedGasKey = null;
    if (mounted) setState(() {});
  }

  Future<void> _estimateEvmGasForFee() async {
    final to = _toController.text.trim();
    final amountText = _amountController.text.trim();
    // 半成品输入（"1..3" 等）_parseAmount 会抛 FormatException——预估是
    // 锦上添花，解析不出就静默放弃，绝不能打断输入（老板 2026-12-19）。
    // 但必须清掉旧估算：当前输入没有有效估算值时不能沿用上一次的旧值。
    final BigInt amountWei;
    try {
      amountWei = _parseAmount(amountText, widget.coin.decimals);
    } catch (_) {
      _clearEvmGasEstimate();
      return;
    }
    if (to.isEmpty || amountWei <= BigInt.zero) {
      _clearEvmGasEstimate();
      return;
    }
    final key = '$to|$amountText';
    if (key == _evmEstimatedGasKey && _evmEstimatedGas != null) {
      return; // 同一输入已估到，不重复估
    }
    _evmEstimatedGasKey = key;
    try {
      // 原生与代币都真估：代币走合约 transfer 预演（不同合约 gas 有差异，
      /// 65000 只是粗略常量——统一给用户最准的数，老板 2026-12-19）。
      // 估算不传 gasPrice（审查 P3）：带 gasPrice 时节点会校验余额是否够
      // gas*price，低余额用户预演失败→回退常量，恰好破坏真预估的目的。
      final estimated = _isToken
          ? await _client.estimateTokenTransferGas(
              fromHex: _evmWallet.address.with0x,
              contractHex: widget.coin.contractAddress!,
              toHex: to,
              amount: amountWei,
            )
          : await _client.estimateTransferGas(
              fromHex: _evmWallet.address.with0x,
              toHex: to,
              amountWei: amountWei,
            );
      // 估算期间输入可能又变了：只收仍匹配当前输入的结果
      if (_evmEstimatedGasKey != key) return;
      if (mounted) {
        setState(() => _evmEstimatedGas = estimated.toInt());
      }
    } catch (_) {
      // 估算失败（端点不支持/地址异常）：清掉旧值、真正回退常量口径。
      // 清空 key 允许下次同一输入重试（网络抖动恢复后能估到）。
      if (_evmEstimatedGasKey == key) _clearEvmGasEstimate();
    }
  }

  BigInt? _estimatedEvmFeeWei(double gwei) {
    if (gwei <= 0) return null;
    return evmGweiToWei(gwei) * BigInt.from(_evmGasUnits);
  }

  /// 通用手续费费率轴（2026-12-15 从 BTC 专用抽出）：固定三档 + 自定义合一。
  /// 对数刻度（minRate..快档×2），固定档可点/吸附，拖到非档位即自定义档。
  Widget _buildFeeAxis({
    required AppLocalizations l10n,
    required double slowRate,
    required double normalRate,
    required double fastRate,
    required double currentRate,
    required double minRate,
    required String Function(double) formatMark,
    required double Function(double) quantizeRate,
    required String feeText,
    required ValueChanged<double> onCustomRate,
    required ValueChanged<FeeTier> onTierSelected,
    // 兜底/过期时档位标注染红（而非选中蓝）；EVM 不传保持原样。
    bool approximate = false,
    String? fallbackNote,
    String? sourceNote,
    // TON 押金轴：固定上限、自定义档名（低/标准/高）与中性底部备注；
    // BTC/EVM 不传，保持原有快档×2 上限与慢/标准/快档名。
    double? maxRate,
    List<String>? tierLabels,
    String? infoNote,
    // 合约代币本币余额不够付手续费时的红字（老板 2026-12-23）：
    // 放在手续费计算公式上方、手续费卡片内。
    String? insufficientNote,
    // 点转账标签但条件不足（如手续费不足）时整框描边标红（老板 2026-12-25）
    bool error = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final customRate = _feeTier == FeeTier.custom ? currentRate : 0.0;
    // 轴下限就是链规定的起点（BTC 0.1 sat/vB / EVM baseFee+0.01），不再
    // 用 slowRate*0.9 往下探——那会把 EVM 起点压到 base fee 以下。用户
    // 拖出更低自定义费率时再把下限让给它（避免被静默改写）。
    var axisMin = minRate;
    if (customRate > 0 && customRate < axisMin) axisMin = customRate;
    final axisMax = math.max(
      math.max(maxRate ?? fastRate * 2, customRate),
      axisMin * 2,
    );

    // 分段映射：三档固定档锚定在 1/6、1/2、5/6（与下方三列等宽标注
    // 中心一一对齐），档间用对数插值；两端分别延伸到轴下限/上限。
    const slowPos = 1 / 6;
    const normalPos = 0.5;
    const fastPos = 5 / 6;

    double logInterp(double a, double b, double f) {
      if (b <= a || f <= 0) return a;
      if (f >= 1) return b;
      return a * math.pow(b / a, f);
    }

    double invLog(double a, double b, double rate) {
      if (b <= a) return 1.0;
      if (rate <= a) return 0.0;
      if (rate >= b) return 1.0;
      return math.log(rate / a) / math.log(b / a);
    }

    double rateForT(double t) {
      final x = t.clamp(0.0, 1.0);
      double raw;
      if (x <= slowPos) {
        raw = logInterp(axisMin, slowRate, x / slowPos);
      } else if (x <= normalPos) {
        raw = logInterp(
          slowRate,
          normalRate,
          (x - slowPos) / (normalPos - slowPos),
        );
      } else if (x <= fastPos) {
        raw = logInterp(
          normalRate,
          fastRate,
          (x - normalPos) / (fastPos - normalPos),
        );
      } else {
        raw = logInterp(fastRate, axisMax, (x - fastPos) / (1 - fastPos));
      }
      final q = quantizeRate(raw);
      return q < axisMin ? axisMin : q;
    }

    double tForRate(double rate) {
      final r = rate.clamp(axisMin, axisMax);
      // 相邻两档费率相等时，相等的那段区间在 t 上宽度为零，不会被命中；
      // 不能加 `slowRate < normalRate` 之类的守卫——那会让 slow==standard
      // 时相同费率落到 standard 锚点（点左段就跳到标准）。invLog 在 a==b
      // 时返回 1，本身是安全的。
      if (r <= slowRate) {
        return invLog(axisMin, slowRate, r) * slowPos;
      }
      if (r <= normalRate) {
        return slowPos +
            invLog(slowRate, normalRate, r) * (normalPos - slowPos);
      }
      if (r <= fastRate) {
        return normalPos +
            invLog(normalRate, fastRate, r) * (fastPos - normalPos);
      }
      return fastPos + invLog(fastRate, axisMax, r) * (1 - fastPos);
    }

    double rateForTier(FeeTier tier) => switch (tier) {
      FeeTier.slow => slowRate,
      FeeTier.normal => normalRate,
      FeeTier.fast => fastRate,
      FeeTier.custom => currentRate,
    };

    // 固定档锚定位置（与下方三列标注中心一致）；选中固定档时滑块直接停
    // 在该锚点，不受两档费率相等/接近时反算误差影响。
    double tierPos(FeeTier tier) => switch (tier) {
      FeeTier.slow => slowPos,
      FeeTier.normal => normalPos,
      FeeTier.fast => fastPos,
      FeeTier.custom => tForRate(currentRate),
    };

    final double sliderValue = _feeTier == FeeTier.custom
        ? tForRate(currentRate).clamp(0.0, 1.0)
        : tierPos(_feeTier);

    void onAxisChanged(double t) {
      final rate = rateForT(t);
      // 吸附：轴位置接近固定档锚点就吸附成该档（取最近的档，行情两档
      // 几乎相等时不会总是吸到后面更贵的档）
      FeeTier? hit;
      double bestDist = 0.05;
      for (final tier in const [FeeTier.slow, FeeTier.normal, FeeTier.fast]) {
        final dist = (t - tierPos(tier)).abs();
        if (dist < bestDist) {
          bestDist = dist;
          hit = tier;
        }
      }
      if (hit != null) {
        onTierSelected(hit);
      } else {
        onCustomRate(rate);
      }
    }

    // 数值、滚轴、档位标注全部收进「手续费」边框内
    return InputDecorator(
      decoration: _markFieldError(
        InputDecoration(
          label: Text(
            l10n.coinSheetFeeLabel,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 6),
        ),
        error,
        colors,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (insufficientNote != null) ...[
            Center(
              child: Text(
                insufficientNote,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Center(
            child: Text(
              feeText,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          // 滑块与三列标注共用同一水平内边距、同一宽度：滑块 padding 设 0
          // 后轨道铺满整宽，档位锚定在 1/6、1/2、5/6，与三列等宽标注中心
          // 精确对齐（2026-12-15 修标注和圆点对不上的问题）。
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              children: [
                Slider(
                  padding: EdgeInsets.zero,
                  value: sliderValue,
                  onChanged: onAxisChanged,
                ),
                // 三档固定标注等宽横排，不再按轴坐标绝对定位（EVM 三档
                // 费率 0.9x/1x/1.25x 太近会叠在一起）；选中/呼吸语义不变。
                AnimatedBuilder(
                  animation: _feePulse,
                  builder: (context, _) {
                    Widget mark(FeeTier tier, String name) {
                      final selected = _feeTier == tier;
                      final opacity = _feeRatesLoading
                          ? 0.45 + 0.55 * _feePulse.value
                          : (selected ? 1.0 : 0.55);
                      return Expanded(
                        child: Opacity(
                          opacity: opacity,
                          child: InkWell(
                            onTap: () => onTierSelected(tier),
                            mouseCursor: SystemMouseCursors.click,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              // 档位名在上、费率数字在下（如「标准」/「2」）
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    name,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.15,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.normal,
                                      color: approximate
                                          ? colors.error
                                          : (selected
                                                ? const Color(0xFF2271F7)
                                                : colors.onSurfaceVariant),
                                    ),
                                  ),
                                  Text(
                                    formatMark(rateForTier(tier)),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10,
                                      height: 1.15,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: approximate
                                          ? colors.error
                                          : (selected
                                                ? const Color(0xFF2271F7)
                                                : colors.onSurfaceVariant),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    final labels =
                        tierLabels ??
                        [
                          l10n.feeTierSlow,
                          l10n.feeTierNormal,
                          l10n.feeTierFast,
                        ];

                    return Row(
                      children: [
                        mark(FeeTier.slow, labels[0]),
                        mark(FeeTier.normal, labels[1]),
                        mark(FeeTier.fast, labels[2]),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          // 兜底行情不是实时的：在轴线标签下方、边框内补一行小字提醒；
          // 取到行情时改为显示本次所用 API 路径。始终原色不翻红（老板
          // 2026-12-19：与余额注解同口径——失败/过期已由档位标注染红表达，
          // 这行只是注解，不抢目光）。
          if (fallbackNote != null || sourceNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                fallbackNote ?? sourceNote!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant),
              ),
            ),
          // 中性底部备注（TON 押金说明）：没有行情成功/失败语义，常显灰字
          if (infoNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                infoNote,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  /// BTC 费率轴（sat/vB）。
  Widget _buildBtcFeeTierSelector(AppLocalizations l10n) {
    final rates =
        _btcFeeRates ??
        BtcFeeRates.fallback(testnet: isTestnetChain(widget.coin.chain));
    // 兜底：红色 + ≈；曾连上但最近刷新失败：保留旧数值，只翻红（不加 ≈）
    final isFallback = _btcFeeRates == null;
    final isStale = _btcFeeRatesStale;
    final prefix = isFallback ? '≈' : '';
    final double current = _feeTier == FeeTier.custom
        ? (_customFeeRate ?? rates.normal)
        : rates.rateFor(_feeTier).toDouble();
    // 手续费金额始终展示：表单填齐时是「实际会付多少」；没填完/UTXO
    // 缓存失败时仍走同一套模拟真实转账的体积模型（不写死 vB），老板
    // 2026-12-16：把它看得见的金额算出来。
    final feeDetail = _btcFeeDetailFor(current);
    final rateText = _formatBtcFeeRate(current);
    final feeText = feeDetail == null
        ? '$prefix$rateText sat/vB'
        // 正常情况 fee = ceil(rate × vsize)，显示等式；dust 并入时实际
        // 手续费会大于乘积，改用 ≈ 免得给出错误的等式（老板 2026-12-16）
        : '$prefix$rateText sat/vB * ${feeDetail.vsize} vB '
              '${feeDetail.fee == (feeDetail.vsize * current).ceil() ? '=' : '≈'} '
              '${feeDetail.fee} sat';
    return _buildFeeAxis(
      l10n: l10n,
      slowRate: rates.slow,
      normalRate: rates.normal,
      fastRate: rates.fast,
      currentRate: current.toDouble(),
      // 起点放到最低中继费 0.1 sat/vB（老板 2026-12-15）：区间尽量宽，
      // 自由度留给用户；费率按 0.1 步进量化，再交给选币逻辑向上取整到 sat。
      minRate: btcMinFeeRate,
      approximate: isFallback || isStale,
      fallbackNote: isFallback ? l10n.coinSheetFeeFallbackNote : null,
      sourceNote: isFallback || _btcFeeSource == null
          ? null
          // 成功能力刷新时明示抓取时间与来源（老板 2026-12-16）
          : '${l10n.coinSheetFeeUpdatedAt(_formatFeeClock(_btcFeeUpdatedAt))}\n'
                '${_btcFeeSource!}',
      formatMark: (v) => '${isFallback ? '≈' : ''}${_formatBtcFeeRate(v)}',
      quantizeRate: (v) {
        final q = (v * 10).round() / 10;
        return q < btcMinFeeRate ? btcMinFeeRate : q;
      },
      feeText: feeText,
      error: _showTransferValidationErrors &&
          (_feeExceedsNativeBalance || !_customFeeValid),
      onCustomRate: (rate) => setState(() {
        _feeTier = FeeTier.custom;
        _customFeeCtrl.text = _formatBtcFeeRate(rate);
      }),
      onTierSelected: (tier) => setState(() => _feeTier = tier),
    );
  }

  /// EVM 费率轴（gwei）：三档由节点 gasPrice 派生，自定义档按 gwei 拖动。
  Widget _buildEvmFeeTierSelector(AppLocalizations l10n) {
    final rates = _evmFeeRates ?? EvmFeeRates.fallback();
    final isFallback = _evmFeeRates == null;
    final isStale = _evmFeeRatesStale;
    final prefix = isFallback ? '≈' : '';
    final slow = evmWeiToGwei(rates.slowWei);
    final normal = evmWeiToGwei(rates.normalWei);
    final fast = evmWeiToGwei(rates.fastWei);
    final current = _feeTier == FeeTier.custom
        ? (_customEvmFeeGwei ?? normal)
        : evmWeiToGwei(rates.rateFor(_feeTier));
    final feeWei = _estimatedEvmFeeWei(current);
    // 与 BTC 同款展示计算式：费率 × gas 数 = 手续费（wei 是整数，无需取整）
    final feeText = feeWei == null
        ? '$prefix${_formatGwei(current)} gwei'
        // 总额也用 gwei：像 210 gwei 比 0.00000021 ETH 好读得多
        : '$prefix${_formatGwei(current)} gwei * $_evmGasUnits gas = '
              '${_formatGwei(evmWeiToGwei(feeWei))} gwei';
    return _buildFeeAxis(
      l10n: l10n,
      slowRate: slow,
      normalRate: normal,
      fastRate: fast,
      currentRate: current,
      minRate: evmAxisMinGwei(rates),
      approximate: isFallback || isStale,
      fallbackNote: isFallback ? l10n.coinSheetFeeFallbackNote : null,
      sourceNote: isFallback || _evmFeeSource == null
          ? null
          : '${l10n.coinSheetFeeUpdatedAt(_formatFeeClock(_evmFeeUpdatedAt))}\n'
                '${_evmFeeSource!}',
      formatMark: (v) => '${_formatGwei(v)} gwei',
      quantizeRate: (v) {
        final q = (v * 100).round() / 100;
        return q < _evmCustomFeeMinGwei ? _evmCustomFeeMinGwei : q;
      },
      feeText: feeText,
      insufficientNote: _feeExceedsNativeBalance
          ? l10n.transferFeeInsufficient(
              nativeFeeSymbolForChain(widget.coin.chain),
            )
          : null,
      error: _showTransferValidationErrors &&
          (_feeExceedsNativeBalance || !_customFeeValid),
      onCustomRate: (rate) => setState(() {
        _feeTier = FeeTier.custom;
        _customFeeCtrl.text = _formatGwei(rate);
      }),
      onTierSelected: (tier) => setState(() => _feeTier = tier),
    );
  }

  /// Solana 手续费：基础费每签名固定 5000 lamports（0.000005 SOL），
  /// SPL 收款方若无 ATA 会由发送方垫付一次性可退押金；无需费轴。
  Widget _buildSolanaFeeBox(AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    final symbol = nativeFeeSymbolForChain(widget.coin.chain);
    final insufficient = _showTransferValidationErrors && _feeExceedsNativeBalance;
    return InputDecorator(
      decoration: InputDecoration(
        label: Text(
          l10n.coinSheetFeeLabel,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
        error: insufficient
            ? Text(l10n.transferFeeInsufficient(symbol))
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Text(
              '≈ ${lamportsToSolString(solanaBaseFeeLamports)} $symbol',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.coinSheetSolanaFeeHint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// TON 手续费：原生币协议固定 gas、只读；jetton 押金可调（老板 2026-12-16）。
  Widget _buildTonFeeBox(AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    final isJetton = widget.coin.contractAddress != null;
    // 手续费付的是链原生币（官方新名 GRAM，2026-06 更名），不是转账的代币；
    // 与历史手续费标签同口径，统一从 builtinCoins 派生。
    final symbol = nativeFeeSymbolForChain(widget.coin.chain);
    if (!isJetton) {
      return InputDecorator(
        decoration: InputDecoration(
          label: Text(
            l10n.coinSheetFeeLabel,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Text(
                '≈ 0.0005 $symbol',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.coinSheetTonFeeFixedHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    // jetton：押金轴 0.01..0.5 TON，三档 0.03/0.05/0.2（低/标准/高），
    // 默认标准档 0.05；拖到非档位即自定义。底部常显「未用退回」说明。
    final deposit = _currentTonJettonDeposit;
    final depositText = _formatTonDeposit(deposit);
    return _buildFeeAxis(
      l10n: l10n,
      slowRate: tonJettonDepositLow,
      normalRate: tonJettonDepositNormal,
      fastRate: tonJettonDepositHigh,
      currentRate: deposit,
      minRate: tonJettonDepositMin,
      maxRate: tonJettonDepositMax,
      tierLabels: [l10n.feeTierLow, l10n.feeTierNormal, l10n.feeTierHigh],
      formatMark: _formatTonDeposit,
      quantizeRate: (value) {
        final q = (value * 100).round() / 100;
        if (q < tonJettonDepositMin) return tonJettonDepositMin;
        if (q > tonJettonDepositMax) return tonJettonDepositMax;
        return q;
      },
      // 与原生 TON 的 ≈0.0005 同款：押金是预扣估值，带约等号（老板 2026-12-16）
      feeText: '≈ $depositText $symbol',
      insufficientNote: _feeExceedsNativeBalance
          ? l10n.transferFeeInsufficient(symbol)
          : null,
      error: _showTransferValidationErrors &&
          (_feeExceedsNativeBalance || !_customFeeValid),
      infoNote: l10n.coinSheetTonJettonFeeHint,
      onCustomRate: (rate) => setState(() {
        _feeTier = FeeTier.custom;
        _customFeeCtrl.text = _formatTonDeposit(rate);
      }),
      onTierSelected: (tier) => setState(() => _feeTier = tier),
    );
  }

  /// 交易历史 tab（老板 2026-12-15，BTC 先行）：按当前地址展示交易列表，
  /// 每笔两行——From/To 对方地址 + 净变动金额；时间/待确认 + 手续费。点行
  /// 跳区块链浏览器。刷新策略：无定时轮询，余额 tick 探测到余额变化 /
  /// 发送广播 / 标签切入时数据过期才静默重拉，旧数据先显示（呼吸提示）。
  Widget _buildBtcHistoryTab(ColorScheme colors) {
    final l10n = AppLocalizations.of(context)!;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final addr = _selectedAddress;
    // 首次进入 / 地址切换 / 已标记过期：补拉一次（post-frame，避免 build
    // 期间 setState）。_refreshHistory 内部有过期判断与防重入。
    // _historyFailed 时不自动重拉：断网失败后停在错误态，避免「地址未认领」
    // 或 stale 导致每次 build 都 post-frame 重拉→失败→rebuild 的无限晃动循环。
    // 用户点错误态/三点 retry 或切 tab（stale）才会重拉。
    if ((_historyTxsAddress != addr || _historyStale) &&
        !_historyRefreshing &&
        !_historyFailed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshHistory();
      });
    }
    final loading = _historyTxsAddress != addr && _historyRefreshing;
    return Padding(
      // 与其他 tab 同款水平/底部留白（2026-12-15 审查：2e42582 重写时漏掉
      // 了这层，列表会贴着弹层左右边、最后一行贴住底部标签条）
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 内容区块标题（老板 2026-12-15）：与其他两个 tab 同款 22px 品牌
          // 深蓝居中；加载/失败/空态三种情况下都保留，别让历史 tab 一进来
          // 就只剩列表而没有标题。
          Text(
            l10n.assetPageHistory,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E2A44),
            ),
          ),
          // 当前地址已移入顶部余额大胶囊底部（老板 2026-12-18），这里只留标题。
          // 刷新指示三点（老板 2026-12-17）：标题下、气泡上方，与余额
          // 首次刷新同款呼吸——正在刷则呼吸，最近失败翻红、成功回品牌蓝。
          _buildHistoryRefreshDots(colors),
          const SizedBox(height: 8),
          if (loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_historyFailed)
            InkWell(
              onTap: () => setState(() {
                _historyStale = true;
                _historyFailed = false;
              }),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.coinSheetHistoryFailed,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            )
          else ...[
            // 注意不能用 Expanded + 内层滚动（老板 2026-12-15 实测）：本 tab
            // 在弹层共用的外层滚动视图里，垂直方向无界，Expanded 直接报
            // unbounded 渲染错误；滚动交给外层，这里自然收缩即可。
            // 列表呼吸已移除（老板 2026-12-17）：刷新反馈改由标题下的三点
            // 图标承担，列表保持静止，避免逐帧重建与 mouse_tracker 断言。
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 没有交易（新地址/刚清空）：给一句空态，别留一片白板
                if (_historyTxs != null && _historyTxs!.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.coinSheetHistoryEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                // 「加载空缺」（老板 2026-12-19 审查 P3）：补齐拉满上限仍未
                // 接上旧列表，中间有交易没显示。给一个按钮从断点继续拉，
                // 像「加载更多」一样，不用误导性的「可下拉刷新」文案。
                if (_historyHasGap)
                  Align(
                    alignment: Alignment.center,
                    child: _historyGapLoading
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : TextButton(
                            onPressed: _loadGap,
                            child: Text(zh ? '加载空缺' : 'Load missing'),
                          ),
                  ),
                // 聊天式左右气泡（老板 2026-12-17 精修）：详见
                // _buildHistoryBubble——头像 / 金额+胶囊 / 地址 / txid 四层。
                // 本 tab 外层有 24px 水平留白，这里把整行往外推 20px，让头像
                // 距弹层外侧边留 4px（与头像-气泡间距一致，不全贴死，老板
                // 2026-12-17「贴边=贴弹层外侧边，两侧间距 4」）。
                for (final tx in _historyTxs ?? const <AddressTx>[])
                  Transform.translate(
                    offset: Offset(tx.isSent ? 20 : -20, 0),
                    child: _buildHistoryBubble(tx, colors, l10n),
                  ),
                // 「加载更多」：还有确认历史没拉完时出，按游标续一页
                if (_historyNextCursor != null)
                  Align(
                    alignment: Alignment.center,
                    // 刷新中（含断档补齐）也转圈，避免与 _refreshHistory 并发写列表
                    child: (_historyLoadingMore || _historyRefreshing)
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : TextButton(
                            onPressed: _loadMoreHistory,
                            child: Text(l10n.coinSheetHistoryLoadMore),
                          ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 历史刷新指示三点（老板 2026-12-17）：标题/地址下方、气泡上方。用与余额
  /// 同款的普通三点文字 [balancePending]（不再是小图标），字号贴近「历史交易」
  /// 标题以更显眼。点按强制刷新（走全局避让：正在刷则让位）。
  /// 正在刷时品牌蓝深↔浅呼吸；最近失败翻红、成功回品牌蓝。
  /// 呼吸用 TweenAnimationBuilder + [_historyBreathCycle] 驱动（同 [_breathCycle]
  /// 的做法：onEnd 时 ++ 让 tween.end 变化才重播，否则定格）。
  Widget _buildHistoryRefreshDots(ColorScheme colors) {
    const brandBlue = Color(0xFF2271F7);
    return Center(
      child: GestureDetector(
        // 点按强制刷一次；已在刷时 _refreshHistory 顶部守卫会让位（全局避让）
        onTap: () => _refreshHistory(force: true),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Padding(
            // 加大命中区，点三点好按
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_historyRefreshing),
              tween: Tween(
                begin: _historyBreathCycle.isEven ? 0.0 : 1.0,
                end: _historyBreathCycle.isEven ? 1.0 : 2.0,
              ),
              duration: const Duration(milliseconds: 900),
              onEnd: () {
                if (_historyRefreshing && mounted) {
                  setState(() => _historyBreathCycle++);
                }
              },
              builder: (context, t, _) {
                final breath = 0.5 - 0.5 * math.cos(t * 2 * math.pi);
                final base = _historyRefreshFailed ? Colors.red : brandBlue;
                final color = _historyRefreshing
                    ? Color.lerp(base, base.withValues(alpha: 0.35), breath)!
                    : base;
                return Text(
                  balancePending,
                  style: TextStyle(
                    fontSize: 22, // 与「历史交易」标题同号，醒目
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: color,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 单个历史交易气泡（老板 2026-12-17 精修）：气泡外头像（↑发送 / ↓收款）
  /// + 气泡内「金额 + 特殊徽标 + 手续费 + 时间」胶囊行 → 对方地址行 → TXID 行。
  Widget _buildHistoryBubble(
    AddressTx tx,
    ColorScheme colors,
    AppLocalizations l10n,
  ) {
    final isSent = tx.isSent;
    final noPeer = tx.peerAddress.isEmpty;
    // 语义色（头像/徽标/胶囊统一在这里定义，调用处只读）
    final dirBg = isSent
        ? Colors.green.shade600.withValues(alpha: 0.22)
        : const Color(0xFFFFD466).withValues(alpha: 0.5);
    final dirFg = isSent ? Colors.green.shade900 : const Color(0xFF8A5A00);
    final amberBg = const Color(0xFFFFD466).withValues(alpha: 0.35);
    final amberFg = const Color(0xFF8A5A00);
    final warnBg = Colors.orange.withValues(alpha: 0.16);
    final warnFg = Colors.orange.shade800;
    final muteBg = colors.onSurfaceVariant.withValues(alpha: 0.12);
    final muteFg = colors.onSurfaceVariant;
    final feeBg = Colors.green.shade600.withValues(alpha: 0.14);
    final feeFg = Colors.green.shade800;

    // 头像（老板 2026-12-17）：箭头放气泡外，像聊天气泡旁的用户头像，
    // 但信息量低故做小、贴边不占空间；下方小字标收入/支出（in/out）。
    // 收入=↓、支出=↑，圆形底色比气泡略深便于区分。
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final avatar = SizedBox(
      width: 26,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(color: dirBg, shape: BoxShape.circle),
            child: _ThickArrow(up: isSent, color: dirFg),
          ),
          const SizedBox(height: 2),
          Text(
            zh ? (isSent ? '支出' : '收入') : (isSent ? 'out' : 'in'),
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: dirFg,
            ),
          ),
        ],
      ),
    );

    // 气泡本体（内部保持 LTR，地址/txid 不被镜像；仅金额 Wrap 自带 rtl 贴边）
    final bubble = Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          // 收入浅黄、支出浅绿（老板 2026-12-17）：浅黄取品牌金
          color: isSent
              ? Colors.green.shade700.withValues(alpha: 0.08)
              : const Color(0xFFFFD466).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          // 必须 min：外层 tab 是 Align(topCenter) + FractionallySizedBox，
          // 给到的是「最高可达整屏」的松约束；默认 max 会把每个气泡撑到整屏，
          // From/To/comment 之间就出现一大片空白（iPhone 高屏尤其明显，
          // macOS 矮窗看不出）。min 让气泡按内容收高（老板 2026-12-19）。
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: isSent
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // ① 元信息行（老板 2026-12-19，参照 einz 聊天气泡顶行）：
            // 时间必有（待确认用 — 占位）+ 徽标（待确认/挖矿/自付自收，互斥一个、
            // 可无）。children 顺序固定 [时间, 徽标]，和金额/手续费行同一套规则：
            // 收入 ltr → 视觉「时间 + 徽标」、支出 rtl →「徽标 + 时间」（时间始终
            // 贴外沿）；宽度不够时后放的徽标掉到下一行，时间留在最高一行。
            Wrap(
              textDirection: isSent ? TextDirection.rtl : TextDirection.ltr,
              alignment: WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                _historyTimeText(tx, muteFg),
                if (!tx.confirmed)
                  _HistoryTag(
                    text: l10n.coinSheetHistoryUnconfirmed,
                    bg: warnBg,
                    fg: warnFg,
                    icon: Icons.circle,
                  )
                else if (tx.failed)
                  _HistoryTag(
                    text: zh ? '失败' : 'Failed',
                    bg: colors.errorContainer,
                    fg: colors.error,
                    icon: Icons.close_rounded,
                  )
                else if (tx.isCoinbase)
                  _HistoryTag(
                    text: l10n.coinSheetHistoryCoinbase,
                    bg: amberBg,
                    fg: amberFg,
                    icon: Icons.star_rounded,
                  )
                else if (noPeer)
                  _HistoryTag(
                    // 自转：改标「自付自收 / Self-spend」（老板 2026-12-17）
                    text: zh ? '自付自收' : 'Self-spend',
                    bg: muteBg,
                    fg: muteFg,
                    icon: Icons.loop_rounded,
                  ),
              ],
            ),
            // ② 金额 + 手续费行：金额第一（贴边、自动换行）。
            const SizedBox(height: 6),
            Wrap(
              textDirection: isSent ? TextDirection.rtl : TextDirection.ltr,
              alignment: WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                _historyAmountText(tx, colors),
                if (isSent && tx.feeText != null)
                  _HistoryTag(
                    // jetton 发款有两笔 gas（老板 2026-12-18 要分别看清）：
                    // 内部=jetton wallet 执行转发，外部=主地址签名扣的 TON。
                    // 两笔都是支出，英文用 int/ext（内外）而非 in/out，避免被
                    // 误读成收入/支出；中文「内/外」本就表达内外，保持不变。
                    // 只有一个值时（原生币/无关联结果）沿用纯数值、不加前缀。
                    text: tx.feeTextExternal != null
                        ? '${zh ? '内' : 'int'} -${tx.feeText} ${tx.feeSymbol ?? ''}'
                        : '-${tx.feeText} ${tx.feeSymbol ?? ''}',
                    bg: feeBg,
                    fg: feeFg,
                    icon: Icons.local_gas_station_rounded,
                  ),
                if (isSent && tx.feeTextExternal != null)
                  _HistoryTag(
                    text:
                        '${zh ? '外' : 'ext'} -${tx.feeTextExternal} ${tx.feeSymbol ?? ''}',
                    bg: feeBg,
                    fg: feeFg,
                    icon: Icons.local_gas_station_rounded,
                  ),
              ],
            ),
            // ③ 对方地址行（老板 2026-12-17）：只有真实对方地址才显示。
            // 挖矿奖励/自转没有对方，整行不渲染（特殊情况已在金额行用徽标表达）。
            if (!tx.isCoinbase && !noPeer) ...[
              const SizedBox(height: 6),
              _HistoryBubbleLinkRow(
                text: tx.peerAddress,
                tag: isSent ? 'To' : 'From',
                url: explorerAddressUrl(widget.coin.chain, tx.peerAddress),
                copyText: tx.peerAddress,
                colors: colors,
              ),
            ],
            const SizedBox(height: 4),
            // ④ TXID 行：始终可跳浏览器+拷贝
            _HistoryBubbleLinkRow(
              text: tx.txid,
              tag: 'TX',
              url: explorerTxUrl(widget.coin.chain, tx.txid),
              copyText: tx.txid,
              colors: colors,
            ),
            // ⑤ 备注行（老板 2026-12-18）：TON / jetton 的 comment，放在 TXID 下。
            // 可换行、可选中复制；淡底小字，区别于金额/手续费胶囊。
            if (tx.note != null && tx.note!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: muteBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  // 图标与文字垂直居中对齐（老板 2026-12-19：之前 start 对齐
                  // 让 12px 图标顶着文字行盒顶部、显得比字高）；多行备注时
                  // 图标落在整块文字的垂直中心更自然。
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 11,
                      color: muteFg,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: SelectableText(
                        tx.note!,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: muteFg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: isSent ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          // 头像 + 气泡整体宽度；气泡用 Expanded 吃掉头像以外的空间
          widthFactor: 0.86,
          // 用 children 顺序摆左右（不用 Row.textDirection，避免气泡内地址/txid
          // 被整体 RTL 镜像）：支出=气泡在左头像在右，收入=头像在左气泡在右。
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: isSent
                ? [bubble, const SizedBox(width: 4), avatar]
                : [avatar, const SizedBox(width: 4), bubble],
          ),
        ),
      ),
    );
  }

  /// 历史交易金额文字（气泡第一行用）：字色匹配底色——收入深金、支出深绿。
  /// 数字放大加粗、币种符号小一号但与时间戳/手续费同字重（w600）。
  /// 用 [_historyLineStrut] 强制金额行统一行高，使金额/币名与各胶囊基线对齐
  /// （老板 2026-12-17：金额和币名视觉下坠，改为这一行文字都对齐）。
  /// [colors] 保留在签名里，供未来按主题取色，当前用固定语义色。
  Widget _historyAmountText(AddressTx tx, ColorScheme colors) {
    final color = tx.isSent ? Colors.green.shade800 : const Color(0xFFC98200);
    return Text.rich(
      TextSpan(
        children: [
          // 数字：主视觉，明显大于币名与手续费标签
          TextSpan(
            text:
                '${tx.isSent ? '-' : '+'}'
                '${tx.amountText}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          // 币种：次视觉——加大到 14/w700，明确大于手续费/时间的 11px，
          // 避免手续费标签带上币名后主次不分（老板 2026-12-18）
          TextSpan(
            text: ' ${tx.symbol}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      style: TextStyle(color: color),
      strutStyle: _historyLineStrut,
    );
  }

  /// 聊天气泡式轻量时间戳（老板 2026-12-19）：无胶囊底、淡色小字 + 小时钟，
  /// 放金额行末尾。图标固定 ltr，不随外层 rtl 镜像。
  Widget _historyTimeText(AddressTx tx, Color fg) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.schedule_rounded, size: 11, color: fg),
        const SizedBox(width: 3),
        Text(
          _formatHistoryTime(tx.blockTime),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: fg,
          ),
        ),
      ],
    );
  }

  /// 金额行统一行高（老板 2026-12-17）：金额 Text.rich 用此 strut 把行盒
  /// 撑到 [kHistoryAmountLineHeight]，_HistoryTag 胶囊用同高，Wrap 居中后
  /// 金额与各胶囊整体对齐，不会「金额/币名往下坠」。
  static const StrutStyle _historyLineStrut = StrutStyle(
    fontSize: 17,
    height: kHistoryAmountLineHeight / 17,
    forceStrutHeight: true,
  );

  /// 交易时间格式化：Unix 秒 → yyyy-MM-dd HH:mm（本地时区）。
  String _formatHistoryTime(int? unixSeconds) {
    if (unixSeconds == null) return '—';
    final t = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
    String p(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)} '
        '${p(t.hour)}:${p(t.minute)}';
  }

  /// 转账 tab（老板 2026-12-13）：原 _showSendDialog 的 AlertDialog 表单迁入
  /// 弹层内。广播进度实时显示在 tab 内（签名→广播→已广播），不再一弹了之。
  Widget _buildSendTab() {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final addressError = _transferAddressError(l10n);
    final addressInvalidError =
        _showAddressInvalid ? l10n.transferAddressInvalid : null;
    final amountEmptyError = _amountEmptyError(l10n);
    final amountInlineError = _amountInlineError(l10n);
    // BTC 转账已上线（老板 2026-12-13）：与 EVM/TON 共用同一表单，走
    // _sendTransfer 的 BTC 分支
    // 不再自带滚动视图（老板 2026-12-19）：弹层标题/余额胶囊与三个 tab
    // 共用一个外层滚动区，键盘弹出时整块可滚；多一层滚动会挡住 ensureVisible
    // 把聚焦输入框滚进视野。
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 转账 tab 内容标题：居中，与收款 tab 同款
          Text(
            l10n.assetPageSendTabTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E2A44),
            ),
          ),
          const SizedBox(height: 16),
          // 当前地址已移入顶部余额大胶囊底部（老板 2026-12-18），转账表单
          // 不再重复展示「从我的地址」。
          TextField(
            controller: _toController,
            // 右侧扫码钮（老板 2026-12-13）：弹扫码层识别地址二维码回填
            decoration: _markFieldError(
              InputDecoration(
                // 必填项（2026-12-14 老板拍板）：标签带红色星号
                label: _requiredLabel(l10n.assetPageReceiveAddressLabel),
                // 空地址点转账标签：红字提示放在框内，同时把 label 固定
                // 悬浮到上方当 title；不再用框下 errorText（老板 2026-12-25）
                floatingLabelBehavior: addressError != null
                    ? FloatingLabelBehavior.always
                    : FloatingLabelBehavior.auto,
                hintText: addressError,
                hintStyle: addressError != null
                    ? TextStyle(color: colors.error)
                    : null,
                // 非空地址停手 500ms 后仍非法 → 框下红字「地址无效」+ 红框；
                // 此时框里已有内容，用 errorText 比 hint 更自然。
                errorText: addressInvalidError,
                // 显式白底（老板 2026-12-14）：隐藏币弹层的暖灰蒙版上
                // 输入框也能看清是白底可输入
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
                // 粘贴 + 扫码双钮（老板 2026-12-15）：粘贴从剪贴板读地址
                // 直接入框，省去切到系统输入法的长按菜单
                //
                // 右 padding 10（老板 2026-12-18）：让 Paste/Scan 与下一行金额
                // 的币种可见右缘真正对齐。_LabeledIconAction 自带 horizontal:6，
                // 故 10+6=16，与币种行的 right:16 齐平；原先 28.35 是为和已删除
                // 的「我的地址」拷贝钮对齐，地址行移走后该基准失效。
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _LabeledIconAction(
                        icon: Icons.content_paste,
                        label: l10n.assetPagePasteAction,
                        onPressed: _pasteFromClipboard,
                      ),
                      _LabeledIconAction(
                        icon: Icons.qr_code_scanner,
                        label: l10n.assetPageScanAction,
                        onPressed: _scanAddress,
                      ),
                    ],
                  ),
                ),
                // 只放开高度（图标下还有小字标注，默认 48 不够）；**不要**设
                // minWidth: 96——Row 会撑到 96 宽、两个钮却只占 64，多出的 32px
                // 全落在最右侧，扫码图标离边框就比「我的地址」的拷贝图标远一截
                // （2026-12-15 老板实测）。不设 minWidth 时宽度按内容收缩到 64。
                suffixIconConstraints: const BoxConstraints(minHeight: 48),
              ),
              addressError != null || _showAddressInvalid,
              colors,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            // 金额数字与右侧 symbol 同款等宽字体，字号放大到 20——比 symbol
            // 更大最显眼（2026-12-16 老板要求）；数字居左。
            style: monospaceStyle(Theme.of(context).textTheme.bodyMedium)
                .copyWith(fontSize: 20, fontWeight: FontWeight.w700),
            // 只允许数字和小数点（2026-12-14 老板拍板）
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            decoration: _markFieldError(
              InputDecoration(
                // 必填项（2026-12-14 老板拍板）：标签带红色星号
                label: _requiredLabel(l10n.assetPageAmountLabel),
                // 金额为空与地址同款：框内红字 hint + label 升为 title；
                // 余额不足/非法输入的行内红字放在 symbol 左侧，不冒底部红字
                floatingLabelBehavior: amountEmptyError != null
                    ? FloatingLabelBehavior.always
                    : FloatingLabelBehavior.auto,
                hintText: amountEmptyError,
                hintStyle: amountEmptyError != null
                    ? TextStyle(color: colors.error)
                    : null,
                filled: true,
                fillColor: Colors.white,
                // 右侧 symbol（老板 2026-12-16）：与地址输入框右侧图标同套
                // right:16 padding + minHeight:48，保证对齐。余额不足/金额无效
                // 红字跟在 symbol 左侧（老板 2026-12-25）。
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (amountInlineError != null) ...[
                        Text(
                          amountInlineError,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.error,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        widget.coin.symbol,
                        style:
                            monospaceStyle(
                              Theme.of(context).textTheme.bodyMedium,
                            ).copyWith(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
                suffixIconConstraints: const BoxConstraints(minHeight: 48),
              ),
              _showAmountInvalid ||
                  (_showTransferValidationErrors &&
                      (amountEmptyError != null || amountInlineError != null)),
              colors,
            ),
          ),
          if (_isBtc) ...[
            const SizedBox(height: 12),
            _buildBtcFeeTierSelector(l10n),
          ],
          if (_isEvm) ...[
            const SizedBox(height: 12),
            _buildEvmFeeTierSelector(l10n),
          ],
          if (_isSolana) ...[
            const SizedBox(height: 12),
            _buildSolanaFeeBox(l10n),
          ],
          if (_isTon) ...[
            const SizedBox(height: 12),
            // 附言框放在手续费框上面（老板 2026-12-16）：先填备注，再看押金。
            TextField(
              controller: _commentController,
              // 默认 1 行，随输入长到最多 3 行，再多就内部滚动（老板 2026-12-16）
              minLines: 1,
              maxLines: 3,
              // TON 附言（老板 2026-12-11）：纯文本走 0x00000000 comment
              // op；oddsgame 合约调用填 0x 开头的 hex body（如 0x56360006
              // 回收 op）。
              decoration: InputDecoration(
                labelText: l10n.assetPageTonCommentTitle,
                labelStyle: const TextStyle(fontWeight: FontWeight.w600),
                // 老板 2026-12-16：标签固定悬浮在上方，框内显现提示文字；
                // hint 缩小一号（13）弱于正文（老板 2026-12-16 反馈太大）
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: l10n.assetPageTonCommentHint,
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            _buildTonFeeBox(l10n),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // 发送主钮（与原转账钮同色青绿）；广播 busy 期间转圈禁用。
              // 必填项未填满时禁用（2026-12-14 老板拍板）
              BusyFilledButton(
                busy: _sendBusy,
                label: l10n.assetPageSend,
                onPressed: _canSend ? _sendTransfer : null,
              ),
            ],
          ),
          // 实时进度行（老板 2026-12-13）：广播各阶段在此即时反馈——
          // 进行中蓝色 / 失败红色；同时弹顶部通知条双通道。
          // 显示在发送按钮下方（老板 2026-12-13，原在按钮上方）。
          // 进度行累积显示（2026-12-14）：新行加在开头，多行完整展开；
          // 确认后的查看链接也附在最前（老板 2026-12-14）。
          if (_sendProgress != null || _txExplorerUrl != null)
            const SizedBox(height: 12),
          // 反馈顶部的交易链接（老板 2026-12-19）：「TX」标签 + 中间省略
          // 蓝色链接 + 拷贝钮，与账单气泡里的 TXID 行同款样式。
          if (_txExplorerUrl != null)
            _HistoryBubbleLinkRow(
              text: _txExplorerText!,
              url: _txExplorerUrl!,
              copyText: _txExplorerText!,
              tag: 'TX',
              colors: Theme.of(context).colorScheme,
            ),
          if (_sendProgress != null) _buildProgressText(),
          // 转账摘要（老板 2026-12-19）：反馈区最下方，To/Amount/Comment 标签样式
          _buildTransferSummary(),
        ],
      ),
    );
  }

  /// 转账摘要独立块（老板 2026-12-19）：From/To/Amount/Notes 用标签样式，
  /// 从进度文本区拆出来。数据来自发送瞬间快照（store 的 summary），
  /// 旧轮次没有 summary 时不渲染。
  Widget _buildTransferSummary() {
    final summary = SendProgressStore.get(_sendProgressKey ?? '')?.summary;
    if (summary == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    Widget tagChip(String tag, Color bg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        tag,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    Widget textRow(String tag, String value, {Color? valueColor}) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tagChip(tag, colors.onSurfaceVariant.withValues(alpha: 0.15)),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              value,
              style: TextStyle(fontSize: 11, color: valueColor),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HistoryBubbleLinkRow(
          text: summary.from,
          url: explorerAddressUrl(widget.coin.chain, summary.from),
          copyText: summary.from,
          tag: 'From',
          colors: colors,
        ),
        _HistoryBubbleLinkRow(
          text: summary.to,
          url: explorerAddressUrl(widget.coin.chain, summary.to),
          copyText: summary.to,
          tag: 'To',
          colors: colors,
        ),
        textRow('Amount', '${summary.amount} ${summary.symbol}'),
        // 备注行沿用账单历史的 comment 图标（老板 2026-12-19）：From/To/Amount
        // 都是固定英文标签，comment 若跟随 l10n 切中文会不协调，故改用图标；
        // 图标仍放在与 From/To 同款的灰底标签里，保持视觉一致。
        if (summary.note != null && summary.note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: colors.onSurfaceVariant.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    summary.note!,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 进度逐行渲染：只有报告失败的那条翻红，其余保持品牌色（老板 2026-12-16）。
  /// store 里没有逐行数据时（旧轮次）回退成整块品牌色。
  Widget _buildProgressText() {
    const normal = Color(0xFF00C2D1);
    const textStyle = TextStyle(fontSize: 12, height: 1.5);
    // 与 _sendProgress 同源：用发送发起时钉住的 key 读行数据（见
    // _sendProgressKey 注释），不用实时 _feedbackKey。
    final lines =
        SendProgressStore.get(_sendProgressKey ?? '')?.lines ??
        const <ProgressLine>[];
    if (lines.isEmpty) {
      return Text(
        _sendProgress ?? '',
        style: textStyle.copyWith(color: normal),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Text(
            line.text,
            style: textStyle.copyWith(
              color: line.warning
                  ? const Color(0xFFB45309) // 警示（超时）橙，与通知条一致
                  : line.failed
                  ? Colors.red
                  : normal,
            ),
          ),
      ],
    );
  }

  /// 领水进度行（老板 2026-12-23，与 [_buildProgressText] 同款配色/排版）：
  /// 逐步累积显示，新行在前，每行按自己的失败/警示态染色。
  /// 2026-12-24 套 InputDecorator 边框，标题用 coinSheetFaucetTitle
  /// （label always + 圆角 14；底透明，不铺白底以免像输入框，老板 2026-12-24）。
  Widget _buildFaucetProgressText() {
    const normal = Color(0xFF00C2D1);
    const textStyle = TextStyle(fontSize: 12, height: 1.5);
    return InputDecorator(
      decoration: InputDecoration(
        label: Text(
          AppLocalizations.of(context)!.coinSheetFaucetTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        contentPadding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in _faucetLines)
            Text(
              line.text,
              style: textStyle.copyWith(
                color: line.warning
                    ? const Color(0xFFB45309)
                    : line.failed
                    ? Colors.red
                    : normal,
              ),
            ),
        ],
      ),
    );
  }

  /// 广播转账（原 _showSendDialog onPressed 主体平移）：进度实时写入
  /// [_sendProgress]，成功后 tab 内显示结果并刷新余额，同时弹顶部通知条。
  Future<void> _sendTransfer() async {
    // 观察账户无签名凭据，任何路径都不得进入发送流程
    if (_isWatchOnly || _sendBusy || _sendConfirming) return;
    // 异步缺口前同步捕获：弹层中途关闭也不丢顶部通知与文案
    final overlay = Overlay.of(context, rootOverlay: true);
    final l10n = AppLocalizations.of(context)!;
    // 发起瞬间的表单快照（2026-12-14 评审）：本流程刻意在弹层关掉后继续跑，
    // 而关弹层会 dispose 掉三个 TextEditingController——后续任何 clear/写回
    // 都会踩「used after being disposed」（debug 断言 → 被下面的 catch 当成
    // 广播失败报出去，可钱其实已经发出去了）。所以值只在这里抓一次。
    final toText = _toController.text.trim();
    final amountText = _amountController.text.trim();
    final commentText = _commentController.text.trim();
    // 误触保护（2026-12-14 老板拍板）：必填任一为空就静默返回，别启动新
    // 一轮把上一轮的反馈史冲掉（正常路径发送钮此时也已禁用，双保险）。
    // 表单发送后不清空，所以这里仍能读到内容；真正要重发由用户自己改。
    if (toText.isEmpty || amountText.isEmpty) {
      return;
    }
    // _sendConfirming 提前到预检 await 之前（2026-12-28 评审 P2）：免租预检
    // 要跑两趟 RPC（慢端点可达数秒），守卫若还停在确认框前，预检期间双击
    // 发送会重入出第二个确认框、双双确认即双重转账。早退路径手动复位。
    _sendConfirming = true;
    // Solana 原生 SOL 预检免租下限（2026-12-27）：给未激活地址转少量 SOL
    // 会在 preflight 报 -32002「account (1) with insufficient funds for
    // rent」。先验收款余额与 RPC 现查下限，不足就明确提示，不弹 PIN、
    // 不替用户补足金额；预检本身网络抖动不拦发送，广播阶段统一报错。
    if (_isSolana && !_isToken) {
      final client = SolanaRpcClient(urls: solanaRpcUrls(widget.coin.chain));
      try {
        await ensureSolanaRentExemptRecipient(
          client: client,
          toAddress: toText,
          amountLamports: parseSolAmountToLamports(amountText).toInt(),
        );
      } on SolanaRentBelowMinimumException catch (e) {
        _sendConfirming = false;
        // 与转账失败反馈同位置（老板 2026-12-27）：写入 Send 按钮下方的
        // 进度行，新起一轮只显示这条失败提示；弹层已关掉才走顶部通知兜底。
        final targetKey = _feedbackKey;
        final message = _stamp(_errorText(l10n, e));
        final round = DateTime.now();
        SendProgressStore.startRound(targetKey, round);
        SendProgressStore.appendForRound(
          targetKey,
          round,
          busy: false,
          failed: true,
          line: message,
        );
        if (mounted) {
          setState(() {
            _sendProgress = message;
            _sendProgressKey = targetKey;
            _txExplorerUrl = null;
            _txExplorerText = null;
          });
        } else {
          showTopNoticeOn(
            overlay,
            '[${widget.coin.symbol}] ${_errorText(l10n, e)}',
            duration: const Duration(seconds: 10),
            failed: true,
          );
        }
        return;
      } catch (_) {
        // 预检网络抖动不拦发送，广播阶段会走统一的失败提示
      } finally {
        client.dispose();
      }
    }
    // 发送前确认门（老板 2026-12-15）：有 PIN 先验 PIN，无 PIN 明确警告；
    // 取消就什么都不启动（进度轮次/Overlay/历史失效都在它之后）。
    // _sendConfirming 挡住确认框出现前的双击重入（_sendBusy 要到确认后才置位）。
    if (!mounted) return;
    _sendConfirming = true;
    bool confirmed;
    try {
      confirmed = await confirmBeforeSend(context);
    } finally {
      _sendConfirming = false;
    }
    if (!confirmed) return;
    if (!mounted) return;
    // 同步捕获根 Overlay：弹层中途被关掉也不丢最终结果通知
    _rootOverlay = overlay;
    // 整轮写回钉在发起时的地址：广播途中切 V5/V4、SegWit/Legacy，进度也
    // 不能写进别的地址的条目（2026-12-14 评审，与领水 targetKey 同款）
    final targetKey = _feedbackKey;
    // 本轮发送的代次：进度行累积显示（新行加在反馈内容开头），下一次
    // 点击「发送」时 startRound 清空重来（2026-12-14 老板拍板）。
    final round = DateTime.now();
    SendProgressStore.startRound(targetKey, round);
    // 摘要单独写（老板 2026-12-19）：From/To/Amount/Notes 结构化存进 store，
    // 与进度行分开、独立成块用标签样式渲染（表单发送后不清空）。
    SendProgressStore.setSummary(
      targetKey,
      round,
      _transferSummary(to: toText, amount: amountText, comment: commentText),
    );
    // 轮内进度：追加进 store 的累积文案并同步本页 UI（弹层销毁后重开，
    // 也能看到完整进度史）。
    void progress(String line, {bool failed = false}) {
      SendProgressStore.appendForRound(
        targetKey,
        round,
        busy: true,
        failed: failed,
        line: line,
      );
      if (mounted) {
        setState(() {
          _sendProgress = SendProgressStore.get(targetKey)?.text ?? line;
          // 与全局写入点同源：progress 内的文本也钉在同一 key 上
          _sendProgressKey = targetKey;
        });
      }
    }

    // 发送后不自动清空表单（老板 2026-12-16）：广播成功与链上最终结果
    // 之间有时间差，期间用户可能已经在改写内容；自动清空/回填都会覆盖
    // 用户的输入。摘要行已记下 From/To/Amount/Notes，表单留给用户自己决定。
    setState(() {
      _sendBusy = true;
      _sendProgress = SendProgressStore.get(targetKey)?.text;
      _sendProgressKey = targetKey;
      _txExplorerUrl = null;
      _txExplorerText = null;
    });
    try {
      if (_isBtc) {
        // BTC：UTXO 选币 → bitcoin_base 构造签名 → Esplora 广播（老板
        // 2026-12-13）。金额按 satoshi 解析（8 位小数）。
        final testnet = _isBtcTestnet;
        final int sats;
        try {
          sats = parseBtcAmountToSats(amountText);
        } on FormatException {
          throw const BtcTransferError(BtcTransferErrorCode.invalidAmount);
        }
        progress(_stamp(l10n.assetPageProgressSigning));
        // 四种地址格式的 UTXO 都要扫：钱可能只落在其中任意一种上（例如只
        // 收过 P2SH 或 Taproot），只查当前展示那一种会出现「余额看着够、
        // 却说余额不足」（评审 P1；Taproot 三期 2026-12-14 补上）。
        final List<List<BtcUtxo>> utxosByAddress;
        try {
          utxosByAddress = await Future.wait([
            fetchBtcUtxos(_btcLegacyAddress, testnet: testnet),
            fetchBtcUtxos(_btcSegwitAddress, testnet: testnet),
            fetchBtcUtxos(_btcP2shAddress, testnet: testnet),
            fetchBtcUtxos(_btcTaprootAddress, testnet: testnet),
          ]);
        } catch (e) {
          // 公共 API 查不到 UTXO：归为网络问题，别把底层中文异常丢给用户
          throw BtcTransferError(BtcTransferErrorCode.networkError, '$e');
        }
        final txid = await sendBtcTransfer(
          utxos: [
            ...utxosByAddress[0],
            ...utxosByAddress[1],
            ...utxosByAddress[2],
            ...utxosByAddress[3],
          ],
          toAddress: toText,
          amountSats: sats,
          fromLegacy: _btcLegacyAddress,
          fromSegwit: _btcSegwitAddress,
          privateKeyHex: _isPrivateKeyAccount
              ? normalizePrivateKeyHex(widget.account.mnemonic)
              : deriveBtcPrivateKeyHex(widget.account.mnemonic),
          testnet: testnet,
          // 用手上这份费率：选择器显示的数字与实际扣费是同一组（还没取到
          // 就交给 sendBtcTransfer 现查 / 兜底）
          feeTier: _feeTier,
          rates: _btcFeeRates,
          customFeeRate: _customFeeRate,
        );
        // 弹层关掉也继续：确认追踪必须启动，终态走根 Overlay 通知（方案 2）
        // 广播成功：进度行追加（累积显示），并只清金额挡误发（失败才保留，
        // 2026-12-14 老板拍板）
        // 广播成功即标记历史过期（老板 2026-12-15）：未确认阶段确认余额
        // 不变，余额探测探不到，靠这里显式失效，重进 history 标签即重拉
        _historyStale = true;
        // 刚花掉的 UTXO 还留在缓存里（2026-12-15 审查）：费率估算会按已经
        // 花掉的币算体积，金额偏低。清掉并按需重拉
        _feeUtxos = null;
        unawaited(_loadFeeUtxos());
        SendProgressStore.appendForRound(
          targetKey,
          round,
          busy: false,
          failed: false,
          line: _stamp(l10n.assetPageBroadcast(txid.substring(0, 20))),
          txid: txid,
          // 广播成功就挂浏览器链接（老板 2026-12-14）：不用等确认，用户
          // 第一时间自己去浏览器看进度。
          explorerUrl: explorerTxUrl(widget.coin.chain, txid),
          explorerText: txid,
        );
        // TON 广播成功也标记历史过期（同 BTC/EVM）：重进 history 即拉到新交易
        _historyStale = true;
        if (mounted) {
          setState(() {
            _sendBusy = false;
            _sendProgress = SendProgressStore.get(targetKey)?.text;
            _sendProgressKey = targetKey;
            _txExplorerUrl = explorerTxUrl(widget.coin.chain, txid);
            _txExplorerText = txid;
          });
          _refreshBalance();
        }
        // 通知统一走根 Overlay：与弹层生死无关，关闭前后通知序列一致
        showTopNoticeOn(
          _rootOverlay!,
          '[${widget.coin.symbol}] ${l10n.assetPageBroadcast(txid.substring(0, 20))}',
        );
        unawaited(
          _trackBtcConfirmation(
            txid,
            testnet: testnet,
            round: round,
            l10n: l10n,
            coinKey: targetKey,
          ),
        );
        return;
      }
      if (_isTon) {
        // TON：按主弹层选择的合约版本（V5/V4）签名 → sendBoc 广播（老板
        // 2026-12-12：复用收款侧的 V5/V4 开关，receive/transfer 统一走同一
        // 版本）。金额按 9 位小数解析；seqno 未部署地址返回 0（首笔带
        // StateInit 部署）。测试网/主网按币种 chain 选端点。
        final testnet = isTestnetChain(widget.coin.chain);
        final isV5 = _tonContractVersion == 0;
        // 派生必须与签名私钥同源（老板 2026-12-13 报 HTTP 500）：TON 原生
        // 账户走原生助记词算法，BIP39 账户走 SLIP-0010——两条路径的地址完全
        // 不同。此前此处恒走 SLIP-0010，tonNative 账户从别的账户查 seqno
        // （多为未部署 0），而签名却用真实账户的私钥，seqno/StateInit 与链上
        // 状态不符 → 钱包合约拒绝 → toncenter sendBoc 回 500。
        final wallet = deriveTonAddressMemo(
          widget.account.mnemonic,
          tonNative: widget.account.credentialType == credentialTypeTonNative,
        );
        // seqno 必须查与签名同一版本、同一网络的钱包地址：V5 主/测试网因
        // networkGlobalId 进 StateInit 而地址不同；V4 两链同哈希但与 V5
        // 不同账户。
        final addressSet = isV5 ? wallet.v5 : wallet.v4;
        final seqnoAddress = testnet
            ? addressSet.testnetRawAddress
            : addressSet.rawAddress;
        progress(_stamp(l10n.assetPageProgressSeqno));
        final seqno = await fetchTonSeqno(seqnoAddress, testnet: testnet);
        // 弹层关掉也继续签名/广播——用户已确认发送，别在这里弃单
        progress(_stamp(l10n.assetPageProgressSigning));
        // 附言/载荷（老板 2026-12-11）：0x 开头 = 原始 hex body（合约 op
        // 调用，如 oddsgame 回收 0x56360006）；否则按纯文本附言（comment
        // op 0x00000000）。留空 = 无 body。附言取发起瞬间的快照（见方法开头）。
        // 金额纯 BigInt 解析（老板 2026-12-11 评审：double 精度不够），
        // 解析失败直接抛给外层 catch 显示。
        // jetton 的最小单位按各自 decimals（USDT=6），不能写死 9——否则
        // 输 "1" 会转出 1000 枚（审查 P1，老板 2026-12-16）。
        final amountNanoton = parseTonAmountToNanoton(
          amountText,
          decimals: widget.coin.decimals,
        );
        final TonTransfer transfer;
        if (_isToken) {
          // TON 合约代币（jetton）：钱在 jetton wallet 合约里，transfer body
          // 必须发往**自己的** jetton wallet；随消息附带 TON 押金覆盖多跳
          // 转发费与收款方新建 jetton wallet 的部署费，未用部分自动退回。
          final jetton = TonJettonClient(testnet: testnet);
          late final String ownerJettonWallet;
          try {
            ownerJettonWallet = await jetton.fetchWalletAddress(
              widget.coin.contractAddress!,
              seqnoAddress,
              testnet: testnet,
            );
          } finally {
            jetton.dispose();
          }
          transfer = TonTransfer(
            destAddress: ownerJettonWallet,
            amountNanoton: tonJettonDepositToNanoton(_currentTonJettonDeposit),
            body: buildJettonTransferBody(
              destinationAddress: toText,
              amount: amountNanoton,
              responseDestinationAddress: seqnoAddress,
              // 0x 开头是合约调用载荷，经 forward_payload 原样透传；否则按
              // 纯文本 comment（TEP-74）——不再静默丢弃（审查 P3）
              comment: commentText.startsWith('0x') ? null : commentText,
              rawHexPayload: commentText.startsWith('0x')
                  ? commentText.substring(2)
                  : null,
            ),
          );
        } else if (commentText.startsWith('0x')) {
          final hex = commentText.substring(2);
          final bytes = <int>[];
          for (var i = 0; i + 1 < hex.length; i += 2) {
            bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
          }
          transfer = TonTransfer(
            destAddress: toText,
            amountNanoton: amountNanoton,
            body: beginCell().storeBuffer(bytes).endCell().toBase64(),
          );
        } else if (commentText.isNotEmpty) {
          transfer = TonTransfer.comment(toText, amountNanoton, commentText);
        } else {
          transfer = TonTransfer(
            destAddress: toText,
            amountNanoton: amountNanoton,
          );
        }
        final boc = await buildExternalMessageBoc(
          input: TonSignerInput(
            // 与主弹层 V5/V4 开关联动（老板 2026-12-12）：receive/transfer
            // 统一走同一合约版本。私钥按账户格式：TON 原生账户走原生
            // 算法派生，BIP39 账户走 SLIP-0010（2026-12-13 并列账户方案）
            version: isV5 ? TonWalletVersion.v5r1 : TonWalletVersion.v4r2,
            privateKeyBytes:
                widget.account.credentialType == credentialTypeTonNative
                ? deriveTonNativeSeed(widget.account.mnemonic)
                : deriveTonPrivateKeyBytes(widget.account.mnemonic),
            testnet: testnet,
            subwalletNumber: 0,
          ),
          transfer: transfer,
          seqno: seqno,
        );
        progress(_stamp(l10n.assetPageProgressBroadcasting));
        await sendTonBoc(boc, testnet: testnet);
        // 弹层关掉也继续：确认追踪必须启动，终态走根 Overlay 通知（方案 2）
        // sendBoc 拿不到哈希：用 seqnoBefore 充当本笔交易的写回校验标识
        // （同币种再发一笔 seqno 必然增大，旧轮询不会被误认）。链接先给
        // 地址页（老板 2026-12-14）：广播成功即可去看地址动态，交易哈希
        // 链接等确认轮询抓到再换。
        SendProgressStore.appendForRound(
          targetKey,
          round,
          busy: false,
          failed: false,
          line: _stamp(l10n.assetPageProgressConfirming),
          txid: 'ton-$seqno',
          explorerUrl:
              'https://${testnet ? 'testnet.' : ''}tonviewer.com/$seqnoAddress',
          explorerText: seqnoAddress,
        );
        if (mounted) {
          setState(() {
            _sendBusy = false;
            _sendProgress = SendProgressStore.get(targetKey)?.text;
            _sendProgressKey = targetKey;
            _txExplorerUrl =
                'https://${testnet ? 'testnet.' : ''}tonviewer.com/$seqnoAddress';
            _txExplorerText = seqnoAddress;
          });
          _refreshBalance();
        }
        showTopNoticeOn(
          _rootOverlay!,
          '[${widget.coin.symbol}] ${l10n.assetPageTonBroadcastOk}',
        );
        unawaited(
          _trackTonConfirmation(
            testnet: testnet,
            address: seqnoAddress,
            seqnoBefore: seqno,
            round: round,
            l10n: l10n,
            coinKey: targetKey,
          ),
        );
        return;
      }
      if (_isSolana) {
        // Solana：Ed25519 签名 → 广播 → 轮询 getSignatureStatuses
        progress(_stamp(l10n.assetPageProgressSigning));
        final client = SolanaRpcClient(
          urls: solanaRpcUrls(widget.coin.chain),
        );
        final String hash;
        try {
          hash = _isToken
              ? await sendSolanaTokenTransfer(
                  client: client,
                  privateKeyBytes: _solanaPrivateKeyBytes,
                  mintAddress: widget.coin.contractAddress!,
                  toAddress: toText,
                  amountRaw: _parseAmount(amountText, widget.coin.decimals),
                  decimals: widget.coin.decimals,
                )
              : await sendSolanaTransfer(
                  client: client,
                  privateKeyBytes: _solanaPrivateKeyBytes,
                  toAddress: toText,
                  amountLamports: parseSolAmountToLamports(amountText),
                );
        } finally {
          client.dispose();
        }
        SendProgressStore.appendForRound(
          targetKey,
          round,
          busy: false,
          failed: false,
          line: _stamp(l10n.assetPageBroadcast('${hash.substring(0, 20)}…')),
          txid: hash,
          explorerUrl: explorerTxUrl(widget.coin.chain, hash),
          explorerText: hash,
        );
        _historyStale = true;
        if (mounted) {
          setState(() {
            _sendBusy = false;
            _sendProgress = SendProgressStore.get(targetKey)?.text;
            _sendProgressKey = targetKey;
            _txExplorerUrl = explorerTxUrl(widget.coin.chain, hash);
            _txExplorerText = hash;
          });
          _refreshBalance();
        }
        showTopNoticeOn(
          _rootOverlay!,
          '[${widget.coin.symbol}] ${l10n.assetPageBroadcast('${hash.substring(0, 20)}…')}',
        );
        unawaited(
          _trackSolanaConfirmation(
            hash,
            l10n: l10n,
            round: round,
            coinKey: targetKey,
          ),
        );
        return;
      }
      progress(_stamp(l10n.assetPageProgressSigning));
      final toHex = toText;
      // 手续费档位/自定义 gas price 透传给 RPC（null = 节点现查）
      final gasPriceWei = _selectedEvmGasPriceWei;
      // 原生与代币都透传费轴展示用的 gas 预估（展示与发送同一口径）；
      // null = sendTokenTransfer 内部不设限、sendTransfer 内部再估/回退
      final evmGasLimit = _evmEstimatedGas != null
          ? BigInt.from(_evmEstimatedGas!)
          : null;
      final hash = _isToken
          ? await _client.sendTokenTransfer(
              wallet: _evmWallet,
              contractHex: widget.coin.contractAddress!,
              toHex: toHex,
              amount: _parseAmount(amountText, widget.coin.decimals),
              gasPriceWei: gasPriceWei,
              gasLimit: evmGasLimit,
            )
          : await _client.sendTransfer(
              wallet: _evmWallet,
              toHex: toHex,
              amountWei: WeiFormatting.fromEtherString(amountText),
              gasPriceWei: gasPriceWei,
              gasLimit: evmGasLimit,
            );
      // 弹层关掉也继续：确认追踪必须启动，终态走根 Overlay 通知（方案 2）
      // 广播成功：进度行追加（累积显示），并只清金额挡误发（失败才保留）
      SendProgressStore.appendForRound(
        targetKey,
        round,
        busy: false,
        failed: false,
        line: _stamp(l10n.assetPageBroadcast('${hash.substring(0, 20)}…')),
        txid: hash,
        // 广播成功就挂浏览器链接（老板 2026-12-14）：不用等确认，用户
        // 第一时间自己去浏览器看进度。
        explorerUrl: explorerTxUrl(widget.coin.chain, hash),
        explorerText: hash,
      );
      // 广播成功即标记历史过期（同 BTC）：pending 阶段余额不变，靠这里
      // 显式失效，重进 history 标签即拉到这笔新交易
      _historyStale = true;
      if (mounted) {
        setState(() {
          _sendBusy = false;
          _sendProgress = SendProgressStore.get(targetKey)?.text;
          _sendProgressKey = targetKey;
          _txExplorerUrl = explorerTxUrl(widget.coin.chain, hash);
          _txExplorerText = hash;
        });
        _refreshBalance();
      }
      // 通知统一走根 Overlay：与弹层生死无关，关闭前后通知序列一致
      showTopNoticeOn(
        _rootOverlay!,
        '[${widget.coin.symbol}] ${l10n.assetPageBroadcast('${hash.substring(0, 20)}…')}',
      );
      // EVM 有 tx hash，直接等 receipt（web3dart 轮询），入链即标确认
      _evmTracking = true;
      unawaited(
        _trackEvmConfirmation(
          hash,
          l10n: l10n,
          round: round,
          coinKey: targetKey,
        ).whenComplete(() {
          _evmTracking = false;
          _disposeRpcIfIdle();
        }),
      );
    } catch (e) {
      // 广播失败是最终结果：弹层中途被关掉也要送达通知（方案 2）。
      // 失败行同样追加累积；表单不清（失败才保留，2026-12-14 老板拍板）。
      SendProgressStore.appendForRound(
        targetKey,
        round,
        busy: false,
        failed: true,
        line: _stamp(_errorText(l10n, e)),
      );
      if (!mounted) {
        showTopNoticeOn(
          _rootOverlay!,
          '[${widget.coin.symbol}] ${_errorText(l10n, e)}',
          failed: true,
        );
        return;
      }
      setState(() {
        _sendBusy = false;
        _sendProgress = SendProgressStore.get(targetKey)?.text;
        _sendProgressKey = targetKey;
      });
    } finally {
      // 发送流程已终结（成功或失败）：busy 无论页面是否还挂载都要清掉，
      // 否则 dispose 的「忙不收」判断永远不满足，页级 RPC 漏一个
      // （评审 2026-12-14）。确认轮询由 _evmTracking 单独守护。
      _sendBusy = false;
      _disposeRpcIfIdle();
    }
  }

  /// 转账/查询异常 → 本地化文案（client 层只给错误码，文案一律在这里拼）。
  /// 兜底仍显示原始异常，避免排查时拿不到任何信息。
  String _errorText(AppLocalizations l10n, Object error) {
    if (error is BtcTransferError) return _btcErrorText(l10n, error);
    if (error is WalletError) {
      final base = switch (error.code) {
        WalletErrorCode.network => l10n.walletErrorNetwork,
        WalletErrorCode.queryFailed => l10n.walletErrorQuery,
        WalletErrorCode.broadcastFailed => l10n.walletErrorBroadcast,
        WalletErrorCode.requestFailed => l10n.walletErrorRequest,
        WalletErrorCode.badAmount => l10n.walletErrorBadAmount,
      };
      final detail = error.detail;
      return detail == null || detail.isEmpty ? base : '$base: $detail';
    }
    if (error is FormatException) return l10n.walletErrorBadAmount;
    if (error is SolanaRentBelowMinimumException) {
      return l10n.solanaRentBelowMinimum(
        lamportsToSolString(error.minimumLamports),
      );
    }
    if (error is SolanaRpcError && error.isInsufficientRent) {
      return l10n.solanaInsufficientRent;
    }
    return l10n.assetPageTransferFailed('$error');
  }

  /// BTC 转账错误 → 本地化文案（btc_client 只给错误码，中文文案不进 client 层）。
  String _btcErrorText(AppLocalizations l10n, BtcTransferError error) {
    switch (error.code) {
      case BtcTransferErrorCode.invalidAmount:
        return l10n.btcSendInvalidAmount;
      case BtcTransferErrorCode.invalidRecipient:
        return l10n.btcSendInvalidRecipient;
      case BtcTransferErrorCode.wrongNetwork:
        return l10n.btcSendWrongNetwork;
      case BtcTransferErrorCode.insufficientFunds:
        return l10n.btcSendInsufficientFunds;
      case BtcTransferErrorCode.broadcastRejected:
        return l10n.btcSendRejected;
      case BtcTransferErrorCode.networkError:
        return l10n.btcSendNetworkError;
    }
  }
}

/// 头像里的粗实心箭头（老板 2026-12-17）：与静态展示页一致，比 Material 的
/// 细箭头 Icons.arrow_* 更醒目。用画布按 24×24 网格画一条闭合实心路径。
class _ThickArrow extends StatelessWidget {
  const _ThickArrow({required this.up, required this.color});

  /// up=true 支出（↑发送），false 收入（↓收款）。
  final bool up;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(16),
      painter: _ThickArrowPainter(up: up, color: color),
    );
  }
}

class _ThickArrowPainter extends CustomPainter {
  const _ThickArrowPainter({required this.up, required this.color});

  final bool up;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24; // 设计网格 24，缩放到 16px
    Path pathOf(List<(double, double)> pts) {
      final p = Path()..moveTo(pts.first.$1 * s, pts.first.$2 * s);
      for (final pt in pts.skip(1)) {
        p.lineTo(pt.$1 * s, pt.$2 * s);
      }
      return p..close();
    }

    // 与展示页 SVG 一致的粗箭头：宽头（14 格）+ 粗杆（5 格）
    final path = up
        ? pathOf([
            (12, 4),
            (19, 11),
            (14.5, 11),
            (14.5, 18),
            (9.5, 18),
            (9.5, 11),
            (5, 11),
          ])
        : pathOf([
            (12, 20),
            (5, 13),
            (9.5, 13),
            (9.5, 6),
            (14.5, 6),
            (14.5, 13),
            (19, 13),
          ]);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _ThickArrowPainter old) =>
      old.up != up || old.color != color;
}

/// 金额行统一行高（老板 2026-12-17）：金额 Text.rich 的 strut 与各胶囊共用
/// 这个高度，Wrap 居中后整行基线一致；胶囊图标/文字也据此垂直居中。
const double kHistoryAmountLineHeight = 22;

/// 地址/交易链接与拷贝钮的胶囊热区（老板 2026-12-20）：高度与 From/To/TX
/// 标签同档（文字行 + 上下 1px），hover/点击时整块变色，给出明确可点范围，
/// 防止点错地方。用 Clickable 统一全 app 的悬浮/按压反馈口径。
// 老板 2026-12-20 定档：热区上下 2（4 觉得偏多，最终折中），圆角 999
// 做成真正的胶囊形。
const _kLinkPillPadding = EdgeInsets.symmetric(horizontal: 4, vertical: 2);
const _kLinkPillRadius = BorderRadius.all(Radius.circular(999));
const _kLinkPillHoverAlpha = 0.10;
const _kLinkPillPressAlpha = 0.14;

/// 历史交易气泡里的小胶囊徽标（老板 2026-12-17）：方向（收款/发送）、
/// 状态（待确认/挖矿奖励/自付自收）、以及元信息（手续费/时间）统一用它。
/// 颜色由调用方按语义传入，样式只在这里定一处。
class _HistoryTag extends StatelessWidget {
  const _HistoryTag({
    required this.text,
    required this.bg,
    required this.fg,
    this.icon,
  });

  final String text;
  final Color bg;
  final Color fg;

  /// 前置小图标（待确认的小圆点、收款/发送的箭头等），可为 null。
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    // 固定行高与金额行一致（老板 2026-12-17）：胶囊内图标与文字都按这个
    // 高度垂直居中，文字不再套 17px strut（那会把 11px 字压到行盒下方，
    // 显得图标偏上）。Wrap 居中后胶囊与金额整行基线对齐。
    return Container(
      height: kHistoryAmountLineHeight,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        // 固定 ltr（老板 2026-12-19）：状态/时间行整体用 rtl 让时间靠最右，
        // 但标签内部图标始终在文字左侧，不受外层方向镜像。
        textDirection: TextDirection.ltr,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// 地址/交易链接旁的「图标 + Copy/复制」拷贝胶囊（老板 2026-12-27）：
/// 手机上纯图标热区小巧难点，补文字把横向热区撑宽；高度仍与所在文字行同档，
/// 不用 IconButton（48px Material 盒曾把地址行撑高）。轻灰底胶囊 + 对勾反馈。
class _CopyPill extends StatefulWidget {
  const _CopyPill({
    required this.text,
    required this.colors,
    this.iconSize = 14,
    this.labelFontSize = 10,
  });

  final String text;
  final ColorScheme colors;
  final double iconSize;
  final double labelFontSize;

  @override
  State<_CopyPill> createState() => _CopyPillState();
}

class _CopyPillState extends State<_CopyPill> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)?.assetPageCopyAction ?? 'Copy';
    final foreground = _copied
        ? widget.colors.primary
        : widget.colors.onSurfaceVariant;
    return Semantics(
      button: true,
      label: label,
      onTap: _copy,
      child: Clickable(
        onTap: _copy,
        borderRadius: _kLinkPillRadius,
        hoverAlpha: _kLinkPillHoverAlpha,
        pressAlpha: _kLinkPillPressAlpha,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: widget.colors.onSurfaceVariant.withValues(alpha: 0.08),
            borderRadius: _kLinkPillRadius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _copied ? Icons.check : Icons.copy_rounded,
                size: widget.iconSize,
                color: foreground,
              ),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: widget.labelFontSize,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 历史交易气泡里的「链接文字 + 拷贝胶囊」行（老板 2026-12-16）：对方地址/
/// txid 都可点跳浏览器（缺省链接=不可点只拷贝），尾部拷贝胶囊带对勾
/// 反馈（与 _AddressRow 同款交互）。
class _HistoryBubbleLinkRow extends StatefulWidget {
  const _HistoryBubbleLinkRow({
    required this.text,
    required this.url,
    required this.copyText,
    required this.colors,
    this.tag,
  });

  final String text;
  final String? url;

  /// 可拷贝文本；null / 空串时不显示拷贝钮（挖矿奖励/自转没有真实对方地址，
  /// 避免复制空串）。
  final String? copyText;
  final ColorScheme colors;

  /// 链接正文前的类型徽标（如「From」「TX」）：半透明底色与正文区分。
  final String? tag;

  @override
  State<_HistoryBubbleLinkRow> createState() => _HistoryBubbleLinkRowState();
}

class _HistoryBubbleLinkRowState extends State<_HistoryBubbleLinkRow> {
  @override
  Widget build(BuildContext context) {
    final linkColor = const Color(0xFF2271F7);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.tag != null) ...[
          // 类型徽标（老板 2026-12-16）：半透明灰底小胶囊，与正文区分
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: widget.colors.onSurfaceVariant.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              widget.tag!,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: widget.colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          // 地址/交易链接：文字行高度的胶囊热区，hover/点击整块变色
          // （老板 2026-12-20），有 URL 才跳浏览器
          child: Clickable(
            onTap: widget.url == null
                ? null
                : () => launchUrl(
                    Uri.parse(widget.url!),
                    mode: LaunchMode.externalApplication,
                  ),
            borderRadius: _kLinkPillRadius,
            hoverAlpha: _kLinkPillHoverAlpha,
            pressAlpha: _kLinkPillPressAlpha,
            child: Padding(
              padding: _kLinkPillPadding,
              child: MiddleEllipsisText(
                widget.text,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: monospaceFontFamily,
                  color: widget.url == null
                      ? widget.colors.onSurfaceVariant
                      : linkColor,
                ),
              ),
            ),
          ),
        ),
        if (widget.copyText != null && widget.copyText!.isNotEmpty) ...[
          const SizedBox(width: 4),
          // 拷贝胶囊与地址各自成块，hover/点击单独变色——防止点错地方
          _CopyPill(
            text: widget.copyText!,
            colors: widget.colors,
            iconSize: 14,
            labelFontSize: 10,
          ),
        ],
      ],
    );
  }
}

/// 转账表单的「图标 + 图标下小字标注」动作钮（老板 2026-12-15）：tooltip
/// 悬停才有提示，小字标注一眼可读——Paste/Scan 两钮共用。
/// suffixIcon 默认 48px 高约束装不下两行，调用方用 suffixIconConstraints 放开。
class _LabeledIconAction extends StatelessWidget {
  const _LabeledIconAction({
    required this.icon,
    required this.label,
    this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 显式颜色：InputDecorator 报错时会把 IconTheme 染成 error，
            // 不写死颜色会让粘贴/扫描图标跟着变红（老板 2026-12-25）
            Icon(
              icon,
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 地址行（老板 2026-12-07）：地址单行省略，末尾拷贝钮。点拷贝后图标
/// 短暂变对勾做反馈——弹层里弹 SnackBar 会被弹层自身盖住，看不见。
/// 地址文字可点击跳区块链浏览器（老板 2026-12-12）：[chain] 对应链已接
/// 浏览器时生效；TON 三种写法同账户，跳转统一用 [linkAddress]（friendly
/// 格式，tonviewer 不认 raw `0:` 格式）。
class _AddressRow extends StatefulWidget {
  const _AddressRow(this.address, {this.chain, this.linkAddress});

  final String address;

  /// 所属链（决定跳哪个浏览器）；null = 不跳。
  final String? chain;

  /// 点击跳转用的地址串（缺省用 [address] 本身）。
  final String? linkAddress;

  @override
  State<_AddressRow> createState() => _AddressRowState();
}

class _AddressRowState extends State<_AddressRow> {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 浏览器链接：链已接浏览器才有；跳转地址缺省用本行地址（TON 行传
    // friendly 覆盖）。可点击时文字着品牌蓝示为链接。
    final explorerUrl = widget.chain == null
        ? null
        : explorerAddressUrl(
            widget.chain!,
            widget.linkAddress ?? widget.address,
          );
    final explorerColor = explorerUrl == null ? null : const Color(0xFF2271F7);
    // mainAxisSize.min：复制按钮紧跟地址文字，不贴容器右缘（老板 2026-12-08）；
    // Flexible 保证长地址仍有界、MiddleEllipsisText 照常中省略。
    // 居中由调用方用 Center 包裹实现（见收款二维码下）。
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          // 地址可点跳浏览器：文字行高度的胶囊热区，hover/点击整块变色
          // （老板 2026-12-20），未接浏览器的链保持原样不响应。
          child: Clickable(
            onTap: explorerUrl == null
                ? null
                : () => launchUrl(
                    Uri.parse(explorerUrl),
                    mode: LaunchMode.externalApplication,
                  ),
            borderRadius: _kLinkPillRadius,
            hoverAlpha: _kLinkPillHoverAlpha,
            pressAlpha: _kLinkPillPressAlpha,
            child: Padding(
              padding: _kLinkPillPadding,
              child: MiddleEllipsisText(
                widget.address,
                style: monospaceStyle(Theme.of(context).textTheme.bodySmall)
                    .copyWith(color: explorerColor),
              ),
            ),
          ),
        ),
        // 按钮与地址文字间距 4（老板 2026-12-08）
        const SizedBox(width: 4),
        // 「图标 + Copy/复制」拷贝胶囊：宽热区、行高不涨
        _CopyPill(
          text: widget.address,
          colors: colors,
          iconSize: 18,
          labelFontSize: 11,
        ),
      ],
    );
  }
}

/// 地址行（老板 2026-12-07）：地址单行省略，末尾拷贝钮。点拷贝后图标
/// 短暂变对勾做反馈——弹层里弹 SnackBar 会被弹层自身盖住，看不见。

/// 顶部抽屉分类标签（2026-12-15 重设计）：浅蓝轨道里的分段胶囊——选中项
/// 白底浮起 + 品牌蓝加粗，未选中透明底、次级灰；与底部实心蓝 dock 区分。
class _DrawerTab extends StatelessWidget {
  const _DrawerTab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
    this.hidden = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// BTC 四段文字更长，用更紧凑字号；TON 两段可以略大。
  final bool compact;

  /// 隐藏币弹层走暖灰蒙版：选中态换成半透明白，别画不透明亮块。
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(12),
            mouseCursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              decoration: BoxDecoration(
                color: selected
                    ? (hidden
                          ? Colors.white.withValues(alpha: 0.24)
                          : Colors.white)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                boxShadow: selected && !hidden
                    ? [
                        BoxShadow(
                          color: const Color(0xFF2271F7)
                              .withValues(alpha: 0.16),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 11 : 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? const Color(0xFF2271F7)
                      : colors.onSurfaceVariant,
                  letterSpacing: compact ? 0 : 0.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部主导航 dock 项（2026-12-15 重设计）：图标在上、文字在下，选中项
/// 实心品牌蓝胶囊 + 白字/白图标 + 蓝色投影；未选中透明底、灰蓝图标。
class _BottomDockTab extends StatelessWidget {
  const _BottomDockTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.hidden = false,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool hidden;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final solidActive = selected && !hidden;
    final bg = selected
        ? (hidden
              ? Colors.white.withValues(alpha: 0.22)
              : const Color(0xFF2271F7))
        : Colors.transparent;
    final fg = selected ? Colors.white : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(16),
            mouseCursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(16),
                boxShadow: solidActive
                    ? [
                        BoxShadow(
                          color: const Color(0xFF2271F7)
                              .withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // loading 时原地换成小转圈，尺寸与图标一致不撑动 dock
                  loading
                      ? SizedBox(
                          width: 19,
                          height: 19,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            valueColor: AlwaysStoppedAnimation<Color>(fg),
                          ),
                        )
                      : Icon(
                          icon,
                          size: 19,
                          color: fg,
                        ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

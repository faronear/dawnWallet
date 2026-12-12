/// 币种弹层（2026-12-05）：点击资产页的币种卡，从底部弹出（einz 弹层同款：
/// 标题行 + 右上关闭钮）。内容 = 余额、收款地址、收款/转账入口。
///
/// 原生币（ETH）与合约代币（ERC-20）共用本弹层：按 [WalletCoin] 是否带
/// 合约地址区分余额/转账路径。交易明细暂未实现（公共 RPC 拉不到历史交易，
/// 后续接浏览器 API 或本地落库）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:ton_dart/ton_dart.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme/type_tokens.dart';
import '../widgets/busy_button.dart';
import '../widgets/cancel_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/middle_ellipsis_text.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import 'btc_client.dart';
import 'jetton_client.dart';
import 'ton_client.dart';
import 'ton_wallet_signer.dart';
import 'wallet_core.dart';
import 'rpc_client.dart';
import 'wallet_coin_store.dart';
import 'wallet_store.dart';

/// 链 id → 区块链浏览器「地址页」基址（老板 2026-12-12：弹层里的地址
/// 可点击跳浏览器）；null = 该链未接浏览器。
String? explorerAddressUrl(String chain, String address) {
  const bases = <String, String>{
    'ethereum': 'https://etherscan.io/address/',
    'sepolia': 'https://sepolia.etherscan.io/address/',
    'bitcoin': 'https://mempool.space/address/',
    'polygon': 'https://polygonscan.com/address/',
    'polygon-amoy': 'https://amoy.polygonscan.com/address/',
    'ton': 'https://tonviewer.com/',
    'ton-testnet': 'https://testnet.tonviewer.com/',
  };
  final base = bases[chain];
  return base == null ? null : '$base$address';
}

/// 弹出币种弹层。
Future<void> showCoinSheet(
  BuildContext context, {
  required WalletAccount account,
  required WalletCoin coin,
  bool hidden = false,
  ValueChanged<bool>? onVisibilityChanged,

  /// 列表页已知的余额（老板 2026-12-11）：弹层初值直接采用，不再先显示
  /// 三个点等首轮网络查询；null = 列表也还没抓到，保持三个点 + 呼吸。
  String? initialBalance,

  /// 弹层内刷新成功后的余额回传（老板 2026-12-11）：列表页据此即时更新
  /// 卡片显示并入 session 缓存，弹层与列表金额不再出现短暂不一致。
  ValueChanged<String>? onBalanceChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: _CoinSheetBody(
        account: account,
        coin: coin,
        hidden: hidden,
        initialBalance: initialBalance,
        onVisibilityChanged: onVisibilityChanged,
        onBalanceChanged: onBalanceChanged,
      ),
    ),
  );
}

class _CoinSheetBody extends StatefulWidget {
  const _CoinSheetBody({
    required this.account,
    required this.coin,
    this.hidden = false,
    this.initialBalance,
    this.onVisibilityChanged,
    this.onBalanceChanged,
  });

  final WalletAccount account;
  final WalletCoin coin;

  /// 币种当前处于隐藏态（老板 2026-12-08）：隐藏弹层只显示信息 + 显示开关，
  /// 无地址/收款/转账。
  final bool hidden;

  /// 列表页已知的余额（老板 2026-12-11）：弹层初值直接采用，省去"打开先
  /// 看三个点"的等待；null = 列表也未抓到，初始三个点。
  final String? initialBalance;

  /// 显示开关切换回调（隐藏币恢复显示时当场展开完整 UI）。
  final ValueChanged<bool>? onVisibilityChanged;

  /// 弹层内刷新成功后的余额回传（老板 2026-12-11）：列表页即时同步显示
  /// 与缓存。
  final ValueChanged<String>? onBalanceChanged;

  @override
  State<_CoinSheetBody> createState() => _CoinSheetBodyState();
}

class _CoinSheetBodyState extends State<_CoinSheetBody> {
  EthRpcClient? _rpc;

  /// 初值取列表页已知余额（老板 2026-12-11），没有才落三个点占位。
  late String _balance = widget.initialBalance ?? '...';
  bool _loading = false;
  String? _error;

  /// 呼吸变色循环计数（老板 2026-12-12 修）：TweenAnimationBuilder 的
  /// tween.end 恒为 1 时 onEnd 的 setState 不会重启动画、呼吸会定格。
  /// 每轮在 1↔2 之间切换让 end 变化，_constructTweens 才重新起播；
  /// cos(value*2π) 每跨 1 个整数都是完整一周期，故速率恒定（每 900ms 一轮）。
  int _breathCycle = 0;

  /// 自动刷新（老板 2026-12-11：余额行去掉手动刷新钮，太挤）：弹层打开
  /// 期间每 31s 拉一次余额（质数秒数，老板 2026-12-11），弹层关闭 dispose 时停止。
  Timer? _autoRefresh;

  /// 余额行悬浮态（老板 2026-12-11）：悬浮时余额+币名变色，点击强制刷新。
  bool _hoverBalance = false;

  /// 弹层内的显示状态（老板 2026-12-08）：初值取传入的 hidden。眼睛钮切换
  /// 后直接关弹层（老板 2026-12-12），本 State 生命周期内不再变化。
  bool get _visible => !widget.hidden;

  /// BTC 收款地址类型：0 = Native SegWit（bc1...，默认，费率低），
  /// 1 = Legacy（1...，老服务兼容）。
  int _btcAddressType = 0;

  /// 默认卡号地址（BIP44 index 0）。
  String get _address =>
      deriveEthereumAddress(widget.account.mnemonic, index: 0);

  /// BTC 地址对（legacy + segwit，index 0）。
  BtcWallet get _btc => deriveBtcAddress(widget.account.mnemonic, index: 0);

  /// 当前展示的 BTC 收款地址（按 [_btcAddressType] 选格式）。
  String get _btcAddress =>
      _btcAddressType == 0 ? _btc.segwitAddress : _btc.legacyAddress;

  /// TON 合约版本标签：0 = V5R1（默认，Tonkeeper 同款），1 = V4R2（老合约，
  /// 部分交易所/老服务仍只认）。两者是不同账户哈希，均有效（老板 2026-12-07：
  /// 只分 V5/V4 两个标签，标签下列出该版本的全部三种地址写法）。
  int _tonContractVersion = 0;

  /// 各合约版本最近一次查询到的余额（老板 2026-12-12）：V5/V4 切换时先显示
  /// 上次结果再后台重查，不再每次都从 '...' 重新起步。弹层关闭即销毁。
  final Map<int, String> _tonVersionBalances = {};

  /// BTC 各地址格式（0=SegWit/1=Legacy）最近一次查到的余额（老板 2026-12-13）：
  /// 两种格式链上余额独立（UTXO 各自记），切标签先回显上次结果再后台重查。
  final Map<int, String> _btcTypeBalances = {};

  bool get _isBtc => widget.coin.chain == 'bitcoin';

  bool get _isTon =>
      widget.coin.chain == 'ton' || widget.coin.chain == 'ton-testnet';

  /// TON 派生结果缓存：SLIP-0010 派生 + StateInit 计算不便宜，派生一次供
  /// 格式列表/展示/二维码复用，避免每次 build/切档重复执行（评审 P3）。
  late final TonWallet _ton = deriveTonAddress(
    widget.account.mnemonic,
    index: 0,
  );

  /// 当前标签（合约版本）下的三种地址写法，一行一个：friendly
  /// non-bounceable（主网 UQ / 测试网 0Q）、friendly bounceable（EQ / kQ）、
  /// raw（`0:<64 hex>`）。主网/测试网按币种 chain 选。
  List<String> get _tonAddressList {
    final set = _tonContractVersion == 0 ? _ton.v5 : _ton.v4;
    return widget.coin.chain == 'ton-testnet'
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

  bool get _isToken => widget.coin.contractAddress != null;

  /// 按当前币种链构造 RPC（sepolia 走测试网端点 + chainId）。
  EthRpcClient get _client => _rpc ??= rpcClientForChain(widget.coin.chain);

  @override
  void initState() {
    super.initState();
    _refreshBalance();
    _autoRefresh = Timer.periodic(
      const Duration(seconds: 31),
      (_) => _refreshBalance(),
    );
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    super.dispose();
  }

  Future<void> _refreshBalance() async {
    // 刷新中再点余额/定时器到期一律忽略（老板 2026-12-11）：并发查询没有
    // 任何好处，纯浪费；转圈 = 忙，忙就禁点。
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      String display;
      if (_isBtc) {
        // BTC：blockstream/mempool 公共 API。segwit/legacy 是同一把私钥的
        // 两种脚本锁法，但链上余额分开记（UTXO 各自独立），按标签各查各的。
        final sats = await fetchBtcBalanceSats(_btcAddress);
        display = satoshiToBtcString(sats);
      } else if (_isTon) {
        final testnet = widget.coin.chain == 'ton-testnet';
        if (_isToken) {
          // TON 合约代币（jetton）：master.get_wallet_address → jetton wallet
          // 的 get_wallet_data；持有者地址沿用当前 V5 收款地址
          final jetton = TonJettonClient(testnet: testnet);
          late final BigInt raw;
          try {
            raw = await jetton.fetchBalance(
              widget.coin.contractAddress!,
              _tonSelectedAddress,
            );
          } finally {
            jetton.dispose();
          }
          display = formatTokenAmount(raw, widget.coin.decimals);
        } else {
          // 原生 TON：toncenter v2（主网/测试网端点按 chain 选）
          final nanoton = await fetchTonBalanceNanoton(
            _tonSelectedAddress,
            testnet: testnet,
          );
          display = nanotonToTonString(nanoton);
        }
      } else if (_isToken) {
        // 合约代币：balanceOf（最小单位）→ 按 decimals 换算显示
        final raw = await _client.getTokenBalance(
          widget.coin.contractAddress!,
          _address,
        );
        display = formatTokenAmount(raw, widget.coin.decimals);
      } else {
        // 原生币（ETH）：getBalance
        final wei = await _client.getBalance(_address);
        display = wei.getInWei.toEtherString();
      }
      if (!mounted) return;
      if (_isTon) {
        // 按版本记录最近一次结果，V5/V4 切换时先回显再后台重查
        _tonVersionBalances[_tonContractVersion] = display;
      }
      if (_isBtc) {
        // BTC 同款（老板 2026-12-13）：按格式记录，切标签先回显再重查
        _btcTypeBalances[_btcAddressType] = display;
      }
      setState(() => _balance = display);
      // 成功即回传列表页（老板 2026-12-11）：卡片显示与 session 缓存同步，
      // 关掉弹层后列表金额不会短暂停留在旧值
      widget.onBalanceChanged?.call(display);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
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

  /// 左上角更多菜单钮（老板 2026-12-11）：目前是占位，将来放「编辑/删除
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
      icon: const Icon(Icons.more_horiz),
      onPressed: () {
        // 占位：尚未接菜单
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    // 弹层统一完整 UI（老板 2026-12-08）：隐藏信息已提前获取，不因隐藏态
    // 收起任何区块；显示开关只改状态回调，不收展内容。
    // 老板 2026-12-11：非隐藏币弹层底色改白色；隐藏币加暖灰蒙版区分（内容
    // 仍可点）。蒙版选暖灰棕（与浅粉白底同暖色系）而非纯黑，遮罩感更明显。
    final bg = _visible
        ? Colors.white
        : const Color(0xFF8A7E78).withValues(alpha: 0.18);
    return Container(
      // 圆角与 Material 3 bottom sheet 默认值一致
      decoration: ShapeDecoration(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      child: SheetFrame(
        // 右上角更多菜单钮：与关闭钮同款钉在弹层角上，命中盒完整落在弹层内
        topRight: _moreMenuButton(),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 标题行：币种名 + 测试/合约徽标居中 + 左上显示眼钮/右上关闭钮
              // （einz 弹层同款）。老板 2026-12-11：显示开关从开关行改为标题行
              // 左上角眼睛图标（开/合表达可见状态），头部回归标题+备注+余额。
              Padding(
                // 上 6 而非 14：标题行内嵌 32px 眼钮撑高行高，文本垂直居中会
                // 再下移 8，6+8=14 与其他弹层标题的视觉上留白一致（老板 2026-12-12）
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 显示状态眼钮（老板 2026-12-11）：与币名连在一起放标题
                      // 行最前，眼睛开/合表达资产页列表/托盘的可见状态。
                      _visibilityEyeButton(
                        visible: _visible,
                        onChanged: (v) {
                          // 可见性切换后直接关闭弹层（老板 2026-12-12）：
                          // 状态已持久化，留在弹层里没有下一步操作
                          widget.onVisibilityChanged?.call(v);
                          Navigator.pop(context);
                        },
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        // 标题 SYMBOL @ chain name（老板 2026-12-08，与资产页
                        // 卡片同款）；@ 链名部分小字。coinTitle 公共函数拼接
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: widget.coin.symbol,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                  // 隐藏币：币名加删除线（老板 2026-12-11）
                                  decoration: _visible
                                      ? null
                                      : TextDecoration.lineThrough,
                                ),
                              ),
                              TextSpan(
                                text:
                                    ' @ ${chainDisplayName(widget.coin.chain)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                  // 隐藏币：@ chain 同加删除线（老板 2026-12-11）
                                  decoration: _visible
                                      ? null
                                      : TextDecoration.lineThrough,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.coin.isTestnet) ...[
                        const SizedBox(width: 6),
                        _coinBadge(
                          AppLocalizations.of(context)!.assetPageTestnetBadge,
                          contract: false,
                        ),
                      ],
                      if (widget.coin.contractAddress != null) ...[
                        const SizedBox(width: 6),
                        _coinBadge(
                          AppLocalizations.of(context)!.assetPageContractBadge,
                          contract: true,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // 合约地址（老板 2026-12-08）：合约币在标题下显示一行，等宽字体
              // 居中，省略号在中间（MiddleEllipsisText），带复制按钮（_AddressRow
              // 同款：点复制 → ✓ 1.2s 反馈）。
              // 老板 2026-12-11：作为标题的副标题/备注，紧跟标题（标题行下边距
              // 归零）、不被显示开关隔开。
              if (_isToken)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                  child: Center(
                    child: _AddressRow(
                      widget.coin.contractAddress!,
                      chain: widget.coin.chain,
                    ),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 余额：仅大字数字（老板 2026-12-12：删掉币名，整数
                      // 44px / 小数 28px 区分），整体可点击强制刷新（悬浮
                      // 文字变色 + 手型，无背景块）。品牌深蓝高亮，与收款
                      // 橙黄/转账青绿三色分工。
                      // TON 合约版本开关（老板 2026-12-12：挪到余额上面）——
                      // 它控制从余额到地址、收款、转账的一切，放最显眼处。
                      if (_isTon) ...[
                        Center(
                          child: SegmentedButton<int>(
                            style: SegmentedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            segments: const [
                              ButtonSegment(value: 0, label: Text('V5')),
                              ButtonSegment(value: 1, label: Text('V4')),
                            ],
                            selected: {_tonContractVersion},
                            onSelectionChanged: (s) {
                              setState(() {
                                _tonContractVersion = s.first;
                                // 切版本立即重查余额（老板 2026-12-12）：不同
                                // 版本是不同账户，先回该版本上次的查询结果，
                                // 没有缓存才落三点占位（2026-12-12 二次改）。
                                _balance = _tonVersionBalances[s.first] ?? '...';
                              });
                              _refreshBalance();
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      // BTC 格式开关挪到余额上方（老板 2026-12-13）：与 TON
                      // 同款——segwit/legacy 链上余额独立（UTXO 各自记），切换
                      // 先回显该格式上次结果，没有缓存才落三点占位。
                      if (_isBtc) ...[
                        Center(
                          child: SegmentedButton<int>(
                            style: SegmentedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            segments: [
                              ButtonSegment(
                                value: 0,
                                label: Text(l10n.assetPageBtcSegwitLabel),
                              ),
                              ButtonSegment(
                                value: 1,
                                label: Text(l10n.assetPageBtcLegacyLabel),
                              ),
                            ],
                            selected: {_btcAddressType},
                            onSelectionChanged: (s) {
                              setState(() {
                                _btcAddressType = s.first;
                                _balance =
                                    _btcTypeBalances[s.first] ?? '...';
                              });
                              _refreshBalance();
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Center(
                        child: MouseRegion(
                          // 手型常驻（老板 2026-12-11：自动刷新 31s 一次，来回
                          // 变箭头不舒服）；刷新中只是点击无效、不变色。
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) => setState(() => _hoverBalance = true),
                          onExit: (_) => setState(() => _hoverBalance = false),
                          child: GestureDetector(
                            onTap: _loading ? null : () => _refreshBalance(),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              // 币名与余额数字**基线对齐**（老板 2026-12-11：字符下
                              // 边沿对齐，默认 Row 的居中会让小字悬在半空）
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                // 刷新中的动态反馈（老板 2026-12-11）：余额做深蓝↔浅蓝
                                // 的呼吸变色。用 TweenAnimationBuilder 驱动 sin 呼吸；
                                // 不改文字内容/字号/行高，布局零位移。
                                TweenAnimationBuilder<double>(
                                  // begin/end 同步平移（偶数轮 0→1、奇数轮 1→2）：
                                  // 每轮跨度恒为 1，cos(value*2π) 恰好一周期，
                                  // 节奏匀速 900ms/轮；end 变化仍能让动画重启
                                  tween: Tween(
                                    begin: _breathCycle.isEven ? 0 : 1,
                                    end: _breathCycle.isEven ? 1 : 2,
                                  ),
                                  // 换 key 让每次进入/退出刷新态都从头起播
                                  key: ValueKey(_loading),
                                  duration: const Duration(milliseconds: 900),
                                  builder: (context, t, _) {
                                    final breath =
                                        0.5 - 0.5 * math.cos(t * 2 * math.pi);
                                    final base = _hoverBalance && !_loading
                                        ? const Color(0xFF1A5BD6) // 悬浮加深一档
                                        : const Color(0xFF2271F7);
                                    final color = _loading
                                        ? Color.lerp(
                                            base,
                                            base.withValues(alpha: 0.35),
                                            breath,
                                          )!
                                        : base;
                                    // 小数部分围绕自己的淡蓝基准做**同比例**呼吸
                                    // （同样 1→0.35 的不透明度比，老板 2026-12-12）：
                                    // 若直接用整数呼吸色 ×0.4，色差被压扁后整段
                                    // 都很淡，呼吸只在整数上看得见。
                                    // 小数部分围绕自己的淡蓝基准（0.4）呼吸，
                                    // 但幅度收窄：只下探到 0.25，最低点仍清晰
                                    // 可读（老板 2026-12-12：呼吸时小数看不清——
                                    // 原先同比例下探到 0.14，白底上几乎隐形）。
                                    final fractionBase = base.withValues(
                                      alpha: 0.4,
                                    );
                                    final fractionColor = _loading
                                        ? Color.lerp(
                                            fractionBase,
                                            fractionBase.withValues(alpha: 0.25),
                                            breath,
                                          )!
                                        : fractionBase;
                                    // 小数点前部分放大（老板 2026-12-12）：整数部分
                                    // 保持 44px，小数部分（含小数点）缩到 28px，
                                    // 一眼区分；无小数点（三个点占位等）整串 44px。
                                    // 大小字同一 Text.rich 根样式，自然基线对齐。
                                    final dot = _balance.indexOf('.');
                                    return Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: dot < 0
                                                ? _balance
                                                : _balance.substring(0, dot),
                                          ),
                                          if (dot >= 0)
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
                                      style: Theme.of(context)
                                          .textTheme
                                          .displayLarge
                                          ?.copyWith(
                                            color: color,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 44,
                                          ),
                                    );
                                  },
                                  onEnd: () {
                                    // 呼吸一轮结束若仍在刷新，递增 end 触发下一轮
                                    // （仅 setState 不重启 tween.end=1 的动画）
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
                      // 手动刷新钮已移除（老板 2026-12-11：余额行太挤），改
                      // 31s 自动刷新 + 点击余额强制刷新；刷新反馈 = 呼吸变色。
                      if (_error != null)
                        Center(
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      const SizedBox(height: 24),
                      // 收款二维码常驻（老板 2026-12-12：原独立收款弹窗直接
                      // 集成进弹层，不再要收款钮）：白底描边卡住 200×200 二维
                      // 码；BTC/TON 随上方标签切换同步。
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: colors.outlineVariant,
                              width: 1,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // 二维码上方小字标识（老板 2026-12-12）
                              Text(
                                l10n.assetPageReceiveAddress,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: 200,
                                height: 200,
                                child: CustomPaint(
                                  painter: QrPainter.withQr(
                                    qr: QrCode.fromData(
                                      data: _selectedAddress,
                                      errorCorrectLevel: QrErrorCorrectLevel.L,
                                    ),
                                  ),
                                ),
                              ),
                            ],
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
                                // tonviewer 不认 raw `0:` 格式：三种写法同账户，
                                // 跳转统一用 friendly 地址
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
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // BTC 转账未上线（需 PSBT 构造，分两步后续做）：占位
                          // 提示。TON 已上线（V4R2/V5R1 双版本签名，2026-12-11）。
                          FilledButton.icon(
                            onPressed: _isBtc
                                ? () => ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            l10n.assetPageBtcTransferSoon,
                                          ),
                                        ),
                                      )
                                : _showSendDialog,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF18A999),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.send),
                            label: Text(
                              AppLocalizations.of(context)!.assetPageTransfer,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 当前选中的收款地址：BTC 按格式标签，TON 按合约版本，其余用默认地址
  String get _selectedAddress =>
      _isBtc ? _btcAddress : (_isTon ? _tonSelectedAddress : _address);

  /// 转账弹窗：收款地址 + 金额，广播成功后刷新余额。
  /// 原生币与代币按 [_isToken] 分路径：代币走合约 transfer。
  void _showSendDialog() {
    final l10n = AppLocalizations.of(context)!;
    final toController = TextEditingController();
    final amountController = TextEditingController();
    final commentController = TextEditingController();
    // 广播等待态：声明在 StatefulBuilder 之外，重建不重置（详见下方 builder）
    bool sendBusy = false;
    // 弹层关闭时释放 3 个 controller（老板 2026-12-12 审查发现原先从未
    // dispose、每次转账泄漏）；pop 在 onPressed 里调用，future 完成即释放。
    showDialog<void>(
      context: context,
      // 含文字输入（地址+金额）：禁点外关闭，必须点按钮（老板 2026-12-09
      // 与 AddCoinDialog/pin_prompt 同一体验口径）
      barrierDismissible: false,
      // 广播期间按钮进等待态（StatefulBuilder 局部状态，见下）
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          // sendBusy 变量在 builder 之外（_showSendDialog 顶部），重建不重置；
          // setter 在用 setSheetState 触发重建的同时改外层变量，等待态与
          // 防重入才真正生效（老板 2026-12-12 审查发现原实现在 builder 内
          // 声明变量、每次重建归零）。
          void setSendBusy(bool value) => setSheetState(() => sendBusy = value);
          // 全局统一标准（老板 2026-12-12）：Esc = 关闭。套 EscDialog 注册
          // Esc → maybePop；广播 busy 期间用 PopScope 拦下（EscDialog 的
          // maybePop 尊重 canPop:false，见 dialog_keyboard.dart 注释）。
          return EscDialog<void>(
            child: PopScope(
              canPop: !sendBusy,
              child: AlertDialog(
                // 宽度与 AddCoinDialog 同口径：insetPadding 水平 kSheetInsetH，
                // minWidth 连续跟随可用宽（360~480 封顶，与最大弹层同宽）
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: kSheetInsetH,
                  vertical: 24,
                ),
                constraints: BoxConstraints(
                  minWidth:
                      (MediaQuery.sizeOf(context).width - 2 * kSheetInsetH)
                          .clamp(kSheetMinWidth, kSheetMaxWidth),
                ),
                // 标题居中（与其他弹窗/弹层标题居中统一）；titlePadding 下 4、
                // contentPadding 顶 0 贴紧标题组（AddCoinDialog 同款）
                title: Center(child: Text(l10n.assetPageTransfer)),
                titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 4),
                contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: toController,
                      decoration: InputDecoration(
                        labelText: l10n.assetPageReceiveAddressLabel,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.assetPageAmountLabel,
                      ),
                    ),
                    if (_isTon) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: commentController,
                        // TON 附言（老板 2026-12-11）：纯文本走 0x00000000 comment
                        // op；oddsgame 合约调用填 0x 开头的 hex body（如 0x56360006
                        // 回收 op）。
                        decoration: InputDecoration(
                          labelText: l10n.assetPageTonCommentLabel,
                        ),
                      ),
                    ],
                  ],
                ),
                // 与 AddCoinDialog 同款 actions 口径：灰底取消 + 发送主钮；
                // 广播 busy 期间取消钮禁用防误触（等价原 SheetCloseButton 的
                // IgnorePointer 禁用态）
                actions: [
                  CancelButton(
                    onPressed: sendBusy ? null : () => Navigator.pop(context),
                    style: dialogKeyboardFocusStyle(TextButton.styleFrom()),
                  ),
                  BusyFilledButton(
                    // 广播交易是网络耗时操作（老板 2026-12-11）：发送期间文字换旋转
                    // 图标并禁用按钮，成功 pop 关闭、失败恢复文字允许重试。
                    busy: sendBusy,
                    label: l10n.assetPageSend,
                    onPressed: () async {
                      setSendBusy(true);
                      try {
                        if (_isTon) {
                          // TON：按主弹层选择的合约版本（V5/V4）签名 → sendBoc
                          // 广播（老板 2026-12-12：复用收款侧的 V5/V4 开关，
                          // receive/transfer 统一走同一版本）。金额按 9 位小数
                          // 解析；seqno 未部署地址返回 0（首笔带 StateInit 部
                          // 署）。测试网/主网按币种 chain 选端点。
                          final testnet = widget.coin.chain == 'ton-testnet';
                          final isV5 = _tonContractVersion == 0;
                          final wallet = deriveTonAddress(
                            widget.account.mnemonic,
                          );
                          // seqno 必须查与签名同一版本、同一网络的钱包地址：
                          // V5 主/测试网因 networkGlobalId 进 StateInit 而地址
                          // 不同；V4 两链同哈希但与 V5 不同账户。
                          final addressSet = isV5 ? wallet.v5 : wallet.v4;
                          final seqnoAddress = testnet
                              ? addressSet.testnetRawAddress
                              : addressSet.rawAddress;
                          final seqno = await fetchTonSeqno(
                            seqnoAddress,
                            testnet: testnet,
                          );
                          // 附言/载荷（老板 2026-12-11）：0x 开头 = 原始 hex body
                          //（合约 op 调用，如 oddsgame 回收 0x56360006）；否则按
                          // 纯文本附言（comment op 0x00000000）。留空 = 无 body。
                          final commentText = commentController.text.trim();
                          // 金额纯 BigInt 解析（老板 2026-12-11 评审：double 精度
                          // 不够），解析失败直接抛给外层 catch 显示。
                          final amountNanoton = parseTonAmountToNanoton(
                            amountController.text,
                          );
                          final TonTransfer transfer;
                          if (commentText.startsWith('0x')) {
                            final hex = commentText.substring(2);
                            final bytes = <int>[];
                            for (var i = 0; i + 1 < hex.length; i += 2) {
                              bytes.add(
                                int.parse(hex.substring(i, i + 2), radix: 16),
                              );
                            }
                            transfer = TonTransfer(
                              destAddress: toController.text.trim(),
                              amountNanoton: amountNanoton,
                              body: beginCell()
                                  .storeBuffer(bytes)
                                  .endCell()
                                  .toBase64(),
                            );
                          } else if (commentText.isNotEmpty) {
                            transfer = TonTransfer.comment(
                              toController.text.trim(),
                              amountNanoton,
                              commentText,
                            );
                          } else {
                            transfer = TonTransfer(
                              destAddress: toController.text.trim(),
                              amountNanoton: amountNanoton,
                            );
                          }
                          final boc = await buildExternalMessageBoc(
                            input: TonSignerInput(
                              // 与主弹层 V5/V4 开关联动（老板 2026-12-12）：
                              // receive/transfer 统一走同一合约版本
                              version: isV5
                                  ? TonWalletVersion.v5r1
                                  : TonWalletVersion.v4r2,
                              privateKeyBytes: deriveTonPrivateKeyBytes(
                                widget.account.mnemonic,
                              ),
                              testnet: testnet,
                              subwalletNumber: 0,
                            ),
                            transfer: transfer,
                            seqno: seqno,
                          );
                          await sendTonBoc(boc, testnet: testnet);
                          if (!context.mounted) return;
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(l10n.assetPageTonBroadcastOk),
                            ),
                          );
                          _refreshBalance();
                          return;
                        }
                        final toHex = toController.text.trim();
                        final hash = _isToken
                            ? await _client.sendTokenTransfer(
                                wallet: deriveEthereumCredentials(
                                  widget.account.mnemonic,
                                ),
                                contractHex: widget.coin.contractAddress!,
                                toHex: toHex,
                                amount: _parseAmount(
                                  amountController.text,
                                  widget.coin.decimals,
                                ),
                              )
                            : await _client.sendTransfer(
                                wallet: deriveEthereumCredentials(
                                  widget.account.mnemonic,
                                ),
                                toHex: toHex,
                                amountWei: WeiFormatting.fromEtherString(
                                  amountController.text,
                                ),
                              );
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              l10n.assetPageBroadcast(
                                '${hash.substring(0, 20)}…',
                              ),
                            ),
                          ),
                        );
                        _refreshBalance();
                      } catch (e) {
                        setSendBusy(false);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.assetPageTransferFailed('$e')),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      // 弹层关闭即释放 controller（原先从未 dispose、每次转账泄漏）
      toController.dispose();
      amountController.dispose();
      commentController.dispose();
    });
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
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.address));
    if (!mounted) return;
    setState(() => _copied = true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 浏览器链接：链已接浏览器才有；跳转地址缺省用本行地址（TON 行传
    // friendly 覆盖）。可点击时文字着品牌蓝示为链接。
    final explorerUrl = widget.chain == null
        ? null
        : explorerAddressUrl(widget.chain!, widget.linkAddress ?? widget.address);
    final explorerColor =
        explorerUrl == null ? null : const Color(0xFF2271F7);
    // mainAxisSize.min：复制按钮紧跟地址文字，不贴容器右缘（老板 2026-12-08）；
    // Flexible 保证长地址仍有界、MiddleEllipsisText 照常中省略。
    // 居中由调用方用 Center 包裹实现（见收款二维码下）。
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          // 地址可点击跳区块链浏览器（老板 2026-12-12）：链已接浏览器时
          // 整段地址可点，手型光标 + 悬浮变色给出可点暗示；未接的链原样。
          child: InkWell(
            onTap: explorerUrl == null
                ? null
                : () => launchUrl(
                    Uri.parse(explorerUrl),
                    mode: LaunchMode.externalApplication,
                  ),
            mouseCursor: explorerUrl == null
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            child: MiddleEllipsisText(
              widget.address,
              style: monospaceStyle(Theme.of(context).textTheme.bodySmall)
                  .copyWith(color: explorerColor),
            ),
          ),
        ),
        // 按钮与地址文字间距 4（老板 2026-12-08）
        const SizedBox(width: 4),
        IconButton(
          onPressed: _copy,
          icon: Icon(
            _copied ? Icons.check : Icons.copy_rounded,
            size: 18,
            color: _copied ? colors.primary : colors.onSurfaceVariant,
          ),
          padding: EdgeInsets.zero,
          // 36×36 命中区（老板 2026-12-08 复核定档）
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}

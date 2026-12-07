/// 币种弹层（2026-12-05）：点击资产页的币种卡，从底部弹出（einz 弹层同款：
/// 标题行 + 右上关闭钮）。内容 = 余额、收款地址、收款/转账入口。
///
/// 原生币（ETH）与合约代币（ERC-20）共用本弹层：按 [WalletCoin] 是否带
/// 合约地址区分余额/转账路径。交易明细暂未实现（公共 RPC 拉不到历史交易，
/// 后续接浏览器 API 或本地落库）。
library;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sheet_close_button.dart';
import 'btc_client.dart';
import 'rpc_client.dart';
import 'ton_client.dart';
import 'wallet_coin_store.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';

/// 弹出币种弹层。
Future<void> showCoinSheet(
  BuildContext context, {
  required WalletAccount account,
  required WalletCoin coin,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: _CoinSheetBody(account: account, coin: coin),
    ),
  );
}

class _CoinSheetBody extends StatefulWidget {
  const _CoinSheetBody({required this.account, required this.coin});

  final WalletAccount account;
  final WalletCoin coin;

  @override
  State<_CoinSheetBody> createState() => _CoinSheetBodyState();
}

class _CoinSheetBodyState extends State<_CoinSheetBody> {
  EthRpcClient? _rpc;
  String _balance = '...';
  bool _loading = false;
  String? _error;

  /// BTC 收款地址类型：0 = Native SegWit（bc1...，默认，费率低），
  /// 1 = Legacy（1...，老服务兼容）。
  int _btcAddressType = 0;

  /// 默认卡号地址（BIP44 index 0）。
  String get _address => deriveEthereumAddress(widget.account.mnemonic, index: 0);

  /// BTC 地址对（legacy + segwit，index 0）。
  BtcWallet get _btc => deriveBtcAddress(widget.account.mnemonic, index: 0);

  /// 当前展示的 BTC 收款地址（按 [_btcAddressType] 选格式）。
  String get _btcAddress =>
      _btcAddressType == 0 ? _btc.segwitAddress : _btc.legacyAddress;

  /// TON 收款地址格式：0 = V5R1 non-bounceable friendly（默认，Tonkeeper
  /// 同款），1 = V5R1 bounceable，2 = V5R1 raw，3 = V4R2 non-bounceable，
  /// 4 = V4R2 bounceable。V5R1 与 V4R2 是不同合约版本、不同账户哈希，均有效。
  int _tonAddressType = 0;

  bool get _isBtc => widget.coin.chain == 'bitcoin';

  bool get _isTon =>
      widget.coin.chain == 'ton' || widget.coin.chain == 'ton-testnet';

  /// TON 派生结果缓存：SLIP-0010 派生 + StateInit 计算不便宜，派生一次供
  /// 格式列表/展示/二维码复用，避免每次 build/切档重复执行（评审 P3）。
  late final TonWallet _ton =
      deriveTonAddress(widget.account.mnemonic, index: 0);

  /// TON 全部常见格式（按币种 chain 选主网/测试网）：V5R1 与 V4R2 两个
  /// 合约版本并排——不同 StateInit、不同账户哈希，均有效；V5R1 是多链
  /// 生态当前默认（Tonkeeper 同款），V4R2 部分老服务仍只认。
  List<(String, String)> get _tonAddressFormats {
    return widget.coin.chain == 'ton-testnet'
        ? [
            ('V5 0Q', _ton.v5.testnetAddress),
            ('V5 kQ', _ton.v5.testnetBounceableAddress),
            ('V5 raw', _ton.v5.testnetRawAddress),
            ('V4 0Q', _ton.v4.testnetAddress),
            ('V4 kQ', _ton.v4.testnetBounceableAddress),
            ('V4 raw', _ton.v4.testnetRawAddress),
          ]
        : [
            ('V5 UQ', _ton.v5.mainnetAddress),
            ('V5 EQ', _ton.v5.mainnetBounceableAddress),
            ('V5 raw', _ton.v5.rawAddress),
            ('V4 UQ', _ton.v4.mainnetAddress),
            ('V4 EQ', _ton.v4.mainnetBounceableAddress),
            ('V4 raw', _ton.v4.rawAddress),
          ];
  }

  /// 当前选中的 TON 收款地址（余额查询/二维码用同一份）。
  String get _tonSelectedAddress => _tonAddressFormats[_tonAddressType].$2;

  bool get _isToken => widget.coin.contractAddress != null;

  /// 按当前币种链构造 RPC（sepolia 走测试网端点 + chainId）。
  EthRpcClient get _client => _rpc ??= rpcClientForChain(widget.coin.chain);

  @override
  void initState() {
    super.initState();
    _refreshBalance();
  }

  Future<void> _refreshBalance() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      String display;
      if (_isBtc) {
        // BTC：blockstream/mempool 公共 API（segwit 地址查，legacy 同钱包）
        final sats = await fetchBtcBalanceSats(_btc.segwitAddress);
        display = satoshiToBtcString(sats);
      } else if (_isTon) {
        // TON：toncenter v2（主网/测试网端点按 chain 选）
        final nanoton = await fetchTonBalanceNanoton(
          _tonSelectedAddress,
          testnet: widget.coin.chain == 'ton-testnet',
        );
        display = nanotonToTonString(nanoton);
      } else if (_isToken) {
        // 合约代币：balanceOf（最小单位）→ 按 decimals 换算显示
        final raw = await _client.getTokenBalance(widget.coin.contractAddress!, _address);
        display = formatTokenAmount(raw, widget.coin.decimals);
      } else {
        // 原生币（ETH）：getBalance
        final wei = await _client.getBalance(_address);
        display = wei.getInWei.toEtherString();
      }
      if (!mounted) return;
      setState(() => _balance = display);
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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 标题行：币种名居中 + 右上关闭钮（einz 弹层同款）
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none, // 关闭钮上移 10px 后不被 Stack 裁掉
              children: [
                Center(
                  child: Text(widget.coin.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 16)),
                ),
                const Positioned(
                  right: -10,
                  top: -10,
                  child: SheetCloseButton(),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 余额：大字 + 币种符号；旁有刷新小钮
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _balance,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                      const SizedBox(width: 4),
                      Text(widget.coin.symbol,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(color: colors.onSurfaceVariant)),
                      IconButton(
                        onPressed: _loading ? null : _refreshBalance,
                        icon: const Icon(Icons.refresh, size: 20),
                      ),
                    ],
                  ),
                  if (_error != null)
                    Center(
                        child: Text(_error!,
                            style: const TextStyle(color: Colors.red))),
                  const SizedBox(height: 24),
                  // 收款地址（SelectableText 长按可复制）。BTC/TON 有多格式：
                  // 顶部 SegmentedButton 切换（BTC 默认 bc1 费率低；TON 默认
                  // UQ/0Q 钱包同款，raw/EQ/kQ 供不同服务要求）
                  if (_isBtc)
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
                        onSelectionChanged: (s) =>
                            setState(() => _btcAddressType = s.first),
                      ),
                    )
                  else if (_isTon)
                    Center(
                      child: SegmentedButton<int>(
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: _tonAddressFormats
                            .map((f) => ButtonSegment(
                                  value: _tonAddressFormats.indexOf(f),
                                  label: Text(f.$1),
                                ))
                            .toList(),
                        selected: {_tonAddressType},
                        onSelectionChanged: (s) =>
                            setState(() => _tonAddressType = s.first),
                      ),
                    )
                  else
                    Text(AppLocalizations.of(context)!.assetPageReceiveAddress,
                        style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  SelectableText(
                      _isBtc
                          ? _btcAddress
                          : (_isTon ? _tonSelectedAddress : _address),
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      FilledButton.icon(
                        onPressed: _showReceive,
                        icon: const Icon(Icons.qr_code),
                        label:
                            Text(AppLocalizations.of(context)!.assetPageReceive),
                      ),
                      // BTC/TON 转账未上线（BTC 需 PSBT 构造、TON 需 V4R2 消息
                      // 签名，均分两步后续做）：占位提示，不进转账弹窗
                      FilledButton.icon(
                        onPressed: (_isBtc || _isTon)
                            ? () => ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(l10n.assetPageBtcTransferSoon)),
                                )
                            : _showSendDialog,
                        icon: const Icon(Icons.send),
                        label:
                            Text(AppLocalizations.of(context)!.assetPageTransfer),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 收款弹窗：收款地址二维码（chat_page._InviteQrCode 同款方案：
  /// QrCode+QrPainter，避开 QrImageView 的 LayoutBuilder/固有尺寸坑）。
  /// BTC/TON 用当前选中的地址格式。
  void _showReceive() {
    final address =
        _isBtc ? _btcAddress : (_isTon ? _tonSelectedAddress : _address);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.assetPageReceiveAddress),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200,
              child: CustomPaint(
                painter: QrPainter.withQr(
                  qr: QrCode.fromData(
                    data: address,
                    errorCorrectLevel: QrErrorCorrectLevel.L,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(address),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)!.close),
          ),
        ],
      ),
    );
  }

  /// 转账弹窗：收款地址 + 金额，广播成功后刷新余额。
  /// 原生币与代币按 [_isToken] 分路径：代币走合约 transfer。
  void _showSendDialog() {
    final l10n = AppLocalizations.of(context)!;
    final toController = TextEditingController();
    final amountController = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
            left: 24,
            right: 24,
            top: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.assetPageTransfer,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: toController,
              decoration:
                  InputDecoration(labelText: l10n.assetPageReceiveAddressLabel),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l10n.assetPageAmountLabel),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                try {
                  final toHex = toController.text.trim();
                  final hash = _isToken
                      ? await _client.sendTokenTransfer(
                          wallet: deriveEthereumCredentials(
                              widget.account.mnemonic),
                          contractHex: widget.coin.contractAddress!,
                          toHex: toHex,
                          amount: _parseAmount(amountController.text,
                              widget.coin.decimals),
                        )
                      : await _client.sendTransfer(
                          wallet: deriveEthereumCredentials(
                              widget.account.mnemonic),
                          toHex: toHex,
                          amountWei: WeiFormatting.fromEtherString(
                              amountController.text),
                        );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(
                            l10n.assetPageBroadcast('${hash.substring(0, 20)}…'))),
                  );
                  _refreshBalance();
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.assetPageTransferFailed('$e'))),
                  );
                }
              },
              child: Text(l10n.assetPageSend),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

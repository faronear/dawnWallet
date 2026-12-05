/// 币种弹层（2026-12-05）：点击资产页的币种卡，从底部弹出（einz 弹层同款：
/// 标题行 + 右上关闭钮）。内容 = 余额、收款地址、收款/转账入口。
///
/// 交易明细暂未实现（公共 RPC 拉不到历史交易，后续接浏览器 API 或本地落库）。
library;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sheet_close_button.dart';
import 'rpc_client.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';

/// 弹出币种弹层。
Future<void> showCoinSheet(
  BuildContext context, {
  required WalletAccount account,
  String coinSymbol = 'ETH',
  String coinName = 'Ethereum',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: _CoinSheetBody(
        account: account,
        coinSymbol: coinSymbol,
        coinName: coinName,
      ),
    ),
  );
}

class _CoinSheetBody extends StatefulWidget {
  const _CoinSheetBody({
    required this.account,
    required this.coinSymbol,
    required this.coinName,
  });

  final WalletAccount account;
  final String coinSymbol;
  final String coinName;

  @override
  State<_CoinSheetBody> createState() => _CoinSheetBodyState();
}

class _CoinSheetBodyState extends State<_CoinSheetBody> {
  EthRpcClient? _rpc;
  String _balance = '...';
  bool _loading = false;
  String? _error;

  /// 默认卡号地址（BIP44 index 0）。
  String get _address => deriveEthereumAddress(widget.account.mnemonic, index: 0);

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
      final wei = await (_rpc ??= EthRpcClient()).getBalance(_address);
      if (!mounted) return;
      setState(() => _balance = wei.getInWei.toEtherString());
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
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
              children: [
                Center(
                  child: Text(widget.coinName,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 16)),
                ),
                Positioned(
                  right: 0,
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
                      Text(widget.coinSymbol,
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
                  // 收款地址（SelectableText 长按可复制）
                  Text(AppLocalizations.of(context)!.assetPageReceiveAddress,
                      style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  SelectableText(_address,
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
                      FilledButton.icon(
                        onPressed: _showSendDialog,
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
  void _showReceive() {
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
                    data: _address,
                    errorCorrectLevel: QrErrorCorrectLevel.L,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(_address),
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
                  final amountWei =
                      WeiFormatting.fromEtherString(amountController.text);
                  final wallet =
                      deriveEthereumCredentials(widget.account.mnemonic);
                  final hash = await (_rpc ??= EthRpcClient()).sendTransfer(
                    wallet: wallet,
                    toHex: toController.text.trim(),
                    amountWei: amountWei,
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

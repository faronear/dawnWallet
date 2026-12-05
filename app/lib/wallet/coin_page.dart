/// 币种专属页（2026-12-05）：一个账户下每个币种一张专属页面。
///
/// 结构（老板 2026-12-05 定）：账户首页（资产页）是币种卡片列表，点击卡片
/// 进入本页——大字余额 + 收款/转账入口。交易明细暂未实现（公共 RPC 拉不到
/// 历史交易，后续接浏览器 API 或本地落库）。
library;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../brand_logo.dart';
import '../l10n/app_localizations.dart';
import '../widgets/main_menu.dart';
import '../widgets/menu_scrim.dart';
import 'rpc_client.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';

/// 一个币种的专属页面（MVP 仅 Ethereum）。
class CoinPage extends StatefulWidget {
  const CoinPage({
    super.key,
    required this.account,
    this.coinSymbol = 'ETH',
    this.coinName = 'Ethereum',
  });

  final WalletAccount account;
  final String coinSymbol;
  final String coinName;

  @override
  State<CoinPage> createState() => _CoinPageState();
}

class _CoinPageState extends State<CoinPage> {
  EthRpcClient? _rpc;
  String _balance = '...';
  bool _loading = false;
  String? _error;
  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;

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
    // 整个 Scaffold 包进蒙版：菜单弹出时连 AppBar 一起变暗（einz 1e09358b 同款）
    return MenuScrim(
      visible: _menuOpen,
      child: Scaffold(
        appBar: AppBar(
          // 继承账户首页顶栏：Logo + 账户名称 + 主菜单（老板 2026-12-05）
          titleSpacing: 0,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandLogo(),
              const SizedBox(width: 6),
              Flexible(
                child: Text(widget.account.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          actions: [
            WalletMainMenuButton(
              showPin: true,
              onOpened: () => setState(() => _menuOpen = true),
              onCanceled: () => setState(() => _menuOpen = false),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refreshBalance,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              // 币种行：左侧币种名，右侧「返回账户」按钮（老板 2026-12-05）
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    child: Text(
                      widget.coinSymbol.substring(0, 1),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onPrimaryContainer),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.coinSymbol,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(widget.coinName,
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                    ],
                  ),
                  const Spacer(),
                  // 返回账户：回到账户首页（资产页）
                  TextButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: Text(AppLocalizations.of(context)!.coinPageBackToAccount),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Center(
                child: Column(
                  children: [
                    Text(
                      _balance,
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                    const SizedBox(height: 8),
                    // 收款地址（缩略）：点开收款弹层看二维码
                    Text(_address,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                  ],
                ),
              ),
              if (_error != null)
                Center(
                    child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                )),
              const SizedBox(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  FilledButton.icon(
                    onPressed: _showReceive,
                    icon: const Icon(Icons.qr_code),
                    label: Text(AppLocalizations.of(context)!.assetPageReceive),
                  ),
                  FilledButton.icon(
                    onPressed: _showSendDialog,
                    icon: const Icon(Icons.send),
                    label: Text(AppLocalizations.of(context)!.assetPageTransfer),
                  ),
                ],
              ),
            ],
          ),
        ),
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
                            l10n.assetPageBroadcast(
                                '${hash.substring(0, 20)}…'))),
                  );
                  _refreshBalance();
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(l10n.assetPageTransferFailed('$e'))),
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

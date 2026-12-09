/// 添加币种弹窗（老板 2026-12-05，2026-12-08 扩展宿主链）：选宿主链 +
/// 输入合约地址。EVM 链读 ERC-20 的 symbol/decimals；TON 链读 jetton master
/// 的链上/URI 元数据。提交后存入全局共享币种列表（WalletCoinStore）。
/// 地址非法/合约读取失败 → 红字提示，不发半成品数据。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/sheet_metrics.dart';
import 'jetton_client.dart';
import 'rpc_client.dart';
import 'wallet_coin_store.dart';

/// 可作为合约代币宿主的链（原生币 BTC 不在此列）。
const List<String> addCoinChains = [
  'ethereum',
  'sepolia',
  'polygon',
  'polygon-amoy',
  'ton',
  'ton-testnet',
];

/// 添加币种弹窗。
class AddCoinDialog extends StatefulWidget {
  const AddCoinDialog({super.key});

  @override
  State<AddCoinDialog> createState() => _AddCoinDialogState();
}

class _AddCoinDialogState extends State<AddCoinDialog> {
  final _contractCtrl = TextEditingController();
  String _chain = 'ethereum';
  bool _busy = false;
  String? _error;

  static final _addressRegExp = RegExp(r'^0x[0-9a-fA-F]{40}$');

  bool get _isTon => _chain == 'ton' || _chain == 'ton-testnet';

  @override
  void dispose() {
    _contractCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final addr = _contractCtrl.text.trim();
    if (addr.isEmpty) {
      setState(() => _error = l10n.addCoinInvalidAddress);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    // 合约地址统一规范化：EVM 必须 0x40hex；TON 接受 UQ/EQ/0Q/kQ/raw，
    // 存 raw 供余额查询复用（同一账户哈希，写法不同）。
    String contractAddress = addr;
    if (_isTon) {
      try {
        contractAddress = TonJettonClient(testnet: _chain == 'ton-testnet')
            .normalizeMasterAddress(addr);
      } catch (_) {
        setState(() {
          _busy = false;
          _error = l10n.addCoinInvalidAddress;
        });
        return;
      }
    } else if (!_addressRegExp.hasMatch(addr)) {
      setState(() {
        _busy = false;
        _error = l10n.addCoinInvalidAddress;
      });
      return;
    }

    EthRpcClient? rpc;
    try {
      final String symbol;
      final String name;
      final int decimals;
      JettonMetadata? meta;
      if (_isTon) {
        final jetton = TonJettonClient(testnet: _chain == 'ton-testnet');
        try {
          meta = await jetton.fetchMetadata(contractAddress);
        } finally {
          jetton.dispose();
        }
        symbol = meta.symbol;
        name = meta.name ?? symbol; // name 缺失兜底用 symbol
        decimals = meta.decimals;
      } else {
        rpc = rpcClientForChain(_chain);
        // 从合约读取 name/symbol/decimals 自动补全（读取失败 = 地址无效/非 ERC-20）；
        // name 非必需（老合约可能没实现），缺失兜底用 symbol
        symbol = await rpc.getTokenSymbol(addr);
        name = await rpc.getTokenName(addr) ?? symbol;
        decimals = await rpc.getTokenDecimals(addr);
      }
      final added = await WalletCoinStore.addToken(WalletCoin(
        chain: _chain,
        symbol: symbol,
        name: name,
        custom: true,
        contractAddress: contractAddress,
        decimals: decimals,
      ));
      if (!mounted) return;
      // 同链同合约地址已存在：红字提示、弹窗不关闭（老板 2026-12-09，
      // 此前静默关闭让用户以为添加成功）
      if (!added) {
        setState(() {
          _busy = false;
          _error = l10n.addCoinDuplicate;
        });
        return;
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = l10n.setPinDialogSetupFailed('$e'));
    } finally {
      rpc?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // 弹窗宽度（老板 2026-12-06：合约地址 42 字符要一行放得下；同日二修：
    // 去掉 600 断点的 minWidth 突变——拉伸时弹窗曾猛跳一格）：
    // insetPadding 水平 40（Dialog 默认两侧留白）；minWidth 连续跟随可用宽
    // （窄窗吃满 → 360~480 平滑变宽 → 480 封顶，与最大弹层同宽），
    // 全程单调连续无跳变。
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = (screenWidth - 2 * kSheetInsetH)
        .clamp(kSheetMinWidth, kSheetMaxWidth);
    return AlertDialog(
      insetPadding:
          const EdgeInsets.symmetric(horizontal: kSheetInsetH, vertical: 24),
      constraints: BoxConstraints(
          minWidth: dialogWidth, maxWidth: kSheetMaxWidth),
      title: Text(l10n.assetPageAddCoin),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 宿主链：EVM 各主/测试网 + TON 各主/测试网（老板 2026-12-08）
          DropdownButtonFormField<String>(
            initialValue: _chain,
            decoration: InputDecoration(labelText: l10n.addCoinChainLabel),
            items: [
              for (final chain in addCoinChains)
                DropdownMenuItem(
                  value: chain,
                  child: Text(chainDisplayName(chain)),
                ),
            ],
            onChanged: (value) => value == null
                ? null
                : setState(() {
                    _chain = value;
                    _error = null;
                  }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contractCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: _isTon
                  ? l10n.addCoinJettonAddressLabel
                  : l10n.addCoinContractLabel,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          // 与 Save 按钮同尺寸（dialogKeyboardFocusStyle 统一几何，
          // 老板 2026-12-09：Cancel 不要一小一大）
          style: dialogKeyboardFocusStyle(TextButton.styleFrom(
            minimumSize: const Size(64, 50),
          )),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
          child: Text(l10n.assetPageSave),
        ),
      ],
    );
  }
}

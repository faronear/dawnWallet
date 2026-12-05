/// 添加币种弹窗（老板 2026-12-05）：选宿主链（MVP 仅以太坊）+ 输入合约地址。
///
/// 提交时从合约读取 symbol/decimals 自动补全币种信息，存入全局共享币种列表
///（WalletCoinStore）。地址非法/合约读取失败 → 红字提示，不发半成品数据。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'rpc_client.dart';
import 'wallet_coin_store.dart';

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

  @override
  void dispose() {
    _contractCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final addr = _contractCtrl.text.trim();
    if (!_addressRegExp.hasMatch(addr)) {
      setState(() => _error = l10n.addCoinInvalidAddress);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rpc = EthRpcClient();
      // 从合约读取 symbol/decimals 自动补全（读取失败 = 合约地址无效/非 ERC-20）
      final symbol = await rpc.getTokenSymbol(addr);
      final decimals = await rpc.getTokenDecimals(addr);
      await WalletCoinStore.addToken(WalletCoin(
        chain: _chain,
        symbol: symbol,
        name: symbol,
        custom: true,
        contractAddress: addr,
        decimals: decimals,
      ));
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = l10n.setPinDialogSetupFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.assetPageAddCoin),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 宿主链：MVP 仅以太坊（下拉留位，后续加链在这里扩展）
          DropdownButtonFormField<String>(
            initialValue: _chain,
            decoration: InputDecoration(labelText: l10n.addCoinChainLabel),
            items: const [
              DropdownMenuItem(value: 'ethereum', child: Text('Ethereum')),
            ],
            onChanged: (value) =>
                value == null ? null : setState(() => _chain = value),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contractCtrl,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.addCoinContractLabel),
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
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(l10n.assetPageSave),
        ),
      ],
    );
  }
}

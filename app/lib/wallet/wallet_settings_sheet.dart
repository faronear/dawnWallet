/// 账户设置弹层（老板 2026-12-05）：标题 = 账户名称；中间 = 币种列表
/// （显示开关 + 上下拖拽排序）；底部 = 提交按钮。**提交才生效**，
/// 关闭（下滑/点关闭钮）即取消本轮改动。
///
/// 排序与显示开关都是全局币种列表的属性（所有账户共享），但"是否隐藏"
/// 的开关状态随账户持久化（WalletAccount.hiddenCoins，存 Keychain）。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sheet_close_button.dart';
import 'wallet_coin_store.dart';
import 'wallet_store.dart';

/// 弹出账户设置弹层。
Future<void> showWalletSettingsSheet(
  BuildContext context, {
  required WalletAccount account,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: _SettingsSheetBody(account: account),
    ),
  );
}

class _SettingsSheetBody extends StatefulWidget {
  const _SettingsSheetBody({required this.account});

  final WalletAccount account;

  @override
  State<_SettingsSheetBody> createState() => _SettingsSheetBodyState();
}

class _SettingsSheetBodyState extends State<_SettingsSheetBody> {
  List<WalletCoin> _coins = WalletCoinStore.builtinCoins;
  Set<String> _hidden = {};
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final coins = await WalletCoinStore.loadCoins();
    if (!mounted) return;
    setState(() {
      _coins = coins;
      _hidden = widget.account.hiddenCoins.toSet();
      _loaded = true;
    });
  }

  /// 提交：排序存全局（WalletCoinStore），隐藏集合存账户（Keychain）。
  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _saving = true);
    await WalletCoinStore.saveOrder(_coins);
    final updated = WalletAccount(
      id: widget.account.id,
      name: widget.account.name,
      mnemonic: widget.account.mnemonic,
      nextIndex: widget.account.nextIndex,
      passphrase: widget.account.passphrase,
      hiddenCoins: _hidden.toList(),
      createdAt: widget.account.createdAt,
    );
    await WalletStore.saveAccount(updated);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom * 0.5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 标题行：账户名称居中 + 右上关闭钮（einz 弹层同款）
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(widget.account.name,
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
            // 币种列表：显示开关 + 上下拖拽排序（限高，币种多时可滚动）
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.5),
                child: !_loaded
                    ? const Center(
                        child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2)))
                    : ReorderableListView(
                        shrinkWrap: true,
                        // 仅拖拽把手可拖（开关点击不受干扰）
                        buildDefaultDragHandles: false,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          for (final coin in _coins)
                            _coinRow(coin, colors),
                        ],
                        onReorderItem: (oldIndex, newIndex) => setState(() {
                          final coin = _coins.removeAt(oldIndex);
                          _coins.insert(newIndex, coin);
                        }),
                      ),
              ),
            ),
            // 底部提交按钮
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(AppLocalizations.of(context)!.assetPageSave),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 币种行：拖拽把手 + 币种名（含宿主链）+ 显示开关。
  Widget _coinRow(WalletCoin coin, ColorScheme colors) {
    return Container(
      key: ValueKey(coin.key),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          // 拖拽把手（长按/按住拖动）
          ReorderableDragStartListener(
            index: _coins.indexOf(coin),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child:
                  Icon(Icons.drag_indicator, size: 20, color: colors.outline),
            ),
          ),
          Expanded(
            child: Text(
              '${coin.symbol} / ${chainDisplayName(coin.chain)}',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          // 显示开关：开=在资产列表显示
          Switch(
            value: !_hidden.contains(coin.key),
            onChanged: (visible) => setState(() =>
                visible ? _hidden.remove(coin.key) : _hidden.add(coin.key)),
          ),
        ],
      ),
    );
  }
}

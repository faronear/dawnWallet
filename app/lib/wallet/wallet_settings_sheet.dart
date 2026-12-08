/// 账户设置弹层（老板 2026-12-05）：标题 = 账户名称；中间 = 币种列表
/// （显示开关 + 上下拖拽排序 + 「添加币种」入口）；底部 = 提交按钮。
/// **提交才生效**，关闭（下滑/点关闭钮）即取消本轮改动。
///
/// 排序与显示开关都是全局币种列表的属性（所有账户共享），但"是否隐藏"
/// 的开关状态随账户持久化（WalletAccount.hiddenCoins，存 Keychain）。
///
/// 「添加币种」不走提交：立即存入 WalletCoinStore（与显示/排序的"提交才生效"
/// 不同——添加动作本身是明确的单步操作），提交时把新币种一并纳入排序/显示编辑。
/// 添加成功通过 [onCoinAdded] 通知调用方刷新资产页。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/brand_tokens.dart';
import '../widgets/sheet_close_button.dart';
import 'add_coin_dialog.dart';
import 'wallet_coin_store.dart';
import 'wallet_store.dart';

/// 弹出账户设置弹层。[onCoinAdded]：添加币种成功后回调（刷新资产页用）。
Future<void> showWalletSettingsSheet(
  BuildContext context, {
  required WalletAccount account,
  VoidCallback? onCoinAdded,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // 弹层背景白色（老板 2026-12-06：与币种卡片交换层级——白弹层托浅灰卡）
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: _SettingsSheetBody(account: account, onCoinAdded: onCoinAdded),
    ),
  );
}

class _SettingsSheetBody extends StatefulWidget {
  const _SettingsSheetBody({required this.account, this.onCoinAdded});

  final WalletAccount account;
  final VoidCallback? onCoinAdded;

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

  /// 「添加币种」：弹添加弹窗，成功后立即重载列表（新币种进入排序/显示编辑）
  /// 并通过 [onCoinAdded] 通知调用方。
  Future<void> _showAddCoin() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const AddCoinDialog(),
    );
    if (ok != true || !mounted) return;
    widget.onCoinAdded?.call();
    final coins = await WalletCoinStore.loadCoins();
    if (!mounted) return;
    setState(() => _coins = coins);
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
                clipBehavior: Clip.none, // 关闭钮上移 10px 后不被 Stack 裁掉
                children: [
                  Center(
                    child: Text(widget.account.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 16)),
                  ),
                  Positioned(
                    right: -10,
                    top: -10,
                    child: SheetCloseButton(),
                  ),
                ],
              ),
            ),
            // 标题下的操作说明（账户弹层同款节奏；老板 2026-12-06：居中）
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                AppLocalizations.of(context)!.assetPageCoinsSettingsHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.outline),
              ),
            ),
            // 「添加币种」入口：立即弹添加弹窗（不走提交，见文件头注释）。
            // 放列表上方（老板 2026-12-08：新增币默认排列表最前，入口跟随）
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextButton.icon(
                onPressed: _showAddCoin,
                icon: const Icon(Icons.add, size: 18),
                label: Text(AppLocalizations.of(context)!.assetPageAddCoin),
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
                        // 拖拽浮起时只抬卡片本体，不抬卡片下方 8px 的透明间距
                        //（否则那条间距露出弹层白底，看着像一张白边跟着浮起）
                        //（与账户列表同款修复，老板 2026-12-07）
                        proxyDecorator: (child, index, animation) {
                          // 按 child 自带 key 找币种，别用 index——松手动画期间
                          // _coins 已按新顺序 setState，index 会指到别的币种
                          Widget decorated = child;
                          if (child is ReorderableDragStartListener &&
                              child.child is Container &&
                              (child.child as Container).key
                                  is ValueKey<String>) {
                            final coinKey =
                                (child.child as Container).key as ValueKey<String>;
                            for (final coin in _coins) {
                              if (coin.key == coinKey.value) {
                                decorated =
                                    _coinRow(coin, colors, margin: EdgeInsets.zero);
                                break;
                              }
                            }
                          }
                          return Material(
                            type: MaterialType.transparency,
                            child: decorated,
                          );
                        },
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          for (var i = 0; i < _coins.length; i++)
                            // 整卡按住即拖（与账户列表同款）；把手区同包无冲突
                            //（内层 listener 先命中）；显示开关在拖拽监听之外，
                            // 点击不受干扰
                            ReorderableDragStartListener(
                              key: ValueKey(_coins[i].key),
                              index: i,
                              child: _coinRow(_coins[i], colors),
                            ),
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
  Widget _coinRow(WalletCoin coin, ColorScheme colors,
      {EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 8)}) {
    return Container(
      key: ValueKey(coin.key),
      margin: margin,
      decoration: BoxDecoration(
        // 卡片底色 = 原弹层背景色 surfaceContainerLow（老板 2026-12-06：
        // 弹层换白后卡片改用这档浅蓝白，白卡浅灰底层次反转）
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      // 整卡可拖：悬停/点按显示抓手光标（老板 2026-12-07）。MouseRegion 包在
      // Container 内部，保持 Container 仍是 ReorderableDragStartListener 的
      // 直接 child——proxyDecorator 靠它按 key 找币种重建无间距浮起副本
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Row(
          children: [
            // 拖拽把手图标（纯视觉提示；拖由整卡外层 ReorderableDragStartListener
            // 承接——嵌套两个 drag listener 会让内层截获手势，故这里不再包）
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child:
                  Icon(Icons.drag_indicator, size: 20, color: colors.outline),
            ),
            Expanded(
              child: Text(
                '${coin.symbol} @ ${chainDisplayName(coin.chain)}',
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            // 显示开关：开=在资产列表显示。开启态轨道用电光蓝（品牌主色同源常量；
            // 只染 track 不动 thumb——2026-12-06 全局 switchTheme 试验过整块实心
            // 发紫被否决，开关保持 Material 形态）
            Switch(
              value: !_hidden.contains(coin.key),
              trackColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? BrandTokens.activeColor
                      : null),
              onChanged: (visible) => setState(() =>
                  visible ? _hidden.remove(coin.key) : _hidden.add(coin.key)),
            ),
          ],
        ),
      ),
    );
  }
}

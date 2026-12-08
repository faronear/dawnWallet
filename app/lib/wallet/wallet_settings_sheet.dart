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

  /// 拖拽排序进行中（长按已激发）：行光标从 grab 换 grabbing，
  /// 松手还原（老板 2026-12-08）。
  bool _dragActive = false;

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
            // 币种列表：显示开关 + 上下拖拽排序（限高，币种多时可滚动）。
            // 自绘拖拽（DragTarget + LongPressDraggable，与钱包卡同款）：
            // 长按 150ms 激发、拖经实时挪位、光标全程可控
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
                    // 外层 MouseRegion 包住整个列表区（含行间空隙）：
                    // 拖拽进行中全程握拳（einz d31b0cbd 同款）；
                    // 非拖拽时 defer，回退各行的 grab
                    : MouseRegion(
                        cursor: _dragActive
                            ? SystemMouseCursors.grabbing
                            : MouseCursor.defer,
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _coins.length,
                          itemBuilder: (context, i) => DragTarget<String>(
                            onWillAcceptWithDetails: (details) =>
                                details.data != _coins[i].key,
                            onAcceptWithDetails: (details) {
                              final fromId = details.data;
                              final from =
                                  _coins.indexWhere((c) => c.key == fromId);
                              if (from < 0 || from == i) return;
                              setState(() {
                                final moved = _coins.removeAt(from);
                                _coins.insert(i, moved);
                              });
                            },
                            builder: (context, candidate, rejected) {
                              final coin = _coins[i];
                              // 拖影按实际行宽 0.9 倍 + 浮起阴影（老板
                              // 2026-12-08：激发拖拽要有缩放变化提示）
                              return LayoutBuilder(builder: (context, box) {
                                // 拖拽悬停盖住的卡变灰（与钱包列表同款）
                                final covered = candidate.isNotEmpty;
                                return LongPressDraggable<String>(
                                data: coin.key,
                                delay: const Duration(milliseconds: 150),
                                onDragStarted: () =>
                                    setState(() => _dragActive = true),
                                onDragEnd: (_) =>
                                    setState(() => _dragActive = false),
                                onDraggableCanceled: (_, _) =>
                                    setState(() => _dragActive = false),
                                feedback: MouseRegion(
                                  cursor: SystemMouseCursors.grabbing,
                                  child: Material(
                                    elevation: 6,
                                    borderRadius: BorderRadius.circular(14),
                                    child: SizedBox(
                                      width: box.biggest.width * 0.9,
                                      child: _coinRow(coin, colors,
                                          margin: EdgeInsets.zero),
                                    ),
                                  ),
                                ),
                                // 原卡拖拽期间完全消失，只留缩小的拖影
                                //（老板 2026-12-08：比变灰更自然）；占位
                                // 保留原尺寸，行高不跳
                                childWhenDragging: Opacity(
                                    opacity: 0, child: _coinRow(coin, colors)),
                                child: Opacity(
                                  opacity: covered ? 0.35 : 1,
                                  child: _coinRow(coin, colors),
                                ),
                              );
                              });
                            },
                          ),
                        ),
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

  /// 币种行：与资产页币种余额卡几乎同款样式（图标 + symbol @ 链名 +
  /// 徽标配色，老板 2026-12-08），差异仅：不显示地址/余额，右侧放拖拽
  /// 把手和显示开关。
  Widget _coinRow(WalletCoin coin, ColorScheme colors,
      {EdgeInsetsGeometry margin = const EdgeInsets.only(bottom: 8)}) {
    // 配色与余额卡同规则：自添代币黑底白字（优先）> 测试网灰底 > 主题白卡
    final darkCard = coin.custom;
    return Container(
      key: ValueKey(coin.key),
      margin: margin,
      decoration: BoxDecoration(
        color: darkCard
            ? const Color(0xFF1B1B1F)
            : (coin.isTestnet ? const Color(0xFFD6DBE6) : colors.surfaceContainerLow),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: darkCard
                ? Colors.white24
                : colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      // 整卡可拖：平时五指抓手（grab，老板 2026-12-08——本列表无单点操作），
      // 长按激发拖拽后换握拳（grabbing）直到松手。MouseRegion 包在
      // Container 内部，保持 Container 仍是 ReorderableDragStartListener 的
      // 直接 child——proxyDecorator 靠它按 key 找币种重建无间距浮起副本
      child: MouseRegion(
        cursor: _dragActive
            ? SystemMouseCursors.grabbing
            : SystemMouseCursors.grab,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              // 左侧图标：官方图标（预置币）/ 首字母头像（自添），余额卡同款
              if (coin.iconAsset != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    coin.iconAsset!,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _letterAvatar(coin, colors, darkCard),
                  ),
                )
              else
                _letterAvatar(coin, colors, darkCard),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Text(coin.symbol,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: darkCard ? Colors.white : colors.onSurface)),
                    // @ 链名小字（余额卡同款：链名并入首行）
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text('@ ${chainDisplayName(coin.chain)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              color: darkCard
                                  ? Colors.white70
                                  : colors.onSurfaceVariant)),
                    ),
                    // 测试/合约徽标：余额卡同款（琥珀=测试、青=合约）；
                    // 黑底卡上加深底色、文字改白（浅底配色在黑上看不清）
                    if (coin.isTestnet) ...[
                      const SizedBox(width: 6),
                      _coinBadge(context,
                          AppLocalizations.of(context)!.assetPageTestnetBadge,
                          colors: colors,
                          contract: false,
                          darkCard: darkCard),
                    ],
                    if (coin.contractAddress != null) ...[
                      const SizedBox(width: 6),
                      _coinBadge(context,
                          AppLocalizations.of(context)!.assetPageContractBadge,
                          colors: colors,
                          contract: true,
                          darkCard: darkCard),
                    ],
                  ],
                ),
              ),
              // 拖拽把手（纯视觉提示；拖由整卡外层 ReorderableDragStartListener
              // 承接——嵌套两个 drag listener 会让内层截获手势，故这里不再包）
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(Icons.drag_indicator,
                    size: 20,
                    color: darkCard ? Colors.white70 : colors.outline),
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
      ),
    );
  }

  /// 测试/合约小徽标：与资产页余额卡 _coinBadge 完全同款（含黑底变体）——
  /// 测试琥珀系、合约品牌青系；黑底卡浅琥珀/浅青字（老板 2026-12-08：
  /// 与余额卡保持统一，不另造白色方案）。
  Widget _coinBadge(BuildContext context, String label,
      {required ColorScheme colors,
      required bool contract,
      bool darkCard = false}) {
    final bg = contract
        ? colors.tertiary.withValues(alpha: darkCard ? 0.16 : 0.15)
        : const Color(0xFFFFB930).withValues(alpha: 0.18);
    final fg = darkCard
        ? (contract ? const Color(0xFF7ED4DE) : const Color(0xFFFFD98A))
        : (contract ? colors.onTertiaryContainer : const Color(0xFF8A5A00));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w600, color: fg)),
    );
  }

  /// 无官方图标的币种（用户自添代币）回退：币种名首字母圆形头像（余额卡同款）。
  Widget _letterAvatar(WalletCoin coin, ColorScheme colors, bool darkCard) =>
      CircleAvatar(
        radius: 20,
        backgroundColor: darkCard
            ? Colors.white.withValues(alpha: 0.18)
            : colors.primaryContainer,
        child: Text(
          coin.symbol.substring(0, 1),
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: darkCard ? Colors.white : colors.onPrimaryContainer),
        ),
      );
}

/// 添加币种弹窗（老板 2026-12-05，2026-12-08 扩展宿主链）：选宿主链 +
/// 输入合约地址。EVM 链读 ERC-20 的 symbol/decimals；TON 链读 jetton master
/// 的链上/URI 元数据。提交后存入全局共享币种列表（WalletCoinStore）。
/// 地址非法/合约读取失败 → 红字提示，不发半成品数据。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/type_tokens.dart';
import '../widgets/busy_button.dart';
import '../widgets/cancel_button.dart';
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
  const AddCoinDialog({super.key, this.chains = addCoinChains});

  /// 可选的宿主链，默认全部。TON 原生助记词账户只传 TON 系——否则能添加
  /// 一条永远不会显示的 EVM 代币，用户会以为添加失败（2026-12-13 评审 P2）。
  final List<String> chains;

  @override
  State<AddCoinDialog> createState() => _AddCoinDialogState();
}

class _AddCoinDialogState extends State<AddCoinDialog> {
  final _contractCtrl = TextEditingController();
  late String _chain = widget.chains.first;
  bool _busy = false;
  String? _error;

  static final _addressRegExp = RegExp(r'^0x[0-9a-fA-F]{40}$');

  bool get _isTon => _chain == 'ton' || _chain == 'ton-testnet';

  @override
  void dispose() {
    _contractCtrl.dispose();
    super.dispose();
  }

  /// 宿主链选项标签（老板 2026-12-12）：直接做进弹窗正文（原先是只读框 +
  /// 点开选链弹层，多一步还多层），流式排列（Wrap）；当前选中链用主题蓝底
  /// 白字高亮，点选即换。
  Widget _chainChips() {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final chain in widget.chains)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() {
              _chain = chain;
              _error = null;
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: chain == _chain
                    ? const Color(0xFF2271F7)
                    : Colors.black.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                chainDisplayName(chain),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: chain == _chain
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: chain == _chain ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ),
      ],
    );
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
      final added = await WalletCoinStore.addToken(
        WalletCoin(
          chain: _chain,
          symbol: symbol,
          name: name,
          custom: true,
          contractAddress: contractAddress,
          decimals: decimals,
        ),
      );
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
    final dialogWidth = (screenWidth - 2 * kSheetInsetH).clamp(
      kSheetMinWidth,
      kSheetMaxWidth,
    );
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: kSheetInsetH,
        vertical: 24,
      ),
      constraints: BoxConstraints(
        minWidth: dialogWidth,
        maxWidth: kSheetMaxWidth,
      ),
      // 标题居中（老板 2026-12-11：与其他弹层标题居中统一）；titlePadding
      // 下边距 4，标题-备注间距与其他弹层统一收紧
      title: Center(child: Text(l10n.assetPageAddCoin)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 4),
      // M3 contentPadding 默认顶部 24，会把备注从标题推开；改为 0 让
      // 标题-备注贴紧（底部恢复 24 默认，供 actions 间距）
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      // 标题下备注（老板 2026-12-11）：与 option_picker 弹层同款——12px
      // outline 居中，表明归标题一组。
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              l10n.assetPageAddCoinNote,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ),
          // 备注（标题组）与表单之间拉开一档，分组更清楚（老板 2026-12-11：
          // 输入框浮动标签占掉视觉上沿，间距给到 24 才有分组感）
          const SizedBox(height: 24),
          // 合约地址在上（老板 2026-12-12），宿主链标签在下。EVM 各主/测试
          // 网 + TON 各主/测试网（老板 2026-12-08）。
          TextField(
            controller: _contractCtrl,
            autofocus: true,
            // 合约地址是 0x hex：等宽字体（老板 2026-12-11）
            style: monospaceStyle(Theme.of(context).textTheme.bodyLarge),
            decoration: InputDecoration(
              labelText: _isTon
                  ? l10n.addCoinJettonAddressLabel
                  : l10n.addCoinContractLabel,
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          // 宿主链：选项标签直接做进弹窗（老板 2026-12-12：删除点开弹层的
          // 中转步骤）
          // 宿主链：选项标签直接做进弹窗（老板 2026-12-12：删除点开弹层的
          // 中转步骤）。用 OutlineInputBorder 外框围起来，「宿主链」标签压
          // 在框线上——与合约地址输入框同一外框观感（老板 2026-12-12）
          InputDecorator(
            decoration: InputDecoration(
              labelText: l10n.addCoinChainLabel,
              border: const OutlineInputBorder(),
              // 白底与合约地址框一致（老板 2026-12-12：默认弹窗底色跟
              // outline 框色太接近，框线看不出）
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
            ),
            child: _chainChips(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: Colors.red, fontSize: 13),
            ),
          ],
        ],
      ),
      actions: [
        // 与设置锁屏码弹窗同款的灰底取消钮（老板 2026-12-12：原 64 宽
        // TextButton 比「保存」小太多）；样式叠 dialogKeyboardFocusStyle
        //（Esc/Tab 聚焦描边与弹窗其他按钮一致）
        CancelButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          style: dialogKeyboardFocusStyle(TextButton.styleFrom()),
        ),
        BusyFilledButton(
          busy: _busy,
          label: l10n.assetPageSave,
          onPressed: _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
        ),
      ],
    );
  }
}

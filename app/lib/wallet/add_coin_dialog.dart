/// 添加币种弹窗（老板 2026-12-05，2026-12-08 扩展宿主链）：选宿主链 +
/// 输入合约地址。EVM 链读 ERC-20 的 symbol/decimals；TON 链读 jetton master
/// 的链上/URI 元数据。提交后存入全局共享币种列表（WalletCoinStore）。
/// 地址非法/合约读取失败 → 红字提示，不发半成品数据。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/type_tokens.dart';
import '../widgets/busy_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/sheet_close_button.dart';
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

  /// 选链弹层（老板 2026-12-11）：每条链一个带背景色的文字标签，流式
  /// 排列（Wrap）；当前选中链用主题蓝底白字高亮。点选即回。
  Future<void> _pickChain() async {
    final l10n = AppLocalizations.of(context)!;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          // 上边距 14 与其他弹层标题行一致（关闭钮 -10 偏移后距顶 4px）
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 标题行：居中 + 左上关闭钮（其余弹层同款，老板 2026-12-11）
              Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Center(
                    child: Text(
                      l10n.addCoinChainLabel,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                  ),
                  const Positioned(
                    left: -10,
                    top: -10,
                    child: SheetCloseButton(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final chain in addCoinChains)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.pop(sheetContext, chain),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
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
                            color: chain == _chain
                                ? Colors.white
                                : Colors.black87,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _chain = picked;
      _error = null;
    });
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
          // 宿主链：改为只读输入框样式入口，点开弹层选链（老板 2026-12-11：
          // 原生下拉菜单太宽/不好看，弹层+链标签更美观）。EVM 各主/测试网 +
          // TON 各主/测试网（老板 2026-12-08）。
          GestureDetector(
            onTap: _pickChain,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: l10n.addCoinChainLabel,
                filled: true,
                fillColor: Colors.white,
                suffixIcon: const Icon(Icons.expand_more),
              ),
              child: Text(chainDisplayName(_chain)),
            ),
          ),
          const SizedBox(height: 12),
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

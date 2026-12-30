/// 添加币种弹窗（老板 2026-12-05，2026-12-08 扩展宿主链）：选宿主链 +
/// 输入合约地址。EVM 链读 ERC-20 的 symbol/decimals；TON 链读 jetton master
/// 的链上/URI 元数据。提交后存入全局共享币种列表（WalletCoinStore）。
/// 地址非法/合约读取失败 → 红字提示，不发半成品数据。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../theme/type_tokens.dart';
import '../widgets/busy_button.dart';
import '../widgets/cancel_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/clickable.dart';
import '../widgets/sheet_metrics.dart';
import 'jetton_client.dart';
import 'rpc_client.dart';
import 'solana_client.dart' show SolanaRpcClient, solanaRpcUrls;
import 'solana_core.dart' show isValidSolanaAddress;
import 'wallet_coin_store.dart';

/// 可作为合约代币宿主的链（原生币 BTC 不在此列）。
const List<String> addCoinChains = [
  'ethereum',
  'sepolia',
  'polygon',
  'polygon-amoy',
  'bsc',
  'ton',
  'ton-testnet',
  'solana',
  'solana-devnet',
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
  final _symbolCtrl = TextEditingController();
  // 空宿主链兜底：BTC 观察地址等场景过滤后可能为空，不能让 chains.first
  // 在 build 期抛 StateError（release 下会退化成不可关闭的灰屏）。
  late String _chain = widget.chains.isEmpty ? '' : widget.chains.first;
  bool _busy = false;
  String? _error;

  static final _addressRegExp = RegExp(r'^(?:0x)?[0-9a-fA-F]{40}$');

  bool get _isTon => _chain.startsWith('ton');

  bool get _isSolana => _chain.startsWith('solana');

  @override
  void dispose() {
    _contractCtrl.dispose();
    _symbolCtrl.dispose();
    super.dispose();
  }

  /// 从系统剪贴板读取文本覆盖合约地址框（老板 2026-12-19）：与转账对方
  /// 地址框的粘贴钮同款——一键写入，省去切到系统输入法长按菜单。空剪贴板
  /// 静默返回；粘贴同时清掉上一条错误提示（与点选宿主链一致）。
  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final value = data?.text?.trim();
    if (value == null || value.isEmpty || !mounted) return;
    setState(() {
      _contractCtrl.text = value;
      _error = null;
    });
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
          // 反馈走全 app 统一的 Clickable（老板 2026-12-30：桌面端要
          // 手型光标 + 悬停变色，裸 InkWell 两样都没有）
          Clickable(
            onTap: () => setState(() {
              _chain = chain;
              _error = null;
            }),
            borderRadius: BorderRadius.circular(10),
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
    if (widget.chains.isEmpty) return;
    final addr = _contractCtrl.text.trim();
    if (addr.isEmpty) {
      setState(() => _error = l10n.addCoinInvalidAddress);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    // 合约地址统一规范化：EVM 必须 40 位 hex（0x 前缀可选，校验后统一补上，
    // 老板 2026-12-19）；TON 接受 UQ/EQ/0Q/kQ/raw，存 raw 供余额查询复用
    //（同一账户哈希，写法不同）。
    String contractAddress = addr;
    if (_isSolana) {
      if (!isValidSolanaAddress(addr)) {
        setState(() {
          _busy = false;
          _error = l10n.addCoinInvalidAddress;
        });
        return;
      }
      final symbol = _symbolCtrl.text.trim().toUpperCase();
      if (symbol.isEmpty) {
        setState(() {
          _busy = false;
          // 专用错误句而非字段标签文案（评审 2026-12-26 #5）
          _error = l10n.addCoinTokenSymbolRequired;
        });
        return;
      }
      SolanaRpcClient? solanaClient;
      try {
        solanaClient = SolanaRpcClient(
          urls: solanaRpcUrls(_chain),
        );
        final decimals = await solanaClient.getMintDecimals(addr);
        // 与 EVM/TON 分支同口径：恶意/损坏 mint 的异常 decimals 会让
        // BigInt.pow 与金额换算失真，卡在 0..30（2026-12-20 全币种审计）
        if (decimals < 0 || decimals > 30) {
          throw FormatException('invalid token decimals: $decimals');
        }
        final added = await WalletCoinStore.addToken(
          WalletCoin(
            chain: _chain,
            symbol: symbol,
            name: symbol,
            custom: true,
            contractAddress: addr,
            decimals: decimals,
          ),
        );
        if (!mounted) return;
        if (!added) {
          setState(() => _error = l10n.addCoinDuplicate);
          return;
        }
        Navigator.pop(context, true);
        return;
      } catch (e) {
        // mint 地址无效 / RPC 全端点失败等：与 EVM/TON 分支同款兜底，
        // 不让异常静默吞掉（评审 2026-12-26 #1）
        if (!mounted) return;
        setState(() => _error = l10n.setPinDialogSetupFailed('$e'));
      } finally {
        solanaClient?.dispose();
        if (mounted) setState(() => _busy = false);
      }
    }
    if (_isTon) {
      try {
        contractAddress = TonJettonClient.normalizeMasterAddress(addr);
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
    } else if (!contractAddress.startsWith('0x')) {
      // 0x 前缀可选（与导入私钥同口径），存储前统一补上
      contractAddress = '0x$contractAddress';
    }

    EthRpcClient? rpc;
    try {
      final String symbol;
      final String name;
      final int decimals;
      JettonMetadata? meta;
      if (_isTon) {
        final jetton = TonJettonClient(testnet: isTestnetChain(_chain));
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
        // 统一用补过 0x 的 contractAddress：存储与取数同形，
        // 严格编码器下无前缀地址也能正常检测
        symbol = await rpc.getTokenSymbol(contractAddress);
        name = await rpc.getTokenName(contractAddress) ?? symbol;
        decimals = await rpc.getTokenDecimals(contractAddress);
      }
      // 异常 decimals 会让 amount 的 BigInt.pow 爆炸或余额显示失真——
      // EVM 合约和 jetton 元数据都可能是恶意/损坏的，统一卡在 0..30
      // （与 jetton 离线元数据的口径一致，老板 2026-12-20 全币种审计）。
      if (decimals < 0 || decimals > 30) {
        throw FormatException('invalid token decimals: $decimals');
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
      // 标题-备注贴紧。底部 24→12（老板 2026-12-19）：表单到最后一行输入框
      // 与 Cancel/Save 之间只隔这一档（M3 actionsPadding.top 为 0），
      // 原先 24 显得太空，收一半。
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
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
          // 备注（标题组）与表单之间的间距（老板 2026-12-11 定 24；
          // 2026-12-19 两次减半：24→12→6——合约地址与标题/备注本是一体信息，
          // 贴紧些更整体）
          const SizedBox(height: 6),
          // 合约地址在上（老板 2026-12-12），宿主链标签在下。EVM 各主/测试
          // 网 + TON 各主/测试网（老板 2026-12-08）。
          TextField(
            controller: _contractCtrl,
            autofocus: true,
            // 合约地址是 0x hex：等宽字体（老板 2026-12-11）
            style: monospaceStyle(Theme.of(context).textTheme.bodyLarge),
            decoration: InputDecoration(
              labelText: _isSolana
                  ? l10n.addCoinSolanaMintLabel
                  : _isTon
                  ? l10n.addCoinJettonAddressLabel
                  : l10n.addCoinContractLabel,
              filled: true,
              fillColor: Colors.white,
              // 右侧粘贴钮（老板 2026-12-19）：与转账对方地址框同款——
              // 一键读剪贴板写入，省去切到系统输入法的长按菜单。
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _PasteAction(
                  label: l10n.assetPagePasteAction,
                  onPressed: _pasteFromClipboard,
                ),
              ),
              // 只放开高度（图标下有小字标注，默认 48 不够）；不设 minWidth，
              // 让按钮按内容收宽贴右缘（同转账地址框的实测结论）。
              suffixIconConstraints: const BoxConstraints(minHeight: 48),
            ),
          ),
          if (_isSolana) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _symbolCtrl,
              decoration: InputDecoration(
                labelText: l10n.addCoinTokenSymbolLabel,
                filled: true,
                fillColor: Colors.white,
              ),
            ),
          ],
          const SizedBox(height: 8),
          // 宿主链：选项标签直接做进弹窗（老板 2026-12-12：删除点开弹层的
          // 中转步骤）。用 OutlineInputBorder 外框围起来，「宿主链」标签压
          // 在框线上——与合约地址输入框同一外框观感（老板 2026-12-12）
          //
          // 可上下滚动（老板 2026-12-19）：手机上链名换行成好几行，地址框
          // 一聚焦键盘弹出又压缩弹窗——原先死 Column 会把 Cancel/Save 顶到
          // 链名标签上、点不到。Flexible(loose) 让这块"排得下就贴着内容、
          // 排不下才内部滚"，键盘收起高度自动回弹；标题/地址框/按钮仍是
          // content 里的固定兄弟，不随滚（同 option_picker / 卡片网格的做法）。
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              // 顶部 8 留白（老板 2026-12-19）：OutlineInputBorder 的浮动标签
              // 有一半画在 InputDecorator 顶边之上（Flutter 的
              // outlinedFloatingY 是负值），滚动视图会把它裁掉——压缩一开始
              // 「Chain」标题就只剩下半截。这块 padding 在滚动视口内，给上半截
              // 留出空间；与上面 SizedBox 从 16 收到 8 相抵，总间距不变。
              padding: const EdgeInsets.only(top: 8),
              child: InputDecorator(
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
            ),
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
        // 与设置安全码弹窗同款的灰底取消钮（老板 2026-12-12：原 64 宽
        // TextButton 比「保存」小太多）；样式叠 dialogKeyboardFocusStyle
        //（Esc/Tab 聚焦描边与弹窗其他按钮一致）
        CancelButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          style: dialogKeyboardFocusStyle(TextButton.styleFrom()),
        ),
        BusyFilledButton(
          busy: _busy,
          label: l10n.assetPageSave,
          onPressed: widget.chains.isEmpty ? null : _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
        ),
      ],
    );
  }
}

/// 合约地址框右侧粘贴钮（老板 2026-12-19）：与转账对方地址框的
/// `_LabeledIconAction` 同款图标 + 小字标注，点击读系统剪贴板。
class _PasteAction extends StatelessWidget {
  const _PasteAction({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // 反馈走全 app 统一的 Clickable（2026-12-29 收编 HoverCapsuleAction）
    return Clickable(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 显式颜色：InputDecorator 报错时会把 IconTheme 染成 error，
            // 不写死颜色会让粘贴图标跟着变红（老板 2026-12-25）
            Icon(Icons.content_paste, size: 20,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

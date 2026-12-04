/// 资产页（2026-12-03，阶段2）——钱包 app 的主页。
///
/// 布局（todo.md）：
/// - 左上角 Logo 旁：可编辑账户名，点击弹层切换/添加账户（对应 einz 秘境列表弹层）
/// - 账户名下一行：区块链选择器（MVP 仅 Ethereum，UI 留位）
/// - 主体：默认卡号地址 + 余额 + 转账/收款入口
///
/// 数据：账户来自 WalletStore（Keychain），余额来自 EthRpcClient。
/// 只读展示 + 本地状态；出错给重试。
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../brand_logo.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/lock_timer.dart';
import '../l10n/app_localizations.dart';
import '../lock_page.dart';
import '../widgets/main_menu.dart';
import '../widgets/menu_scrim.dart';
import '../widgets/set_lock_dialog.dart';
import '../widgets/sheet_close_button.dart';
import 'rpc_client.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';
import 'wallet_wizard.dart';

class AssetPage extends StatefulWidget {
  const AssetPage({super.key, required this.initialAccountId});

  /// 启动门选定的账户（ cold 启动 = 上次用的账户；向导完成 = 新账户）。
  final String initialAccountId;

  @override
  State<AssetPage> createState() => _AssetPageState();
}

class _AssetPageState extends State<AssetPage> {
  Map<String, WalletAccount>? _accounts;
  String? _currentId;
  String _balance = '...';
  bool _loading = false;
  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;
  // —— 锁屏（einz chat_page 同款）——已设锁屏码才在顶栏显示锁屏徽标；
  // _lockSeconds = 用户自选的自动锁屏时长（设置弹窗的对数轴写入）。
  bool _hasPin = false;
  int _lockSeconds = kLockSeconds;
  String? _error;
  EthRpcClient? _rpc;

  WalletAccount? get _current =>
      _accounts?[_currentId] ??
      (_accounts?.isNotEmpty ?? false ? _accounts!.values.first : null);

  @override
  void initState() {
    super.initState();
    _currentId = widget.initialAccountId;
    _load();
    _loadLockStatus();
  }

  /// 读锁屏状态：是否已设 PIN + 用户自选的锁屏时长（设置弹窗改完也要刷新）。
  Future<void> _loadLockStatus() async {
    final lock = AppLockService(LocalDatabase.shared);
    final hasPin = await lock.isSetup;
    final seconds = await lock.loadLockSeconds();
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      _lockSeconds = seconds;
    });
  }

  /// 一键立即锁屏：推严格锁屏覆盖层，解锁后 pop 回资产页（einz 同款）。
  void _lockNow() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const LockPage(asOverlay: true, canDismiss: false)));
  }

  /// 锁屏徽标的档位文字：**只用量纲单位** d/h/m/s（einz _burnBadgeText 同款：
  /// 不随界面语言变化）。取能整除的最大单位。
  String _lockBadgeText(int seconds) {
    if (seconds >= 86400 && seconds % 86400 == 0) return '${seconds ~/ 86400}d';
    if (seconds >= 3600 && seconds % 3600 == 0) return '${seconds ~/ 3600}h';
    if (seconds >= 60 && seconds % 60 == 0) return '${seconds ~/ 60}m';
    return '${seconds}s';
  }

  /// 长按锁屏徽标 → 锁屏码设置弹窗（einz 同款）；关闭后刷新 PIN/时长显示。
  Future<void> _showSetLockDialog() async {
    await showWalletSetLockDialog(
      context,
      payload: walletPlaceholderPayload(),
      db: LocalDatabase.shared,
    );
    if (!mounted) return;
    await _loadLockStatus();
  }

  @override
  void dispose() {
    _rpc?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final accounts = await WalletStore.loadAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _currentId ??= accounts.keys.firstOrNull;
    });
    await _refreshBalance();
  }

  Future<void> _refreshBalance() async {
    final account = _current;
    if (account == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _rpc ??= EthRpcClient();
      final address = deriveEthereumAddress(account.mnemonic, index: 0);
      final wei = await _rpc!.getBalance(address);
      if (!mounted) return;
      setState(() => _balance = wei.getInWei.toEtherString());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '余额获取失败';
        _balance = '--';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 改名（账户列表弹层点编辑 → 关弹层 → 弹改名框 → 保存）。
  Future<void> _renameAccount(WalletAccount account) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: account.name);
    final ok = await showDialog<bool>(
      context: context,
      // dialog 类弹窗（含文字输入）：必须点取消/保存关闭——点外部不关
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.assetPageRenameTitle),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.assetPageSave)),
        ],
      ),
    );
    final newName = controller.text.trim();
    controller.dispose();
    if (ok != true || newName.isEmpty || newName == account.name) return;
    await WalletStore.saveAccount(WalletAccount(
      id: account.id,
      name: newName,
      mnemonic: account.mnemonic,
      nextIndex: account.nextIndex,
      passphrase: account.passphrase,
      createdAt: account.createdAt,
    ));
    await _load();
  }

  /// 账户切换/添加弹层（einz space_switcher 同款布局：账户卡片列表，
  /// 左侧账户名 + 右侧创建日期 yyyy-mm-dd；当前账户用主色高亮；
  /// 账户名旁编辑图标 → 行内改名；底部「＋ 添加账户」通往向导）。
  ///
  /// 弹层是独立 route，页面 setState 不会重建它——改名后用 **StatefulBuilder
  /// 的局部 setState** 刷新弹层内的卡片（并同步页面数据）。
  Future<void> _showAccountSwitcher() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final accounts = _accounts ?? const <String, WalletAccount>{};
          return SafeArea(
            child: Padding(
              // 顶边 0：标题自己的 Padding 负责上 14 留白（同 einz space_switcher）
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 标题居中、上 14 下 10；右上角关闭圆钮与标题行对齐
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Center(
                          child: Text(AppLocalizations.of(context)!.assetPageMyAccounts,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 16)),
                        ),
                        Positioned(
                          right: 0,
                          child: SheetCloseButton(tooltip: '关闭'),
                        ),
                      ],
                    ),
                  ),
                  // 卡片列表（矮窗内部滚动）
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final a in accounts.values)
                            _AccountCard(
                              account: a,
                              current: a.id == _currentId,
                              onTap: () {
                                Navigator.pop(context);
                                if (a.id != _currentId) {
                                  setState(() => _currentId = a.id);
                                  _refreshBalance();
                                }
                              },
                              onEdit: () async {
                                // 先关弹层再弹改名框（einz 同款"弹层不叠弹窗"）
                                Navigator.pop(context);
                                await _renameAccount(a);
                              },
                            ),
                          // 底部「＋ 添加账户」通往向导（einz space_switcher 同款位置）
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(context);
                                _openWizard();
                              },
                              icon: const Icon(Icons.add),
                              label: const Text('添加账户'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openWizard() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WalletWizard(onDone: (id) {
          setState(() => _currentId = id);
          _load();
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = _current;
    // 整个 Scaffold 包进蒙版：菜单弹出时连 AppBar 一起变暗（einz 1e09358b 同款）
    return MenuScrim(
      visible: _menuOpen,
      child: Scaffold(
      appBar: AppBar(
        // einz 聊天页同款布局（todo.md）：Logo 在左（→关于弹层），
        // 旁边是账户名+下拉箭头（→账户切换/添加弹层）
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Logo → 关于弹层（einz 锁屏页/聊天页同款交互）
            GestureDetector(
              onTap: () => showWalletAboutSheet(context),
              child: const Padding(
                // 给按住/长按的半透明高亮留出边距（同 einz 聊天页参数）
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: BrandLogo(size: 28),
              ),
            ),
            // 账户名 + 下拉箭头 → 账户切换/添加弹层
            Flexible(
              child: GestureDetector(
                onTap: _showAccountSwitcher,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          account?.name ?? '...',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.expand_more, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          // 锁屏（einz chat_page 同款）：一键立即锁屏，放在下拉菜单图标左侧。
          // 仅在已设置锁屏码时出现——没设 PIN 时锁屏不激活（LockPage 只会显示
          // "尚未设置锁屏码"提示页），摆一个按了没用的按钮反而误导。
          if (_hasPin)
            // 单击=立即锁屏；长按=锁屏码设置弹窗（einz 2026-11-21 同款）。
            // IconButton 没有长按回调，包 GestureDetector 补上。样式对齐阅后即焚
            // 顶栏标记：图标 + 时长量纲文字（d/h/m/s）。
            GestureDetector(
              onLongPress: _showSetLockDialog,
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                borderRadius: BorderRadius.circular(16),
                onTap: _lockNow,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, size: 24),
                      const SizedBox(width: 1),
                      Text(_lockBadgeText(_lockSeconds),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          // 主菜单（einz 同款：☰ → 语言/关于/退出，三项弹层同源）
          WalletMainMenuButton(
            onOpened: () => setState(() => _menuOpen = true),
            onCanceled: () => setState(() => _menuOpen = false),
          ),
        ],
      ),
      body: account == null
          ? Center(child: Text(AppLocalizations.of(context)!.assetPageNoAccounts))
          : RefreshIndicator(
              onRefresh: _refreshBalance,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  // 链选择器行（MVP 仅 Ethereum，UI 留位）
                  ActionChip(
                    avatar: const Icon(Icons.link, size: 16),
                    label: const Text('Ethereum'),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text(
                                AppLocalizations.of(context)!.assetPageMoreChainsSoon)),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  // 余额卡
                  Center(
                    child: Column(
                      children: [
                        Text(
                          _balance,
                          style: Theme.of(context).textTheme.displaySmall,
                        ),
                        TextButton(
                          onPressed: _loading ? null : _refreshBalance,
                          child: Text(AppLocalizations.of(context)!.assetPageRefresh),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null)
                    Center(child: Text(_error!, style: const TextStyle(color: Colors.red))),
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _showReceive(context, account),
                        icon: const Icon(Icons.qr_code),
                        label: Text(AppLocalizations.of(context)!.assetPageReceive),
                      ),
                      FilledButton.icon(
                        onPressed: () => _showSendDialog(context, account),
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

  void _showReceive(BuildContext context, WalletAccount account) {
    final l10n = AppLocalizations.of(context)!;
    final address = deriveEthereumAddress(account.mnemonic, index: 0);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.assetPageReceiveAddress),
        // 自绘二维码（chat_page._InviteQrCode 同款方案：QrCode+QrPainter，
        // 避开 QrImageView 的 LayoutBuilder/固有尺寸坑）
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200,
              child: CustomPaint(
                painter: QrPainter.withQr(
                  qr: QrCode.fromData(
                    data: address,
                    errorCorrectLevel: QrErrorCorrectLevel.L,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(address),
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

  void _showSendDialog(BuildContext context, WalletAccount account) {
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
            Text(l10n.assetPageTransfer, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: toController,
              decoration: InputDecoration(labelText: l10n.assetPageReceiveAddressLabel),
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
                  final wallet = deriveEthereumCredentials(account.mnemonic);
                  final hash = await (_rpc ??= EthRpcClient()).sendTransfer(
                    wallet: wallet,
                    toHex: toController.text.trim(),
                    amountWei: amountWei,
                  );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.assetPageBroadcast(hash))),
                  );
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

/// 账户卡片（einz space_switcher 的 _SpaceCard 钱包版）：
/// 左侧账户名（旁有编辑图标）+ 右侧创建日期；当前账户主色高亮。
class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.current,
    required this.onTap,
    required this.onEdit,
  });

  final WalletAccount account;
  final bool current;
  final VoidCallback onTap;

  /// 编辑按钮回调（页面关弹层 → 弹改名框，einz 同款"弹层不叠弹窗"）。
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: current ? scheme.primaryContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: current
            ? BorderSide(color: scheme.primary, width: 1.6)
            : BorderSide.none,
      ),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              // 左侧：账户图标 + 名称（旁有编辑图标）
              Icon(Icons.account_balance_wallet_outlined,
                  size: 22,
                  color: current ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        account.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight:
                              current ? FontWeight.w700 : FontWeight.w500,
                          color: current ? scheme.primary : scheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // 编辑图标仅当前账户显示（改名入口只在正在使用的账户上）
                    if (current) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onEdit,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.edit_outlined,
                              size: 15, color: scheme.primary),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // 右侧：创建日期 yyyy-mm-dd
              Text(
                _createdAtText(context),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: current
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _createdAtText(BuildContext context) {
    final d = account.createdAt;
    if (d == null) return '—'; // 老条目（无创建时间记录）
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }


}

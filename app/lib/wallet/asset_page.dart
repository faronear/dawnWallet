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
import 'dart:io' show exit;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../brand_logo.dart';
import '../data/local_database.dart';
import '../data/locale_settings.dart';
import '../l10n/app_localizations.dart';
import '../widgets/cancel_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/menu_metrics.dart';
import '../widgets/option_picker_sheet.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/top_notice.dart';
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

  /// 关于弹层（Logo/菜单「关于」共用；einz AboutSheet 的钱包版：
  /// 底部弹层 + 右上关闭钮 + Logo + 品牌语 + 版本号，砍掉聊天专属的
  /// 服务器地址/下载链接/选路状态行）。
  void _showAboutSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Center(
                    child: Text('关于 DAWN Wallet',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 16)),
                  ),
                  Positioned(
                    right: 0,
                    child: SheetCloseButton(tooltip: '关闭'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snap) {
                    final info = snap.data;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: BrandLogo(size: 72, radius: 16)),
                        const SizedBox(height: 18),
                        Text(
                          'A new dawn for digital assets.\n\n'
                          '你的密钥、你的资产——助记词只存在本机安全存储，我们无法窥视。',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                        const SizedBox(height: 28),
                        const Divider(),
                        const SizedBox(height: 12),
                        // 版本号带构建号：报问题时两个都要（einz 同款口径）
                        Text('版本', style: Theme.of(context).textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(info == null ? '…' : '\${info.version} (\${info.buildNumber})',
                            style: Theme.of(context).textTheme.bodyLarge),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 改名（账户列表弹层点编辑 → 关弹层 → 弹改名框 → 保存）。
  Future<void> _renameAccount(WalletAccount account) async {
    final controller = TextEditingController(text: account.name);
    final ok = await showDialog<bool>(
      context: context,
      // dialog 类弹窗（含文字输入）：必须点取消/保存关闭——点外部不关
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名账户'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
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

  /// 顶栏 ☰ 主菜单（einz 锁屏页/聊天页同款：语言/关于/退出；菜单尺寸用
  /// menu_metrics 收窄参数）。
  Widget _buildMainMenu() {
    final l10n = AppLocalizations.of(context)!;
    return PopupMenuButton<String>(
      tooltip: '',
      icon: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: const Icon(Icons.menu),
      ),
      onSelected: (value) {
        // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言崩溃）
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!mounted) return;
          if (value == 'locale') _showLocalePicker();
          if (value == 'about') _showAboutSheet();
          if (value == 'exit') _showExitAppDialog();
        });
      },
      itemBuilder: (context) {
        final langCode = Localizations.localeOf(context).languageCode;
        final labelStyle =
            TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
        return [
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'locale',
            child: Row(
              children: [
                Text(l10n.chatPageMenuLocaleLabel, style: labelStyle),
                const Spacer(),
                Text(kLocaleLabels[langCode] ?? langCode),
              ],
            ),
          ),
          const PopupMenuDivider(height: kMenuDividerHeight),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'about',
            child: Row(
              children: [
                Text(l10n.aboutPageTitle, style: labelStyle),
                const Spacer(),
                // 右侧品牌 logo：与「退出」行尾图标同大小（einz 同款）
                const BrandLogo(size: 18),
              ],
            ),
          ),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'exit',
            child: Row(
              children: [
                Text(l10n.chatPageMenuExit, style: labelStyle),
                const Spacer(),
                Icon(Icons.logout, size: 18, color: labelStyle.color),
              ],
            ),
          ),
        ];
      },
    );
  }

  /// 界面语言切换（einz 同款 OptionPickerSheet：选中高亮 + 对勾，点选即生效）。
  Future<void> _showLocalePicker() async {
    final l10n = AppLocalizations.of(context)!;
    final settings = LocaleSettings(LocalDatabase.shared);
    final current = await settings.load();
    if (!mounted) return;
    var picked = current;
    await showOptionPickerSheet<void>(
      context: context,
      builder: (ctx) => OptionPickerSheet(
        title: l10n.chatPageMenuLocaleLabel,
        selected: current,
        options: [
          for (final option in kLocaleOptions)
            OptionPickerItem(value: option, label: kLocaleLabels[option]!),
        ],
        onApply: (value, {bool scopeAll = false}) async {
          picked = value;
          await settings.save(value);
        },
      ),
    );
    if (picked == current) return;
    if (!mounted) return;
    showTopNotice(context, l10n.chatPageLocaleSwitched(kLocaleLabels[picked]!));
  }

  /// 退出应用（einz 同款 Esc 兜底确认框；桌面端 File > Quit 之外的显式出口）。
  Future<void> _showExitAppDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final shouldExit = await showEscDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          // Esc/系统返回 = 取消（einz 同款）：maybePop 被 canPop:false 拦下时
          // 程序化补一次 pop(false)，等同点取消
          if (!didPop) Navigator.of(ctx).pop(false);
        },
        child: AlertDialog(
          title: Center(child: Text(l10n.chatPageExitTitle)),
          content: Text(l10n.chatPageExitMessage),
          actions: [
            CancelButton(
              autofocus: true,
              onPressed: () => Navigator.of(ctx).pop(false),
              style: dialogKeyboardFocusStyle(grayButtonStyle()),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
              child: Text(l10n.chatPageMenuExit),
            ),
          ],
        ),
      ),
    );
    if (shouldExit == true) {
      exit(0);
    }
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
                        const Center(
                          child: Text('我的账户',
                              style: TextStyle(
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
    return Scaffold(
      appBar: AppBar(
        // einz 聊天页同款布局（todo.md）：Logo 在左（→关于弹层），
        // 旁边是账户名+下拉箭头（→账户切换/添加弹层）
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Logo → 关于弹层（einz 锁屏页/聊天页同款交互）
            GestureDetector(
              onTap: _showAboutSheet,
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
          // 主菜单（einz 同款：☰ → 语言/关于/退出，三项弹层同源）
          _buildMainMenu(),
        ],
      ),
      body: account == null
          ? const Center(child: Text('没有账户'))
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
                        const SnackBar(content: Text('更多链即将支持')),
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
                          child: const Text('刷新'),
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
                        label: const Text('收款'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _showSendDialog(context, account),
                        icon: const Icon(Icons.send),
                        label: const Text('转账'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }

  void _showReceive(BuildContext context, WalletAccount account) {
    final address = deriveEthereumAddress(account.mnemonic, index: 0);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('收款地址'),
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
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showSendDialog(BuildContext context, WalletAccount account) {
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
            Text('转账', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: toController,
              decoration: const InputDecoration(labelText: '收款地址 (0x...)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '金额 (ETH)'),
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
                    SnackBar(content: Text('已广播：$hash')),
                  );
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('转账失败：$e')),
                  );
                }
              },
              child: const Text('发送'),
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

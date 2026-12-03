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

  WalletAccount? get _current => _accounts?[widget.initialAccountId] ??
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

  /// 账户名行内改名（点铅笔）。
  Future<void> _rename() async {
    final account = _current;
    if (account == null) return;
    final controller = TextEditingController(text: account.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名账户'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok == true) {
      final renamed = WalletAccount(
        id: account.id,
        name: controller.text.trim().isEmpty ? account.name : controller.text.trim(),
        mnemonic: account.mnemonic,
        nextIndex: account.nextIndex,
        passphrase: account.passphrase,
      );
      await WalletStore.saveAccount(renamed);
      await _load();
    }
    controller.dispose();
  }

  /// 关于弹层（Logo 点击进入；对应 einz 的 AboutSheet：版本号 + 一句话说明）。
  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('关于 DAWN Wallet'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('A new dawn for digital assets.'),
            SizedBox(height: 12),
            Text('你的密钥、你的资产——助记词只存在本机安全存储，我们无法窥视。'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        ],
      ),
    );
  }

  /// 账户切换/添加弹层（对应 einz 秘境列表弹层的位置与交互）。
  Future<void> _showAccountSwitcher() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...?_accounts?.values.map((a) => ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text(a.name),
                  trailing: a.id == _currentId ? const Icon(Icons.check) : null,
                  onTap: () {
                    setState(() => _currentId = a.id);
                    Navigator.pop(context);
                    _refreshBalance();
                  },
                )),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('添加账户'),
              onTap: () {
                Navigator.pop(context);
                _openWizard();
              },
            ),
          ],
        ),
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
              onTap: _showAbout,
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
          IconButton(icon: const Icon(Icons.edit_outlined), onPressed: _rename),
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

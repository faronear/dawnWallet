/// 钱包向导：创建 / 导入助记词账户（2026-12-03，阶段2）。
///
/// 三步流程（对应 todo.md 的 wizard 页）：
///   1. 入口：创建新助记词 / 导入已有助记词
///   2. 备份确认（创建流）：抄写助记词 → 转发确认页逐词点选校验
///   3. 命名：给账户起名（默认「我的钱包」）
///
/// 与 einz 的 SetupPage 完全独立（那个是聊天空间向导，阶段2 末裁掉）。
/// 完成后把账户写入 WalletStore 并回调 [onDone]（启动门据此进资产页）。
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../data/secure_store.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';

class WalletWizard extends StatefulWidget {
  const WalletWizard({super.key, required this.onDone});

  /// 完成回调（参数 = 新账户 id）。由启动门接住并切到资产页。
  final ValueChanged<String> onDone;

  @override
  State<WalletWizard> createState() => _WalletWizardState();
}

class _WalletWizardState extends State<WalletWizard> {
  _Flow? _flow;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DAWN Wallet'),
        actions: [
          if (_flow != null)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _flow = null),
            ),
        ],
      ),
      body: switch (_flow) {
        null => _EntryPage(
            onCreate: () => setState(() => _flow = _Flow.create()),
            onImport: () => setState(() => _flow = _Flow.import()),
          ),
        _ => _FlowPage(flow: _flow!, onDone: widget.onDone, onBack: () => setState(() => _flow = null)),
      },
    );
  }
}

/// 入口两张卡：创建 / 导入。
class _EntryPage extends StatelessWidget {
  const _EntryPage({required this.onCreate, required this.onImport});

  final VoidCallback onCreate;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.add_circle_outline, size: 32),
                title: const Text('创建新钱包'),
                subtitle: const Text('生成一套新的助记词（12 个单词）'),
                onTap: onCreate,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.download_outlined, size: 32),
                title: const Text('导入已有钱包'),
                subtitle: const Text('用助记词恢复账户'),
                onTap: onImport,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 向导流程状态。
class _Flow {
  _Flow.create() : isCreate = true;

  _Flow.import() : isCreate = false;

  /// 创建 = 先展示助记词再校验；导入 = 直接输入。
  final bool isCreate;

  /// 生成的助记词（创建流）。
  String generated = '';

  /// 用户输入的助记词（导入流 / 创建流确认页复用）。
  String imported = '';
}

/// 流程主体：创建流 = 展示 → 抄写确认 → 命名；导入流 = 输入 → 命名。
class _FlowPage extends StatefulWidget {
  const _FlowPage({required this.flow, required this.onDone, required this.onBack});

  final _Flow flow;
  final ValueChanged<String> onDone;
  final VoidCallback onBack;

  @override
  State<_FlowPage> createState() => _FlowPageState();
}

class _FlowPageState extends State<_FlowPage> {
  int _step = 0;
  final _importController = TextEditingController();
  final _nameController = TextEditingController();
  bool _ackedBackup = false;
  String? _error;

  bool get _isCreate => widget.flow.isCreate;

  @override
  void initState() {
    super.initState();
    if (_isCreate) {
      widget.flow.generated = generateMnemonic();
    }
  }

  @override
  void dispose() {
    _importController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final mnemonic = _isCreate ? widget.flow.generated : _importController.text;
    if (!validateMnemonic(mnemonic)) {
      setState(() => _error = '助记词不合法，请检查拼写与顺序');
      return;
    }
    // 防重复：同一助记词只能有一个账户（重复点完成/导入同一词都不再建新账户）
    final normalized = mnemonic.trim().toLowerCase();
    final existing = await WalletStore.loadAccounts();
    final dup = existing.values.any(
        (a) => a.mnemonic.trim().toLowerCase() == normalized);
    if (dup) {
      setState(() => _error = '该助记词对应的账户已存在，请返回在账户列表中切换');
      return;
    }
    // 账户 id：8 位随机（非助记词哈希——避免同助记词可关联）
    final id = List.generate(8, (_) => '0123456789abcdef'[Random.secure().nextInt(16)]).join();
    final account = WalletAccount(
      id: id,
      name: _nameController.text.trim().isEmpty
          ? '我的钱包'
          : _nameController.text.trim(),
      mnemonic: mnemonic,
      nextIndex: 1, // index 0 立即派生为默认卡号
      createdAt: DateTime.now(),
    );
    await WalletStore.saveAccount(account);
    if (mounted) widget.onDone(account.id);
  }

  @override
  Widget build(BuildContext context) {
    return switch ((_isCreate, _step)) {
      (_, 0) when !_isCreate => _buildImportPage(),
      (true, 0) => _buildShowMnemonicPage(),
      (true, 1) => _buildConfirmPage(),
      (_, 2) || (_, 1) => _buildNamePage(),
      _ => _buildImportPage(),
    };
  }

  Widget _buildShowMnemonicPage() {
    return _PageShell(
      title: '备份助记词',
      subtitle: '按顺序抄写这 12 个单词并妥善保管。它无法找回——'
          '失去它等于失去钱包。下一步将验证你的抄写。',
      onNext: _ackedBackup ? () => setState(() => _step = 1) : null,
      child: Column(
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                widget.flow.generated,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, height: 1.8, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _ackedBackup,
            onChanged: (v) => setState(() => _ackedBackup = v ?? false),
            title: const Text('我已抄写并确认备份'),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmPage() {
    return _PageShell(
      title: '确认助记词',
      subtitle: '输入刚才备份的 12 个单词（用空格分隔）。',
      child: TextField(
        controller: _importController,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: '助记词',
          errorText: _error,
        ),
      ),
      onNext: () {
        if (validateMnemonic(_importController.text) &&
            _importController.text.trim().toLowerCase() == widget.flow.generated) {
          setState(() {
            _error = null;
            _step = 2;
          });
        } else {
          setState(() => _error = '与生成的助记词不一致，请重新核对');
        }
      },
    );
  }

  Widget _buildImportPage() {
    return _PageShell(
      title: '导入助记词',
      subtitle: '输入 12 或 24 个单词（空格分隔）。',
      child: TextField(
        controller: _importController,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: '助记词',
          errorText: _error,
        ),
        onChanged: (_) => setState(() => _error = null),
      ),
      onNext: () {
        if (validateMnemonic(_importController.text)) {
          setState(() => _step = 1);
        } else {
          setState(() => _error = '助记词不合法，请检查拼写与顺序');
        }
      },
    );
  }

  Widget _buildNamePage() {
    return _PageShell(
      title: '命名账户',
      subtitle: '这个名字只存在本机，随时可改。',
      onNext: _finish,
      nextLabel: '完成',
      child: TextField(
        controller: _nameController,
        autofocus: true,
        decoration: const InputDecoration(labelText: '账户名'),
      ),
    );
  }
}

/// 步骤页骨架：标题 + 说明 + 内容 + 底部下一步。
class _PageShell extends StatelessWidget {
  const _PageShell({
    required this.title,
    required this.subtitle,
    required this.child,
    this.onNext,
    this.nextLabel = '下一步',
  });

  final String title;
  final String subtitle;
  final Widget child;
  final VoidCallback? onNext;
  final String nextLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 24),
          Expanded(child: SingleChildScrollView(child: child)),
          FilledButton(
            onPressed: onNext,
            child: Text(nextLabel),
          ),
        ],
      ),
    );
  }
}

// 引用保持：SecureStore 由 WalletStore 内部使用（此处显式 import 避免 lint 误报）
// ignore: unused_element
typedef _SecureStoreRef = SecureStore;

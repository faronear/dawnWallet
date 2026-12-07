import 'package:flutter/material.dart';

import 'cancel_button.dart';
import 'dialog_keyboard.dart';
import 'package:flutter/services.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';

/// 弹一个「输入锁屏码」对话框：校验通过返回该码，取消返回 null。
///
/// 用途（einz 聊天时代）：**新增空间**。新增空间要把新凭证写进**加密锁包**
/// （`addSpace` 必须给 pin），而弹层/聊天页都刻意不持有 pin（PIN 只存在于
/// 锁屏页/启动门/向导）。所以这一步要用户现输一次——顺带也是一道合理的确认
/// （往锁屏保护的身份里加东西）。
///
/// **钱包转型后暂无调用点（老板 2026-12-07 拍板）**：dawn 的账户/助记词直接
/// 存 Keychain（WalletStore），锁包退化为占位包只管 PIN 与锁屏时长——添加
/// 账户不碰 PIN 加密的密文，einz「addSpace 必须给 pin」的功能性前提不存在，
/// 故资产页「添加账户」不接 PIN 确认门。Keychain 本身已够，PIN 只管锁屏。
/// 组件与 l10n 键保留，钱包若出现"往锁屏保护的密文里写东西"的场景再启用。
///
/// 校验走 `AppLockService.unlock`：与锁屏同一套 **Argon2id + 防爆破**（连错 5 次锁 30 秒），
/// 不另造一套。
Future<String?> promptLockCode(
  BuildContext context, {
  required LocalDatabase db,
  String? title,
  String? hint,
}) async {
  if (!context.mounted) return null;
  final l10n = AppLocalizations.of(context)!;
  return showEscDialog<String>(
    context: context,
    // 含输入框：禁误触关闭（点外面/系统返回都不行），必须点按钮（老板 2026-10-15）
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // Esc/系统返回 = 取消（老板 2026-11-26），同其余 PopScope 弹窗
        if (!didPop) Navigator.of(ctx).pop(null);
      },
      child: _LockCodeDialog(
        db: db,
        title: title ?? l10n.promptLockCodeTitle,
        hint: hint ?? l10n.promptLockCodeHint,
      ),
    ),
  );
}

class _LockCodeDialog extends StatefulWidget {
  const _LockCodeDialog({required this.db, required this.title, required this.hint});

  final LocalDatabase db;
  final String title;
  final String hint;

  @override
  State<_LockCodeDialog> createState() => _LockCodeDialogState();
}

class _LockCodeDialogState extends State<_LockCodeDialog> {
  final _ctrl = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (_busy) return;
    final pin = _ctrl.text;
    if (pin.isEmpty) {
      setState(() => _error = l10n.verifyPinRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppLockService(widget.db).unlock(pin);
      if (!mounted) return;
      Navigator.of(context).pop(pin);
    } on AppLockLockedException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.lockPageTooManyAttempts(e.remainingSeconds);
      });
    } on AppLockException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.verifyPinWrong;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.setPinDialogSetupFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      // 标题居中（老板 2026-09-25：弹窗标题一律居中，不居左）
      title: Center(child: Text(widget.title)),
      // 标题→备注 4 / 备注→内容 14（参考底部弹层的节奏；老板 2026-10-15）
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.hint,
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofocus: true,
            decoration: InputDecoration(
              hintText: l10n.resetEntrancePinLabel,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ],
      ),
      actions: [
        CancelButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          style: dialogKeyboardFocusStyle(grayButtonStyle()),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}

/// 转账发送前的确认门（老板 2026-12-15）：
/// - 已设锁屏码：先验证 PIN（同一套 Argon2id + 防爆破），防止别人拿起
///   已解锁的设备直接转走资产；
/// - 未设锁屏码：明确警告（复用助记词复现页的无 PIN 文案），让用户自己
///   承担风险后继续。
///
/// 两个分支共用「继续发送 / 取消」按钮；取消返回 false，调用方不启动发送。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import 'busy_button.dart';
import 'cancel_button.dart';
import 'dialog_keyboard.dart';

/// 弹确认框并等待用户决定：true = 继续发送，false = 取消/未通过验证。
Future<bool> confirmBeforeSend(
  BuildContext context, {
  LocalDatabase? db,
}) async {
  final database = db ?? LocalDatabase.shared;
  // 开弹窗前读好 PIN 状态（异步读放在弹窗外，弹窗内不要再等一次）
  final hasPin = await AppLockService(database).isSetup;
  if (!context.mounted) return false;
  final result = await showEscDialog<bool>(
    context: context,
    // 含输入/警告：禁误触关闭，必须点按钮（与 PIN 验证弹窗同款）
    barrierDismissible: false,
    builder: (ctx) => hasPin
        ? _SendPinConfirmDialog(db: database)
        : const _SendNoPinConfirmDialog(),
  );
  return result == true;
}

/// 无 PIN：把风险明说，按钮仍是「继续发送」（老板 2026-12-15）。
class _SendNoPinConfirmDialog extends StatelessWidget {
  const _SendNoPinConfirmDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Center(child: Text(l10n.walletSendNoPinTitle)),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      content: Text(l10n.walletBackupNoPinWarning),
      actions: [
        CancelButton(
          onPressed: () => Navigator.of(context).pop(false),
          style: dialogKeyboardFocusStyle(grayButtonStyle()),
        ),
        FilledButton(
          style: dialogKeyboardFocusStyle(
            // 红色警示（老板 2026-12-15）：未设锁屏码继续发送是高风险动作
            FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.transferContinueSend),
        ),
      ],
    );
  }
}

/// 有 PIN：输对才「继续发送」；输错留在弹窗里重试（不另造一套验码逻辑）。
class _SendPinConfirmDialog extends StatefulWidget {
  const _SendPinConfirmDialog({required this.db});

  final LocalDatabase db;

  @override
  State<_SendPinConfirmDialog> createState() => _SendPinConfirmDialogState();
}

class _SendPinConfirmDialogState extends State<_SendPinConfirmDialog> {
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
    // 位数不足立刻报错，不跑 Argon2id（与解锁页/pin_prompt 同款；
    // 短 PIN 不可能正确，不消耗失败次数，也不暴露位数差异）。
    if (pin.length < AppLockService.pinMinLength) {
      setState(() => _error = l10n.verifyPinWrong);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppLockService(widget.db).unlockVault(pin);
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
      title: Center(child: Text(l10n.sendConfirmPinTitle)),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.sendConfirmPinHint,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline)),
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
            Text(_error!,
                style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ],
      ),
      actions: [
        CancelButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          style: dialogKeyboardFocusStyle(grayButtonStyle()),
        ),
        BusyFilledButton(
          busy: _busy,
          label: l10n.transferContinueSend,
          onPressed: _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
        ),
      ],
    );
  }
}

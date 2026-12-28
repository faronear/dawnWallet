/// 转账发送前的确认门（老板 2026-12-15 立，2026-12-28 无 PIN 分支改弹层）：
/// - 已设安全码：先验证安全码（同一套 Argon2id + 防爆破），防止别人拿起
///   已解锁的设备直接转走资产；
/// - 未设安全码：弹知情选择底部弹层（与 reveal secret 同形态），左蓝色
///   「设置安全码/Set PIN」、右红色「继续发送/Send」，关掉弹层即取消。
///
/// 取消返回 false，调用方不启动发送。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import 'busy_button.dart';
import 'cancel_button.dart';
import 'dialog_keyboard.dart';
import 'main_menu.dart' show walletPlaceholderPayload;
import 'set_lock_dialog.dart' show showWalletSetLockDialog;
import 'sheet_close_button.dart' show SheetFrame;
import 'sheet_metrics.dart' show showDawnBottomSheet;

/// 无 PIN 弹层选择：设置安全码 / 冒险继续发送。
enum _SendNoPinChoice { setup, send }

/// 弹确认并等待用户决定：true = 继续发送，false = 取消/未通过验证。
Future<bool> confirmBeforeSend(
  BuildContext context, {
  LocalDatabase? db,
}) async {
  final database = db ?? LocalDatabase.shared;
  final root = Navigator.of(context, rootNavigator: true).context;
  // 开弹窗前读好 PIN 状态（异步读放在弹窗外，弹窗内不要再等一次）
  final hasPin = await AppLockService(database).isSetup;
  if (!root.mounted) return false;
  if (!hasPin) {
    final choice = await showDawnBottomSheet<_SendNoPinChoice>(
      context: root,
      backgroundColor: Colors.white,
      builder: (_) => const _SendNoPinSheet(),
    );
    if (choice == _SendNoPinChoice.setup) {
      if (!root.mounted) return false;
      await showWalletSetLockDialog(
        root,
        payload: walletPlaceholderPayload(),
        db: database,
      );
      if (!root.mounted) return false;
      if (!await AppLockService(database).isSetup) return false;
      if (!root.mounted) return false;
      // 设好 PIN 后顺势走验证门，省一次重复点击（与 reveal secret 同款）
      return confirmBeforeSend(root, db: database);
    }
    return choice == _SendNoPinChoice.send;
  }
  final result = await showEscDialog<bool>(
    context: root,
    // 含输入：禁误触关闭，必须点按钮（与 PIN 验证弹窗同款）
    barrierDismissible: false,
    builder: (ctx) => _SendPinConfirmDialog(db: database),
  );
  return result == true;
}

/// 无 PIN：底部弹层知情选择，与 reveal secret 无 PIN 弹层同形态
/// （老板 2026-12-28），左蓝色「Set PIN」、右红色「继续发送」。
class _SendNoPinSheet extends StatelessWidget {
  const _SendNoPinSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SheetFrame(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Text(
                  l10n.walletSendNoPinTitle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.walletBackupNoPinWarning,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              // 两个按钮左右横排、等宽等高（与 reveal secret 一致）
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () =>
                          Navigator.pop(context, _SendNoPinChoice.setup),
                      child: Text(
                        l10n.walletBackupSetupPin,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      // 红色警示：未设安全码继续发送是高风险动作
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () =>
                          Navigator.pop(context, _SendNoPinChoice.send),
                      child: Text(
                        l10n.transferContinueSend,
                        textAlign: TextAlign.center,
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
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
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

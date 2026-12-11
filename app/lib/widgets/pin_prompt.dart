import 'package:flutter/material.dart';

import 'cancel_button.dart';
import 'busy_button.dart';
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
/// [escCloses]（移植 einz 970c3b14，老板 2026-12-10）：显性声明本弹窗接不接受
/// 取消出口。true（默认）：有 Cancel、Esc/返回=取消；false（验证是必经闸门，
/// 取消毫无意义）：**无 Cancel 按钮、Esc/返回全部无效**。
Future<String?> promptLockCode(
  BuildContext context, {
  required LocalDatabase db,
  String? title,
  String? hint,
  bool escCloses = true,
}) async {
  if (!context.mounted) return null;
  final l10n = AppLocalizations.of(context)!;
  return showEscDialog<String>(
    context: context,
    // 含输入框：禁误触关闭（点外面不行），必须点按钮（老板 2026-10-15）。
    // Esc = 取消：由 showEscDialog 的 EscDialog 直接 pop(null)——不套
    // PopScope canPop:false（那会拦截 Esc 的第一次 pop，实测导致 Esc 关不掉，
    // 老板 2026-12-09；与其他弹窗行为统一）
    barrierDismissible: false,
    escCloses: escCloses,
    builder: (ctx) => _LockCodeDialog(
      db: db,
      title: title ?? l10n.promptLockCodeTitle,
      hint: hint ?? l10n.promptLockCodeHint,
      escCloses: escCloses,
    ),
  );
}

class _LockCodeDialog extends StatefulWidget {
  const _LockCodeDialog({
    required this.db,
    required this.title,
    required this.hint,
    required this.escCloses,
  });

  final LocalDatabase db;
  final String title;
  final String hint;

  /// false = 无 Cancel 按钮、Esc 无效（必经闸门场景，移植 einz 970c3b14）。
  final bool escCloses;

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
    // 位数不足立刻报错，不跑 Argon2id（与解锁页 lock_page.dart 同款）。
    // 最低 6 位是公开规则，短 PIN 不可能正确，不计失败次数不降低安全性；
    // 文案沿用「锁屏码错误」，不暴露位数差异；无计算要跑故不进 _busy。
    if (pin.length < AppLockService.pinMinLength) {
      setState(() => _error = l10n.verifyPinWrong);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // Argon2id 已移入后台 isolate（passphrase_crypto.derivePassphraseKey），
    // UI 不再冻结，反馈帧由框架正常渲染，无需等帧。
    try {
      // unlockVault 而非 unlock：unlock 还要求 Vault 里有 active 空间，
      // 没有空间时 PIN 再对也抛异常、被显示成"锁屏码错误"（移植自 einz
      // 2026-12-10）。这里只验 PIN 是否正确，不关心空间。
      await AppLockService(widget.db).unlockVault(pin);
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
        // escCloses:false = 无取消出口（必经闸门），不渲染 Cancel
        if (widget.escCloses)
          CancelButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            style: dialogKeyboardFocusStyle(grayButtonStyle()),
          ),
        BusyFilledButton(
          busy: _busy,
          label: l10n.confirm,
          onPressed: _submit,
          style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
        ),
      ],
    );
  }
}

/// 删除钱包流程（老板 2026-12-27）：PIN 门 + 名称确认两道闸。
///
/// 顺序与「复现助记词/转账」一致（老板要求）：未设安全码先弹知情警告
/// （设置安全码 / 继续删除），已设则弹 PIN 验证门；通过后才弹名称确认框
/// ——输入钱包名称一致才可点删除。三道任一取消/不匹配即中止，不删任何数据。
library;

import 'package:flutter/material.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../widgets/cancel_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/main_menu.dart' show walletPlaceholderPayload;
import '../widgets/pin_prompt.dart';
import '../widgets/set_lock_dialog.dart' show showWalletSetLockDialog;
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import 'wallet_store.dart';

/// 无安全码时知情选择弹窗的选项：null（Esc / 点弹层外 / 关闭钮）= 静默取消，
/// 与复现/转账的 no PIN 警告弹层同口径（老板 2026-12-28）。
enum _DeleteNoPinChoice { setup, delete }

/// 跑完整删除确认流程。返回 true = 用户通过全部确认（调用方执行删除）；
/// false = 中途取消或验证不通过。
///
/// 所有弹窗用**根 Navigator 的 context**（复现助记词同款教训：原 context
/// 会随弹层关闭而失效）。
Future<bool> confirmWalletDelete(
  BuildContext context, {
  required WalletAccount account,
}) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final db = LocalDatabase.shared;
  final l10n = AppLocalizations.of(root)!;
  final lock = AppLockService(db);

  // 第一道闸：安全码（与复现助记词 showMnemonicBackupWithGate 同款）
  final hasPin = await lock.hasConfig && await lock.isSetup;
  if (!hasPin) {
    if (!root.mounted) return false;
    final choice = await showDawnBottomSheet<_DeleteNoPinChoice>(
      context: root,
      backgroundColor: Colors.white,
      builder: (context) => SheetFrame(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Text(
                    l10n.walletDeleteNoPinTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.walletDeleteNoPinWarning,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, _DeleteNoPinChoice.setup),
                        child: Text(
                          l10n.walletDeleteNoPinSetup,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        // 红色警示：无 PIN 删除是不可逆高危动作
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () =>
                            Navigator.pop(context, _DeleteNoPinChoice.delete),
                        child: Text(
                          l10n.walletDeleteNoPinContinue,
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
      ),
    );
    // null = Esc / 点弹层外 / 关闭钮：静默取消，绝不进入名称确认弹窗
    // （与复现/转账 no PIN 警告弹层同款，老板 2026-12-28）
    if (choice == null) return false;
    if (choice == _DeleteNoPinChoice.setup) {
      // 顺势弹设置安全码；设完继续走删除流程，取消则中止
      if (!root.mounted) return false;
      await showWalletSetLockDialog(
        root,
        payload: walletPlaceholderPayload(),
        db: db,
      );
      if (!root.mounted) return false;
      if (!await lock.hasConfig || !await lock.isSetup) return false;
    }
  }

  // 第二道闸：PIN 验证（已设安全码才走；promptLockCode 连错冻结同全局规则）
  if (await lock.hasConfig && await lock.isSetup) {
    if (!root.mounted) return false;
    final pin = await promptLockCode(
      root,
      db: db,
      title: l10n.walletDeleteGateTitle,
      hint: l10n.walletDeleteGateHint,
    );
    if (pin == null) return false;
  }

  if (!root.mounted) return false;

  // 第三道闸：名称确认——输入与钱包名称完全一致才能点删除
  final confirmed = await showDialog<bool>(
    context: root,
    barrierDismissible: false,
    builder: (ctx) {
      final controller = TextEditingController();
      var matches = false;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Center(child: Text(l10n.walletDeleteConfirmTitle)),
          // 与 Verify PIN 等弹窗同款节奏：标题→说明 4，说明→内容 14
          contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.walletDeleteConfirmHint,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).colorScheme.outline,
                ),
              ),
              const SizedBox(height: 14),
              // 输入框上方的 label 只放钱包名称（提示语已并入 walletDeleteConfirmHint）
              Text(account.name, softWrap: true),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                onChanged: (v) => setState(
                  () => matches = v.trim() == account.name,
                ),
                decoration: InputDecoration(
                  hintText: l10n.walletDeleteConfirmHintPlaceholder,
                ),
              ),
            ],
          ),
          actions: [
            CancelButton(
              onPressed: () => Navigator.pop(ctx, false),
              style: dialogKeyboardFocusStyle(grayButtonStyle()),
            ),
            FilledButton(
              // 名称不匹配时禁点：删除钮只在确认词完全一致时可用
              onPressed: matches ? () => Navigator.pop(ctx, true) : null,
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Colors.white,
              ),
              child: Text(l10n.walletDeleteConfirmButton),
            ),
          ],
        ),
      );
    },
  );
  return confirmed == true;
}

/// 账户设置弹层：标题 = 账户名称 + 旁边改名入口 + 右上关闭钮；下方为账户设置内容区。
///
/// 「备份助记词」入口（老板 2026-12-09）：点击走锁屏码验证门（promptLockCode，
/// 未设锁屏码则提示先去设置），通过后弹出两步展示流程（风险提示 → 按住显示），
/// 见 `_MnemonicBackupSheet`。
///
/// 原先的币种列表（显示开关 + 拖拽排序 + 添加币种入口）已移除——资产页
/// 已提供等价入口：可见长卡/隐藏圆卡的显示开关、列表拖拽排序、以及
/// 长卡与圆卡之间的「添加新币种」按钮（老板 2026-12-09）。
library;

import 'package:flutter/material.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../widgets/clickable.dart';
import '../widgets/main_menu.dart' show walletPlaceholderPayload;
import '../widgets/pin_prompt.dart';
import '../widgets/set_lock_dialog.dart' show showWalletSetLockDialog;
import '../widgets/sheet_close_button.dart';
import 'wallet_backup_sheet.dart';
import 'wallet_store.dart';

/// 无锁屏码时知情选择弹窗的选项（老板 2026-12-14）：null（关闭弹窗）=
/// 什么也不做。
enum _NoPinChoice { setup, view }

/// 弹出账户设置弹层。
Future<void> showWalletSettingsSheet(
  BuildContext context, {
  required WalletAccount account,
  required VoidCallback onRename,
  required VoidCallback onAddWallet,
  required VoidCallback onAddCoin,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: _SettingsSheetBody(
        account: account,
        onRename: onRename,
        onAddWallet: onAddWallet,
        onAddCoin: onAddCoin,
      ),
    ),
  );
}

class _SettingsSheetBody extends StatelessWidget {
  const _SettingsSheetBody({
    required this.account,
    required this.onRename,
    required this.onAddWallet,
    required this.onAddCoin,
  });

  final WalletAccount account;

  /// 改名入口：与账户切换弹层同款流程——点这里关弹层再弹改名框。
  final VoidCallback onRename;

  /// 添加钱包 / 添加币种：复用主菜单同款动作（关弹层后由调用方打开向导）。
  final VoidCallback onAddWallet;
  final VoidCallback onAddCoin;

  /// 备份助记词：先关弹层（einz「弹层不叠弹层」）。已设锁屏码则弹验证门，
  /// 通过后进两步展示流程；未设则弹知情选择弹窗（老板 2026-12-14）——
  /// 不再强制先设 PIN：PIN 挡不住攻击者（他自己设一个就能看），是否设置
  /// 留给用户根据环境安全自行决定，弹窗提供「设置锁屏码 / 继续查看」两个
  /// 按钮，直接关闭弹窗则什么也不做。
  ///
  /// 关弹层会销毁本弹层的 context，后续弹窗/通知一律改用**根 Navigator 的
  /// context**（pop 前同步抓取，常驻不销毁）——此前在原 context 上判
  /// `mounted`，弹层一关就全部短路，「输完 PIN 后没有任何页面出来」即此因。
  Future<void> _backup(BuildContext context) async {
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.pop(context);
    final db = LocalDatabase.shared;
    final l10n = AppLocalizations.of(root)!;
    final lock = AppLockService(db);
    final hasPin = await lock.hasConfig && await lock.isSetup;
    if (!hasPin) {
      if (!root.mounted) return;
      // 用底部弹层而不是 AlertDialog（老板 2026-12-14）：与项目其他选择
      // 弹层形态一致；点击外部同样关闭、什么也不做。
      final choice = await showModalBottomSheet<_NoPinChoice>(
        context: root,
        backgroundColor: Colors.white,
        builder: (context) => SheetFrame(
          child: SafeArea(
            child: Padding(
              // 标题上距 14 与其他弹层统一（老板 2026-12-15；backup 弹层
              // 同款 14）：标题居中，不会压到左上角 32px 关闭钮
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Text(
                      l10n.walletBackupNoPinTitle,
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
                  // 两个按钮左右横排、等宽等高（老板 2026-12-14）
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, _NoPinChoice.setup),
                          child: Text(l10n.walletBackupSetupPin),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          // 红色警示（老板 2026-12-15）：无 PIN 复现助记词
                          // 是高风险动作，与发送弹窗的红色按钮同款
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.error,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () =>
                              Navigator.pop(context, _NoPinChoice.view),
                          child: Text(l10n.walletBackupContinueView),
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
      if (choice == _NoPinChoice.view) {
        // 继续查看：无 PIN 直接进展示流程（老板 2026-12-14 知情选择）
        if (!root.mounted) return;
        await showMnemonicBackupSheet(root, account: account);
        return;
      }
      if (choice != _NoPinChoice.setup || !root.mounted) return;
      // 设置锁屏码（einz 同款设置弹窗）；关闭弹窗后若确实设好了，顺势
      // 走正常验证门进展示流程，省一次重复点击。
      await showWalletSetLockDialog(
        root,
        payload: walletPlaceholderPayload(),
        db: db,
      );
      if (!root.mounted) return;
      if (!await lock.hasConfig || !await lock.isSetup) return;
    }
    if (!root.mounted) return;
    final pin = await promptLockCode(
      root,
      db: db,
      title: l10n.walletBackupGateTitle,
      hint: l10n.walletBackupGateHint,
    );
    if (pin == null || !root.mounted) return;
    await showMnemonicBackupSheet(root, account: account);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SheetFrame(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom * 0.5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 标题行：账户名称居中 + 右上关闭钮（einz 弹层同款）
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Center(
                // 钱包名旁放改名入口（老板 2026-12-09：从钱包卡面挪来，
                // 卡片只保留切换/拖拽，改名收进设置弹层）；关闭钮由 SheetFrame
                // 统一钉在弹层左上角
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      account.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Clickable(
                      behavior: HitTestBehavior.opaque,
                      onTap: onRename,
                      circle: true,
                      child: const SizedBox(
                        width: 28,
                        height: 28,
                        child: Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 设置条目区（老板 2026-12-19）：重命名钱包 / 添加钱包 / 添加币种 /
            // 复现助记词（或私钥），复用主菜单的 l10n 文案
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SettingsEntry(
                    icon: Icons.edit_outlined,
                    title: l10n.assetPageRenameTitle,
                    onTap: onRename,
                  ),
                  _SettingsEntry(
                    icon: Icons.account_balance_wallet_outlined,
                    title: l10n.assetPageMenuAddWallet,
                    onTap: onAddWallet,
                  ),
                  _SettingsEntry(
                    icon: Icons.add_circle_outline,
                    title: l10n.assetPageAddCoin,
                    onTap: onAddCoin,
                  ),
                  _SettingsEntry(
                    icon: Icons.lock_outline,
                    title: isPrivateKeyAccount(account)
                        ? l10n.walletBackupPrivateKeyAction
                        : l10n.walletBackupMnemonic,
                    onTap: () => _backup(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 设置弹层的单条条目：图标 + 标题 + 右侧箭头，淡灰圆角底（原备份入口行同款）。
class _SettingsEntry extends StatelessWidget {
  const _SettingsEntry({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Clickable(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          // 默认底色（老板 2026-12-12）：淡灰填充，不再用边框线——
          // 边框给人「这是输入框」的暗示
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: Colors.black87),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// 账户设置弹层：标题 = 账户名称 + 旁边改名入口 + 右上关闭钮；下方为账户设置内容区。
///
/// 「备份助记词」入口（老板 2026-12-09）：点击走锁屏码验证门，通过后弹出
/// 两步展示流程（风险提示 → 按住显示）。验证门与主菜单共用同一份实现
/// （wallet_backup_sheet.dart 的 showMnemonicBackupWithGate，老板 2026-12-21）。
///
/// 原先的币种列表（显示开关 + 拖拽排序 + 添加币种入口）已移除——资产页
/// 已提供等价入口：可见长卡/隐藏圆卡的显示开关、列表拖拽排序、以及
/// 长卡与圆卡之间的「添加新币种」按钮（老板 2026-12-09）。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/clickable.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import 'wallet_backup_sheet.dart';
import 'wallet_store.dart';

/// 弹出账户设置弹层。
Future<void> showWalletSettingsSheet(
  BuildContext context, {
  required WalletAccount account,
  required VoidCallback onRename,
  required VoidCallback onAddWallet,
  required VoidCallback onAddCoin,
}) {
  return showDawnBottomSheet<void>(
    context: context,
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

  /// 备份助记词：先关弹层（einz「弹层不叠弹窗」），再走共用验证门。
  /// pop 前同步抓取根 Navigator 的 context（常驻不销毁）——弹层一关原
  /// context 就失效，后续弹窗/通知一律用它（老板 2026-12-21 抽共用函数）。
  Future<void> _backup(BuildContext context) async {
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.pop(context);
    await showMnemonicBackupWithGate(root, account: account);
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

/// 账户设置弹层：标题 = 账户名称 + 旁边改名入口 + 右上关闭钮；下方为账户设置内容区。
/// 当前为占位容器（说明文案），将来放助记词显示等账户级信息。
///
/// 原先的币种列表（显示开关 + 拖拽排序 + 添加币种入口）已移除——资产页
/// 已提供等价入口：可见长卡/隐藏圆卡的显示开关、列表拖拽排序、以及
/// 长卡与圆卡之间的「添加新币种」按钮（老板 2026-12-09）。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/clickable.dart';
import '../widgets/sheet_close_button.dart';
import 'wallet_store.dart';

/// 弹出账户设置弹层。
Future<void> showWalletSettingsSheet(
  BuildContext context, {
  required WalletAccount account,
  required VoidCallback onRename,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: _SettingsSheetBody(account: account, onRename: onRename),
    ),
  );
}

class _SettingsSheetBody extends StatelessWidget {
  const _SettingsSheetBody({required this.account, required this.onRename});

  final WalletAccount account;

  /// 改名入口：与账户切换弹层同款流程——点这里关弹层再弹改名框。
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom * 0.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 标题行：账户名称居中 + 右上关闭钮（einz 弹层同款）
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none, // 关闭钮上移 10px 后不被 Stack 裁掉
              children: [
                Center(
                  // 钱包名旁放改名入口（老板 2026-12-09：从钱包卡面挪来，
                  // 卡片只保留切换/拖拽，改名收进设置弹层）
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(account.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 16)),
                      const SizedBox(width: 4),
                      Clickable(
                        behavior: HitTestBehavior.opaque,
                        onTap: onRename,
                        circle: true,
                        child: const SizedBox(
                          width: 28,
                          height: 28,
                          child: Icon(Icons.edit_outlined,
                              size: 16, color: Colors.black87),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  right: -10,
                  top: -10,
                  child: SheetCloseButton(),
                ),
              ],
            ),
          ),
          // 占位说明：将来在此放助记词显示等账户级信息
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Text(
              AppLocalizations.of(context)!.assetPageCoinsSettingsHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }
}

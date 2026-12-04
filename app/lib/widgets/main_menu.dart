/// 钱包全局 chrome（einz 锁屏页/聊天页/SetupPage 同款交互的钱包版）：
/// 右上角 ☰ 主菜单（语言/关于/退出）+ 关于弹层 + 退出确认框 + 语言切换。
///
/// 资产页与向导页共用同一份实现，保证菜单项、弹层与交互跨页面一致。
library;

import 'dart:io' show exit;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../brand_logo.dart';
import '../data/local_database.dart';
import '../data/locale_settings.dart';
import '../l10n/app_localizations.dart';
import 'cancel_button.dart';
import 'dialog_keyboard.dart';
import 'menu_metrics.dart';
import 'option_picker_sheet.dart';
import 'sheet_close_button.dart';
import 'top_notice.dart';

/// 右上角主菜单按钮（einz 同款：语言/关于/退出，三项弹层同源）。
class WalletMainMenuButton extends StatelessWidget {
  const WalletMainMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return PopupMenuButton<String>(
      tooltip: '',
      icon: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: const Icon(Icons.menu),
      ),
      onSelected: (value) {
        // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言崩溃）
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!context.mounted) return;
          if (value == 'locale') showWalletLocalePicker(context);
          if (value == 'about') showWalletAboutSheet(context);
          if (value == 'exit') showWalletExitDialog(context);
        });
      },
      itemBuilder: (context) {
        final langCode = Localizations.localeOf(context).languageCode;
        final labelStyle =
            TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
        return [
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'locale',
            child: Row(
              children: [
                Text(l10n.chatPageMenuLocaleLabel, style: labelStyle),
                const Spacer(),
                Text(kLocaleLabels[langCode] ?? langCode),
              ],
            ),
          ),
          const PopupMenuDivider(height: kMenuDividerHeight),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'about',
            child: Row(
              children: [
                Text(l10n.aboutPageTitle, style: labelStyle),
                const Spacer(),
                // 右侧品牌 logo：与「退出」行尾图标同大小（einz 同款）
                const BrandLogo(size: 18),
              ],
            ),
          ),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'exit',
            child: Row(
              children: [
                Text(l10n.chatPageMenuExit, style: labelStyle),
                const Spacer(),
                Icon(Icons.logout, size: 18, color: labelStyle.color),
              ],
            ),
          ),
        ];
      },
    );
  }
}

/// 关于弹层（einz AboutSheet 的钱包版：底部弹层 + 右上关闭钮 + Logo +
/// 品牌语 + 版本号）。
Future<void> showWalletAboutSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Center(
                  child: Text('关于 DAWN Wallet',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 16)),
                ),
                Positioned(
                  right: 0,
                  child: SheetCloseButton(tooltip: '关闭'),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (context, snap) {
                  final info = snap.data;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: BrandLogo(size: 72, radius: 16)),
                      const SizedBox(height: 18),
                      Text(
                        'A new dawn for digital assets.\n\n'
                        '你的密钥、你的资产——助记词只存在本机安全存储，我们无法窥视。',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(
                              color:
                                  Theme.of(context).colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                      ),
                      const SizedBox(height: 28),
                      const Divider(),
                      const SizedBox(height: 12),
                      // 版本号带构建号：报问题时两个都要（einz 同款口径）
                      Text('版本', style: Theme.of(context).textTheme.labelMedium),
                      const SizedBox(height: 4),
                      Text(info == null ? '…' : '${info.version} (${info.buildNumber})',
                          style: Theme.of(context).textTheme.bodyLarge),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 界面语言切换（einz 同款 OptionPickerSheet：选中高亮 + 对勾，点选即生效）。
Future<void> showWalletLocalePicker(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final settings = LocaleSettings(LocalDatabase.shared);
  final current = await settings.load();
  if (!context.mounted) return;
  var picked = current;
  await showOptionPickerSheet<void>(
    context: context,
    builder: (ctx) => OptionPickerSheet(
      title: l10n.chatPageMenuLocaleLabel,
      selected: current,
      options: [
        for (final option in kLocaleOptions)
          OptionPickerItem(value: option, label: kLocaleLabels[option]!),
      ],
      onApply: (value, {bool scopeAll = false}) async {
        picked = value;
        await settings.save(value);
      },
    ),
  );
  if (picked == current || !context.mounted) return;
  showTopNotice(context, l10n.chatPageLocaleSwitched(kLocaleLabels[picked]!));
}

/// 退出应用（einz 同款 Esc 兜底确认框；桌面端 File > Quit 之外的显式出口）。
Future<void> showWalletExitDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final shouldExit = await showEscDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // Esc/系统返回 = 取消（einz 同款）：maybePop 被 canPop:false 拦下时
        // 程序化补一次 pop(false)，等同点取消
        if (!didPop) Navigator.of(ctx).pop(false);
      },
      child: AlertDialog(
        title: Center(child: Text(l10n.chatPageExitTitle)),
        content: Text(l10n.chatPageExitMessage),
        actions: [
          CancelButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            style: dialogKeyboardFocusStyle(grayButtonStyle()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
            child: Text(l10n.chatPageMenuExit),
          ),
        ],
      ),
    ),
  );
  if (shouldExit == true) {
    exit(0);
  }
}

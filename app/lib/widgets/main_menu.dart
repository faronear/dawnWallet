/// 钱包全局 chrome（einz 锁屏页/聊天页/SetupPage 同款交互的钱包版）：
/// 右上角 ☰ 主菜单（语言/关于/退出）+ 关于弹层 + 退出确认框 + 语言切换。
///
/// 资产页与向导页共用同一份实现，保证菜单项、弹层与交互跨页面一致。
library;

import 'dart:io' show exit;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../brand_logo.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/locale_settings.dart';
import '../l10n/app_localizations.dart';
import '../lock_page.dart';
import 'cancel_button.dart';
import 'dialog_keyboard.dart';
import 'menu_action_rows.dart';
import 'menu_metrics.dart';
import 'option_picker_sheet.dart';
import 'set_lock_dialog.dart';
import 'sheet_close_button.dart';

/// 钱包占位锁包：锁包结构沿袭聊天时代（需 spaceKey/spaceId/entranceId），
/// 但钱包数据都在 WalletStore（Keychain），锁包只管 PIN 与时长——
/// spaceKey 用随机 32 字节，id 用 `wallet` 占位。
AppLockPayload _walletPlaceholderPayload() {
  final keyBytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  return AppLockPayload(
    spaceKeyB64: base64Encode(keyBytes),
    spaceId: 'wallet',
    entranceId: 'wallet',
  );
}

/// 推严格锁屏覆盖页（手动锁，einz chat_page._pushLockOverlay 同款）：
/// 验证通过 pop 回原页面，保留页面状态。
void _pushLockOverlay(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const LockPage(asOverlay: true, canDismiss: false)));
}

/// 弹出锁屏码设置弹窗（设置/更换/清除 PIN + 自动锁屏时长）。
Future<void> _showSetLock(BuildContext context) async {
  await showWalletSetLockDialog(
    context,
    payload: _walletPlaceholderPayload(),
    db: LocalDatabase.shared,
  );
}

/// 右上角主菜单按钮（einz 同款：语言/关于/退出，三项弹层同源）。
class WalletMainMenuButton extends StatelessWidget {
  const WalletMainMenuButton({
    super.key,
    this.onOpened,
    this.onCanceled,
  });

  /// 菜单展开/收起回调：页面用它开合背景蒙版（einz 1e09358b 同步）。
  final VoidCallback? onOpened;
  final VoidCallback? onCanceled;

  @override
  Widget build(BuildContext context) {
    // 已设锁屏码才有「锁屏/设置」两项（没设 PIN 时锁屏不激活，摆了反而误导）
    return FutureBuilder<bool>(
      future: AppLockService(LocalDatabase.shared).isSetup,
      builder: (context, snapshot) {
        final hasPin = snapshot.data ?? false;
        return PopupMenuButton<String>(
      tooltip: '',
      onOpened: onOpened,
      onCanceled: onCanceled,
      icon: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: const Icon(Icons.menu),
      ),
      onSelected: (value) {
        // 菜单因「选中」而关闭时 onCanceled 不会触发——这里同样收起蒙版
        onCanceled?.call();
        // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言崩溃）
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!context.mounted) return;
          if (value == 'lock') _pushLockOverlay(context);
          if (value == 'setLock') _showSetLock(context);
          if (value == 'locale') showWalletLocalePicker(context);
          if (value == 'about') showWalletAboutSheet(context);
          if (value == 'exit') showWalletExitDialog(context);
        });
      },
      itemBuilder: (context) {
        final l10n = AppLocalizations.of(context)!;
        final langCode = Localizations.localeOf(context).languageCode;
        final labelStyle =
            TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
        return [
          // 立即锁屏：仅已设锁屏码时显示——没设 PIN 时锁屏不激活，摆了反而误导
          if (hasPin)
            PopupMenuItem(
              mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'lock',
              child: Row(
                children: [
                  Text(l10n.menuLockNow, style: labelStyle),
                  const Spacer(),
                  Icon(Icons.lock_outline, size: 18, color: labelStyle.color),
                ],
              ),
            ),
          // 锁屏码设置：始终显示——没设 PIN 时它就是设置入口（老板 2026-12-04：
          // 此前误把它也 gate 进 hasPin，导致"没设 PIN → 无处设置"死锁）
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'setLock',
            child: Row(
              children: [
                Text(l10n.chatPageSetLockTitle, style: labelStyle),
                const Spacer(),
                Icon(Icons.password, size: 18, color: labelStyle.color),
              ],
            ),
          ),
          const PopupMenuDivider(height: kMenuDividerHeight),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'locale',
            child: MenuLocaleRow(
              label: l10n.chatPageMenuLocaleLabel,
              value: kLocaleLabels[langCode] ?? langCode,
            ),
          ),
          const PopupMenuDivider(height: kMenuDividerHeight),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'about',
            child: MenuAboutRow(label: l10n.aboutPageTitle),
          ),
          PopupMenuItem(
            mouseCursor: SystemMouseCursors.click,
            height: kMenuRowHeight,
            value: 'exit',
            child: MenuExitRow(label: l10n.chatPageMenuExit),
          ),
        ];
          },
        );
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
  // 界面随 notifier 立即重建，切换即时可感知，无需通知条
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
        await settings.save(value);
      },
    ),
  );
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

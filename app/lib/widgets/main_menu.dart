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
import 'package:url_launcher/url_launcher.dart';

import '../app_lock_enforcer.dart';
import '../brand_logo.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/locale_settings.dart';
import '../data/lock_timer.dart';
import '../l10n/app_localizations.dart';
import 'cancel_button.dart';
import 'dialog_keyboard.dart';
import 'menu_action_rows.dart';
import 'menu_metrics.dart';
import 'option_picker_sheet.dart';
import 'set_lock_dialog.dart';
import 'sheet_close_button.dart';
import 'sheet_metrics.dart';
import 'top_notice.dart';
import '../walletconnect/wc_service.dart' show WcService;
import '../walletconnect/wc_ui.dart' show showWcSessionsSheet;

/// 钱包占位锁包：锁包结构沿袭聊天时代（需 spaceKey/spaceId/entranceId），
/// 但钱包数据都在 WalletStore（Keychain），锁包只管 PIN 与时长——
/// spaceKey 用随机 32 字节，id 用 `wallet` 占位。
AppLockPayload walletPlaceholderPayload() {
  final keyBytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  return AppLockPayload(
    spaceKeyB64: base64Encode(keyBytes),
    spaceId: 'wallet',
    entranceId: 'wallet',
  );
}

/// 锁屏徽标/菜单行的档位文字：**只用量纲单位** d/h/m/s（einz _burnBadgeText
/// 同款：不随界面语言变化，横向更省）。取能整除的最大单位。
String lockBadgeText(int seconds) {
  if (seconds >= 86400 && seconds % 86400 == 0) return '${seconds ~/ 86400}d';
  if (seconds >= 3600 && seconds % 3600 == 0) return '${seconds ~/ 3600}h';
  if (seconds >= 60 && seconds % 60 == 0) return '${seconds ~/ 60}m';
  return '${seconds}s';
}

/// 弹出安全码设置弹窗（设置/更换/清除 PIN + 自动锁屏时长）。
Future<void> _showSetLock(BuildContext context, {LocalDatabase? db}) async {
  await showWalletSetLockDialog(
    context,
    payload: walletPlaceholderPayload(),
    db: db ?? LocalDatabase.shared,
  );
}

/// 右上角主菜单按钮（einz 同款：语言/关于/退出，三项弹层同源）。
///
/// [showPin]：资产页传 true——菜单多一行「安全码」（右侧锁图标 + 当前时长，
/// 点击弹设置弹窗）。wizard/lock 页不传：PIN 与那些页面无关（老板 2026-12-04）。
///
/// PIN 行自查自治：与顶栏 [LockAppBarButton] 同款，监听执法器 configRevision
/// 并从 DB 重读。旧版只在 build 时 FutureBuilder 读一次、靠宿主 onPinChanged
/// 回调刷新——向导页清 PIN 后资产页没 rebuild，菜单就一直显示旧的时长，
/// 要等别处触发 rebuild 才消失（老板 2026-12-07）。
class WalletMainMenuButton extends StatefulWidget {
  const WalletMainMenuButton({
    super.key,
    this.onOpened,
    this.onCanceled,
    this.showPin = false,
    this.db,
    this.onAddCoin,
    this.onRename,
    this.onAddWallet,
    this.onBackup,
    this.onDelete,
    this.showWalletConnect = false,
    this.hasWallet = true,
  });

  /// 菜单展开/收起回调：页面用它开合背景蒙版（einz 1e09358b 同步）。
  final VoidCallback? onOpened;
  final VoidCallback? onCanceled;

  final bool showPin;

  /// 「添加新币种」回调：非 null 时菜单显示该条目（仅资产页传入——
  /// 添加币种与向导/锁屏页无关，老板 2026-12-09）。
  final VoidCallback? onAddCoin;

  /// 「重命名当前钱包」回调：非 null 时菜单显示该条目（仅资产页传入——
  /// 直接弹改名框，与设置弹层里的改名入口同一动作，老板 2026-12-20）。
  final VoidCallback? onRename;

  /// 「添加新钱包」回调：非 null 时菜单显示该条目（仅资产页传入——
  /// 通往新建账户向导，老板 2026-12-09）。
  final VoidCallback? onAddWallet;

  /// 「备份助记词」回调：非 null 时菜单显示该条目（仅资产页传入）。
  /// 老板 2026-12-21 下架设置按钮后，备份入口从设置弹层挪到这里。
  final VoidCallback? onBackup;

  /// 「删除钱包」回调：非 null 时菜单显示该条目（仅资产页传入，老板
  /// 2026-12-27）。
  final VoidCallback? onDelete;

  /// WalletConnect 会话管理入口：仅资产页传入 true——向导页还没有钱包/连接，
  /// 不显示该菜单项（老板 2026-12-26）。
  final bool showWalletConnect;

  /// 当前是否存在可操作的钱包：false（如误入 No wallet 空态）时，
  /// 需要钱包的功能项不再静默失效或打开空弹层，统一弹「请先添加钱包」
  ///（老板 2026-12-28；主菜单仍保留全部入口）。
  final bool hasWallet;

  /// 测试注入用；默认 `LocalDatabase.shared`。
  final LocalDatabase? db;

  @override
  State<WalletMainMenuButton> createState() => _WalletMainMenuButtonState();
}

class _WalletMainMenuButtonState extends State<WalletMainMenuButton> {
  bool _hasPin = false;
  int _lockSeconds = kLockSeconds;

  @override
  void initState() {
    super.initState();
    AppLockEnforcer.instance.configRevision.addListener(_onConfigChanged);
    // 向导/启动页 showPin=false 不显示 PIN 行，别无谓读库：
    // 这些页面可能用注入的测试 DB，读 LocalDatabase.shared 会触发平台通道
    if (widget.showPin) _reload();
  }

  @override
  void dispose() {
    AppLockEnforcer.instance.configRevision.removeListener(_onConfigChanged);
    super.dispose();
  }

  /// 任何路径改 PIN/时长都会回报执法器并广播；这里以 DB 为唯一真相源自查。
  /// 只读不回报：回报要走写库路径，挂在这里会形成广播回环。
  void _onConfigChanged() {
    if (widget.showPin) _reload();
  }

  Future<void> _reload() async {
    bool hasPin;
    int seconds;
    try {
      final service = AppLockService(widget.db ?? LocalDatabase.shared);
      hasPin = await service.isSetup;
      seconds = await service.loadLockSeconds();
    } catch (_) {
      if (!mounted) return;
      setState(() => _hasPin = false);
      return;
    }
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      _lockSeconds = seconds;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _buildMenu(context, hasPin: _hasPin, lockSeconds: _lockSeconds);
  }

  Widget _buildMenu(
    BuildContext context, {
    required bool hasPin,
    required int lockSeconds,
  }) {
    return Padding(
      // 高亮区离窗口边缘留 8px（与标题 Logo / 返回箭头一致），图标位置不变
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: PopupMenuButton<String>(
        padding: const EdgeInsets.symmetric(vertical: 8),
        tooltip: '',
        onOpened: widget.onOpened,
        onCanceled: widget.onCanceled,
        icon: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: const Icon(Icons.menu),
        ),
        onSelected: (value) {
          // 菜单因「选中」而关闭时 onCanceled 不会触发——这里同样收起蒙版
          widget.onCanceled?.call();
          // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言崩溃）
          Future<void>.delayed(const Duration(milliseconds: 300), () {
            if (!context.mounted) return;
            // 无钱包时：依赖钱包的功能项统一反馈，绝不静默无反应，也不
            // 绕过页面直接打开 WalletConnect 会话弹层（老板 2026-12-28）
            if (!widget.hasWallet &&
                const {
                  'addCoin',
                  'rename',
                  'backup',
                  'delete',
                  'walletConnect',
                }.contains(value)) {
              showTopNotice(
                context,
                AppLocalizations.of(context)!.walletRequiredNotice,
              );
              return;
            }
            if (value == 'setLock') {
              // 弹窗落盘后集中回报执法器并广播；本组件自行监听重读 DB
              _showSetLock(context, db: widget.db);
            }
            if (value == 'locale') showWalletLocalePicker(context);
            if (value == 'about') showWalletAboutSheet(context);
            if (value == 'exit') showWalletExitDialog(context);
            if (value == 'addCoin') widget.onAddCoin?.call();
            if (value == 'rename') widget.onRename?.call();
            if (value == 'addWallet') widget.onAddWallet?.call();
            if (value == 'backup') widget.onBackup?.call();
            if (value == 'delete') widget.onDelete?.call();
            if (value == 'walletConnect') showWcSessionsSheet(context);
          });
        },
        itemBuilder: (context) {
          final l10n = AppLocalizations.of(context)!;
          final langCode = Localizations.localeOf(context).languageCode;
          return [
            PopupMenuItem(
              mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'locale',
              child: MenuLocaleRow(
                label: l10n.chatPageMenuLocaleLabel,
                value: kLocaleLabels[langCode] ?? langCode,
              ),
            ),
            // 语言与 PIN 之间不放分割线（老板 2026-12-06）——同组操作紧凑排列
            if (widget.showPin)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'setLock',
                child: Row(
                  children: [
                    Text(l10n.chatPagePinLabel, style: menuLabelStyle(context)),
                    const Spacer(),
                    Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                    if (hasPin) ...[
                      const SizedBox(width: 4),
                      menuValue(
                        lockBadgeText(lockSeconds),
                        menuValueStyle(context),
                      ),
                    ],
                  ],
                ),
              ),
            // 添加新币种（老板 2026-12-09）：仅资产页显示
            if (widget.onAddCoin != null)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'addCoin',
                child: Row(
                  children: [
                    Text(l10n.assetPageAddCoin, style: menuLabelStyle(context)),
                    const Spacer(),
                    // 双圆叠层 = 代币叠加在链上的语义（比裸加号更"token"）
                    Icon(
                      Icons.add_circle_outline,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // 添加新钱包（老板 2026-12-09）：紧随添加币种之后（同属钱包管理组）
            if (widget.onAddWallet != null)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'addWallet',
                child: Row(
                  children: [
                    Text(
                      l10n.assetPageMenuAddWallet,
                      style: menuLabelStyle(context),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // WalletConnect 会话管理（老板 2026-12-24 M1，EVM-only）：
            // 仅资产页显示，向导页不出现（老板 2026-12-26）
            if (widget.showWalletConnect && WcService.instance.isAvailable)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'walletConnect',
                child: Row(
                  children: [
                    Text(l10n.wcTitle, style: menuLabelStyle(context)),
                    const Spacer(),
                    Icon(
                      Icons.link_rounded,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // 重命名当前钱包（老板 2026-12-20）：仅资产页显示；
            // 文案与设置弹层里的改名入口共用 assetPageRenameTitle，点击
            // 直接弹改名框（不再打开设置弹层）。
            if (widget.onRename != null)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'rename',
                child: Row(
                  children: [
                    Text(
                      l10n.assetPageRenameTitle,
                      style: menuLabelStyle(context),
                    ),
                    const Spacer(),
                    // 改名语义：与设置弹层里的编辑图标同款
                    Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // 备份助记词（老板 2026-12-21）：设置弹层下架后唯一的备份入口，
            // 与钱包管理组同列，紧随添加币种之后
            if (widget.onBackup != null)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'backup',
                child: Row(
                  children: [
                    Text(
                      // 统一口径（老板 2026-12-27）：助记词/私钥都叫「复现密钥」
                      l10n.walletBackupRevealAction,
                      style: menuLabelStyle(context),
                    ),
                    const Spacer(),
                    // 三个点+钥匙 = 复现助记词/私钥（与钱包弹层的备份卡同款，
                    // 老板 2026-12-27：Icons.key 与私钥导入标记冲突，改用它）
                    Icon(
                      Icons.password,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // 删除钱包（老板 2026-12-27）：钱包管理组垫底；确认流程
            // （名称+PIN）在资产页侧实现
            if (widget.onDelete != null)
              PopupMenuItem(
                mouseCursor: SystemMouseCursors.click,
                height: kMenuRowHeight,
                value: 'delete',
                child: Row(
                  children: [
                    Text(
                      l10n.walletDeleteAction,
                      style: menuLabelStyle(context),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: menuLabelStyle(context).color,
                    ),
                  ],
                ),
              ),
            // 与 About/Exit 分组之间的分割线保留
            const PopupMenuDivider(height: kMenuDividerHeight),
            PopupMenuItem(
              mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'about',
              child: MenuAboutRow(label: l10n.assetPageMenuAbout),
            ),
            PopupMenuItem(
              mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'exit',
              child: MenuExitRow(label: l10n.chatPageMenuExit),
            ),
          ];
        },
      ),
    );
  }
}

/// 下载地址固定 latest 标签（老板 2026-12-19）：发版后旧链接永远指最新包。
const String _kDownloadUrl =
    'https://github.com/faronear/dawnWallet/releases/tag/latest';

/// 关于弹层（einz AboutSheet 的钱包版：底部弹层 + 右上关闭钮 + Logo +
/// 品牌语 + 版本号）。
Future<void> showWalletAboutSheet(BuildContext context) {
  return showDawnBottomSheet<void>(
    context: context,
    builder: (context) => SheetFrame(
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 关闭钮由 SheetFrame 统一钉在弹层左上角
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Center(
                child: Text(
                  AppLocalizations.of(context)!.aboutPageTitle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snap) {
                    final info = snap.data;
                    final l10n = AppLocalizations.of(context)!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(
                          child: BrandLogo(
                            size: 72,
                            radius: 16,
                            background: BrandLogo.navyBackground,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          l10n.aboutTagline,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                        const SizedBox(height: 28),
                        const Divider(),
                        const SizedBox(height: 12),
                        // 版本号带构建号：报问题时两个都要（einz 同款口径）
                        _AboutInfoRow(
                          label: l10n.aboutVersionLabel,
                          value: info == null
                              ? '…'
                              : '${info.version} (${info.buildNumber})',
                        ),
                        const SizedBox(height: 12),
                        // 下载地址（老板 2026-12-19）：固定 latest 标签，
                        // 点按唤起外部浏览器
                        _AboutInfoRow(
                          label: l10n.aboutDownloadLabel,
                          value: _kDownloadUrl,
                          onTap: () => launchUrl(
                            Uri.parse(_kDownloadUrl),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 关于弹层里「标签： 值」的左右对齐行（einz _InfoRow 同款：baseline 对齐，
/// 标签小字弱化色，值可长按选中复制；onTap 非空则整行可点、值显品牌蓝）。
class _AboutInfoRow extends StatelessWidget {
  const _AboutInfoRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: onTap == null
              // 普通行：值右对齐 + 可长按选中复制（einz _InfoRow 同款）
              ? SelectableText(
                  value,
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodyLarge,
                )
              : InkWell(
                  onTap: onTap,
                  mouseCursor: SystemMouseCursors.click,
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: const Color(0xFF2271F7),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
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

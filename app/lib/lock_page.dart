import 'dart:async';
import 'widgets/menu_metrics.dart';
import 'widgets/sheet_metrics.dart';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_lock_enforcer.dart';
import 'widgets/cancel_button.dart';
import 'widgets/dialog_keyboard.dart';
import 'brand_logo.dart';
import 'widgets/brand_gradient_background.dart';
import 'wallet/asset_page.dart';
import 'wallet/wallet_store.dart';
import 'wallet/wallet_wizard.dart';
import 'widgets/main_menu.dart' show showWalletAboutSheet;
import 'widgets/wait_frame.dart';
import 'data/app_lock.dart';
import 'data/local_database.dart';
import 'data/locale_settings.dart';
import 'l10n/app_localizations.dart';
import 'widgets/menu_action_rows.dart';
import 'widgets/menu_scrim.dart';
import 'widgets/option_picker_sheet.dart';

/// 锁屏页：输入 PIN 解密 Space Key 包 → 进入聊天页。
/// 连续错误锁定倒计时（恢复码功能已按老板决策删除）。
///
/// [asOverlay]：true = 覆盖锁屏（手动锁 / 后台切回超时 / 前台 idle 超时，
/// 三个入口共用 chat_page 的 _pushLockOverlay；验证通过 pop 回聊天页，保留消息
/// 状态）；false = 冷启动锁屏（验证通过 pushReplacement 进聊天页）。
/// **两个入口都真验 PIN**（2026-10-23 修：覆盖锁屏曾因早退先于验证而任意码可进）。
///
/// [canDismiss]：false = 严格锁屏——返回手势/返回键都被 PopScope 挡掉，必须输对
/// PIN 才回聊天。**三个入口全传 false**（冷启动锁屏、顶栏手动锁屏、切后台超时
/// 自动锁；老板 2026-09-16 要求"强化安全性"；2026-09-20 实测冷启动与自动锁那两条
/// 漏了，一点返回箭头就能绕过锁屏）。true（默认）仅作兼容保留，生产无调用点。
/// 未设置 PIN（无锁包）时恒定可退，否则会死锁在提示页。
class LockPage extends StatefulWidget {
  const LockPage(
      {super.key, this.asOverlay = false, this.canDismiss = true, this.db});

  final bool asOverlay;

  /// 是否允许不输 PIN 就退出锁屏（返回手势/返回键）。
  final bool canDismiss;

  /// 测试注入用；默认新建（生产路径）。
  final LocalDatabase? db;

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  late final AppLockService _lock;
  final _pin = TextEditingController();
  final _pinFocus = FocusNode(); // 锁屏激活即聚焦（弹键盘待输入，不用先点一下输入框）
  bool _busy = false;
  String? _error;
  int _lockSeconds = 0;
  Timer? _ticker;
  bool _noLock = false; // 未设置 PIN（无锁包）：锁屏不激活
  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;

  /// 锁屏内容顶部留白的自适应范围（屏高 6% 钳到此区间，einz 同款，老板
  /// 2026-12-07）：桌面全屏/大屏取上限 50，小屏/键盘弹出时落到下限 16。
  static const double _kTopGapMin = 16;
  static const double _kTopGapMax = 50;

  @override
  void initState() {
    super.initState();
    // 冷启动锁屏页（asOverlay=false）也是"屏幕已锁"：回报根部执法器，
    // 期间不排 idle timer（不叠第二层锁屏）；离场时给它一个完整新窗口。
    if (!widget.asOverlay && AppLockEnforcer.instance.isStarted) {
      AppLockEnforcer.instance.setColdStartLockVisible(true);
    }
    _lock = AppLockService(widget.db ?? LocalDatabase.shared);
    // 锁屏仅在设置过 PIN（有锁包）时激活：无锁包（向导跳过 PIN 的明文配置）
    // 不显示解锁表单，避免"无法解锁、跳不出去"的死锁
    _lock.isSetup.then((ok) {
      if (mounted && !ok) setState(() => _noLock = true);
    });
    _refreshLockSeconds();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _refreshLockSeconds());
  }

  @override
  void dispose() {
    if (!widget.asOverlay && AppLockEnforcer.instance.isStarted) {
      AppLockEnforcer.instance.setColdStartLockVisible(false);
    }
    _ticker?.cancel();
    _pin.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _refreshLockSeconds() async {
    final s = await _lock.remainingLockSeconds;
    if (!mounted) return;
    if (s != _lockSeconds) {
      setState(() => _lockSeconds = s);
      if (s == 0) {
        // 连续错误锁定倒计时结束 → 输入框重新可用：自动把焦点交还它
        // （否则还得手动点一下输入框才弹键盘）。焦点只能等重建后再给——
        // 本帧里输入框仍是 enabled:false，requestFocus 会被忽略
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _pinFocus.requestFocus();
        });
      }
    }
  }

  Future<void> _enterChat(String pin) async {
    // **先验证、后导航**——两个入口都必须真验 PIN（2026-10-23 修严重回归：
    // 多空间重构 213bc8c4 把 unlockVault 挪进本方法时，asOverlay 的早退留在了
    // 验证之前 → 覆盖锁屏（手动锁/后台锁/idle 锁共用 _pushLockOverlay）输任意
    // 码都能进，5 次错误锁定也一并绕过；冷启动那条一直是真验的，bug 只藏在
    // 覆盖锁屏里）。错码走 unlockVault 的 FormatException → 防爆破计数 + 红字。
    await _lock.unlockVault(pin); // 验证 PIN；钱包路由不需要 Vault 内容
    if (!mounted) return;
    if (widget.asOverlay) {
      // 覆盖锁屏（手动锁/后台超时/idle 锁）：验证通过 pop 回聊天页，保留消息状态
      Navigator.of(context).pop();
      return;
    }
    // 冷启动锁屏：解锁成功 → 进资产页（钱包路由；2026-12-03 聊天栈裁剪）。
    // 无账户 → 进钱包向导（注释与代码一致；2026-12-06 修死循环：原来推
    // StartupGate，但锁包还在 SQLite → 启动门又见 isSetup=true → 再推锁屏页，
    // 锁屏↔启动门互推死循环。新 Keychain 前缀下账户为空+锁包仍在的场景必踩）。
    final accounts = await WalletStore.loadAccounts();
    if (!mounted) return;
    if (accounts.isEmpty) {
      // 在替换路由**之前**捕获根 Navigator：pushReplacement 后本 State 已卸载，
      // onDone 里再用 `mounted`/`context` 都会失效（2026-12-06 实测：导入完成
      // 后卡死在向导页——闭包里的 if (!mounted) return 短路了进资产页的导航）。
      final navigator = Navigator.of(context);
      navigator.pushReplacement(MaterialPageRoute(
        builder: (_) => WalletWizard(onDone: (_) async {
          // 向导完成=账户已写入 WalletStore → 直接进资产页（不再回启动门）
          final fresh = await WalletStore.loadAccounts();
          navigator.pushReplacement(MaterialPageRoute(
            builder: (_) => AssetPage(initialAccountId: fresh.keys.first),
          ));
        }),
      ));
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => AssetPage(initialAccountId: accounts.keys.first),
    ));
  }

  Future<void> _unlock() async {
    if (_busy || _pin.text.isEmpty) return;
    final pin = _pin.text;
    // 位数不足立刻红字返回，不跑 Argon2id（老板 2026-12-10）。真实 PIN 必 ≥6 位
    // （设置时强制，且这是公开规则），短 PIN 不可能正确，不计入防爆破失败次数
    // 也不降低安全性。文案沿用「锁屏码错误」，不暴露"位数不足"这一差异；
    // 无计算要跑，故不进 _busy（不闪旋转图标）。
    if (pin.length < AppLockService.pinMinLength) {
      setState(() => _error = AppLocalizations.of(context)!.lockPageWrongPin);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // 关键：先让「旋转图标 + 清红字」这一帧真正画上屏，再开始验证。
    // unlockVault 里的 Argon2id（pwhash）是同步 CPU 计算，直接跑会占满 UI isolate，
    // setState 标记的 dirty 帧迟迟得不到渲染。waitFramePainted 连等两帧，
    // 规避"调用时已有一帧在画"的竞态（光标闪烁、水波纹等周期性产帧）。
    await waitFramePainted();
    if (!mounted) return;
    // 再让旋转图标**实际转几帧**（~150ms）才开始验证：indeterminate spinner
    // 第 0 帧弧长为 0——Argon2id 一跑就冻结 UI isolate 一整秒，不先转几帧，
    // 图标就冻在空白处直到验证结束，看起来像"图标消失"（einz 2026-12-10
    // 实测两轮的根因，与颜色无关；验证本身约 1 秒，此延迟可忽略）。
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    try {
      await _enterChat(pin); // 内部走 unlockVault（多空间需要整个 Vault）
      // 成功路径**不复位 _busy**：_enterChat 里只是发起 Navigator.pop /
      // pushReplacement，路由过渡动画期间本页仍在屏上。若此刻复位，旋转图标会
      // 提前消失、按钮状态跳变（文字变深蓝），而新页面还没进来（老板 2026-12-10）。
      // 保持 _busy=true 直到本页卸载即可，卸载后 setState 也不会再调用。
    } on AppLockLockedException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false; // 失败要放开按钮让用户重试
        _error = AppLocalizations.of(context)!.lockPageTooManyAttempts(e.remainingSeconds);
      });
    } on AppLockException catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      // 异常里带的是中文技术串，按下机器码取本地化文案再显示
      setState(() {
        _busy = false;
        _error = switch (e.code) {
              AppLockErrorCode.wrongPin => l10n.lockPageWrongPin,
              AppLockErrorCode.noPin => l10n.lockPageNoPinSet,
              AppLockErrorCode.other => l10n.lockPageUnlockFailed(e.message),
            };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = AppLocalizations.of(context)!.lockPageUnlockFailed('$e');
      });
    }
  }

  /// 顶栏 ☰：语言切换 + 退出应用（与对话页菜单同款布局：标签靠左、
  /// 当前值靠右，标签用 onSurfaceVariant 淡色）。
  Widget _buildMenu(AppLocalizations l10n) {
    return Padding(
      // 高亮区离窗口边缘留 8px（与共享主菜单/标题 Logo 一致），图标位置不变
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: PopupMenuButton<String>(
        padding: const EdgeInsets.symmetric(vertical: 8),
        // tooltip:'' 压掉 Material 内置默认提示"Show menu/显示菜单"
        // （老板 2026-10-24：删 tooltip 决策的漏网——不传时框架自动加默认）
        tooltip: '',
        // 菜单按钮：框架内部用 InkWell 且不接受 mouseCursor 参数，只能自己包一层
        // （覆盖视觉上的可点区＝图标本身；外圈 12px 留白仍是箭头）
        icon: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: const Icon(Icons.menu),
        ),
        onSelected: (value) {
          // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言崩溃）
          Future<void>.delayed(const Duration(milliseconds: 300), () {
            if (!mounted) return;
            // 菜单因「选中」而关闭时 onCanceled 不会触发——同样收起蒙版
            setState(() => _menuOpen = false);
            if (value == 'locale') _showLocalePicker();
            if (value == 'about') showWalletAboutSheet(context);
            if (value == 'exit') _showExitAppDialog();
          });
        },
        onOpened: () => setState(() => _menuOpen = true),
        onCanceled: () => setState(() => _menuOpen = false),
        itemBuilder: (context) {
          // 语言当前值：取实际生效 locale 的语言码 → 中文/English 名
          final langCode = Localizations.localeOf(context).languageCode;
          // 三行菜单的样式与组件均与对话页共用（menu_action_rows.dart）
          return [
            PopupMenuItem(mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'locale',
              child: MenuLocaleRow(
                label: l10n.chatPageMenuLocaleLabel,
                value: kLocaleLabels[langCode] ?? langCode,
              ),
            ),
            const PopupMenuDivider(height: kMenuDividerHeight),
            // 关于与退出一组（都在分割线下方，退出垫底）——与对话页/向导页菜单一致
            PopupMenuItem(mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'about',
              child: MenuAboutRow(label: l10n.assetPageMenuAbout),
            ),
            PopupMenuItem(mouseCursor: SystemMouseCursors.click,
              height: kMenuRowHeight,
              value: 'exit',
              child: MenuExitRow(label: l10n.chatPageMenuExit),
            ),
          ];
        },
      ),
    );
  }

  /// 顶栏 🌐：切换界面语言（中文/English，即时生效——
  /// localeNotifier 通知 EinzApp 重建 MaterialApp，锁屏页语言随之刷新）。
  Future<void> _showLocalePicker() async {
    final settings = LocaleSettings(widget.db ?? LocalDatabase.shared);
    final current = await settings.load();
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    // 不再弹「已切换」通知：界面当场变成新语言，通知多余（老板 2026-12-04）。
    // 与对话页同一个弹层组件（选中项高亮 + 对勾 + 右上关闭钮）。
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

  /// 顶栏标题：Logo（点它 = 打开「关于秘境」弹层）+ 页面标题。
  ///
  /// Logo 可点（老板 2026-10-17）：锁屏态也能看版本号/服务器地址/一句话说明——
  /// 顶栏菜单里的「关于秘境」之外，左上角 Logo 本身就是第二个入口（与对话页顶栏
  /// 同款：Tooltip + InkWell + 四周留白）。绕开 AppBar 的 leading：严格锁屏下
  /// 不显示返回箭头，Logo 是标题栏里唯一稳定的常驻图标。
  Widget _buildAppBarTitle(AppLocalizations l10n) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 高亮区离窗口边缘留 8px（与返回箭头一致），Logo 位置不变
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: InkWell(
            onTap: () => showWalletAboutSheet(context),
            mouseCursor: SystemMouseCursors.click,
            // 高亮：42×42 圆角正方形，高度与标题高亮一致（28 Logo + 四周 7 留白）
            borderRadius: BorderRadius.circular(12),
            child: const Padding(
              padding: EdgeInsets.all(7),
              child: BrandLogo(size: 28),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(l10n.appPageTitle,
              // 与资产页同款标题字体（20 是主题默认值，资产页显式 17/w700）
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  /// 退出应用（等价 TUI /exit）：确认后彻底关闭（锁屏页无聊天可回，不回任何页）。
  Future<void> _showExitAppDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final shouldExit = await showEscDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          // Esc/系统返回 = 取消（老板 2026-11-26）：maybePop 被 canPop:false
          // 拦下时程序化补一次 pop(false)，等同点取消；点外面仍被
          // barrierDismissible:false 挡住，误触保护不变。
          if (!didPop) Navigator.of(ctx).pop(false);
        },
        child: AlertDialog(
          // 标题居中（老板 2026-09-25：弹窗标题一律居中，不居左）
          title: Center(child: Text(l10n.chatPageExitTitle)),
          content: Text(l10n.chatPageExitMessage),
          actions: [
            CancelButton(
              autofocus: true, // 销毁类弹窗：初始焦点在取消上，Enter 走安全项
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // 严格锁屏（canDismiss=false）也不能挡无 PIN 的情况：否则「尚未设置锁屏码」
    // 提示页会死锁——退不出去也解锁不了。无锁包时恒定可退。
    final canDismiss = widget.canDismiss || _noLock;
    // 未设置 PIN（无锁包）：锁屏不激活——提示原因，不显示解锁表单
    if (_noLock) {
      return MenuScrim(
        visible: _menuOpen,
        child: Scaffold(
        appBar: AppBar(
          // 与其他页面一致：Logo 在标题栏左侧 + 标题（页面中间不再放大 Logo）
          // titleSpacing:0 去掉框架默认 16px，让 Logo 左边距与资产页一致
          titleSpacing: 0,
          title: _buildAppBarTitle(l10n),
          actions: [_buildMenu(l10n)],
        ),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12), // 与 einz 最新锁屏方案一致（上下 12，左右仍与其他页统一 8）
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.lock_open, size: 56),
              const SizedBox(height: 12),
              Text(l10n.lockPageNoPinSet,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16)),
            ],
          ),
        ),
        ),
      );
    }
    final locked = _lockSeconds > 0;
    // 品牌渐变背景（wizard 同款）+ 菜单蒙版
    return BrandGradientBackground(
      child: MenuScrim(
      visible: _menuOpen,
      child: PopScope(
      // 手动锁屏（canDismiss=false）：返回手势/返回键不生效，只能输对 PIN 回去
      // （解锁走 _enterChat 的 Navigator.pop——直接 pop 不受 PopScope 限制）
      canPop: canDismiss,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          // 透明：让渐变背景透上来（渐变在 Scaffold 之下铺满整屏含顶栏）
          backgroundColor: Colors.transparent,
          elevation: 0,
          // 严格锁屏不显示返回箭头（点了也会被挡，留着只会误导）
          automaticallyImplyLeading: canDismiss,
          // 与其他页面一致：Logo 在标题栏左侧 + 标题（页面中间不再放大 Logo）
          // titleSpacing:0 去掉框架默认 16px，让 Logo 左边距与资产页一致
          titleSpacing: 0,
          title: _buildAppBarTitle(l10n),
          actions: [_buildMenu(l10n)],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kSheetMaxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 12), // 与 einz 最新锁屏方案一致（上下 12，左右仍与其他页统一 8）
              child: Builder(builder: (context) {
                // 顶部留白 = 可用屏高的 6%，钳在 _kTopGapMin~_kTopGapMax：
                // 桌面全屏/大屏接近 50，输入区不再"挤在上方"；小屏或键盘弹出
                // （可用高度骤减）时落到 16（einz 同款，老板 2026-12-07）。
                final availableHeight = MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom;
                final topGap = clampDouble(
                    availableHeight * 0.06, _kTopGapMin, _kTopGapMax);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Flexible（loose）：空间富余时取满 topGap；小屏/键盘弹出把
                    // 可用高度挤到连 16px 都放不下时，留白自动收缩让位、不溢出。
                    Flexible(child: SizedBox(height: topGap)),
                    Text(l10n.lockPagePinPrompt,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 24),
                  // 连续错误锁定：倒计时提示（原来挂在输入框的 labelText 上，现已移除 label）
                  if (locked) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(l10n.lockPageLockedSeconds(_lockSeconds),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.red, fontSize: 13)),
                    ),
                    // 冻结期间才提示「忘记锁屏码」的恢复路径（老板 2026-10-23）：
                    // 忘 PIN = 本设备密钥包密码学上报废（无恢复副本），唯一路径是
                    // 卸载重装 + 邀请码 + 共享口令重新加入（服务端判重按 install_uid，
                    // 卸载重装换新 uid 才不再撞 ENTRANCE_ALREADY_EXISTS）。
                    // 只在冻结时出现：连续输错正说明用户可能真忘了，此刻告知不打断、
                    // 不误导；平时挂着反而会暗示"忘 PIN 有捷径"，削弱 PIN 威慑。
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(l10n.lockPageForgotPinHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                  ],
                  TextField(
                    controller: _pin,
                    // 进入锁屏页即聚焦输入框 → 直接弹键盘等待输入（老板要求 2026-09-14：
                    // 此前要手动点一下输入框才出键盘）；冷启动锁屏与后台切回覆盖锁屏都生效
                    focusNode: _pinFocus,
                    autofocus: true,
                    obscureText: true,
                    enabled: !locked,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    // 居中 + 大字号 + 字距（老板 2026-09-15）：像输手机验证码那样——
                    // PIN 是短数字串，靠左小字既不明显也不好确认位数
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, letterSpacing: 8),
                    decoration: const InputDecoration(
                      // 无 labelText（老板 2026-09-15）：上边框里不再挂"锁屏码"提示——
                      // 提示已在上方 lockPagePinPrompt 说过一遍，输入框只管输数字
                      border: OutlineInputBorder(),
                      // 白底：渐变背景上透明底看不清输入内容（老板 2026-12-06）
                      filled: true,
                      fillColor: Colors.white,
                      // 上下加高，字大之后不至于挤边
                      contentPadding: EdgeInsets.symmetric(vertical: 18),
                    ),
                    onSubmitted: (_) => _unlock(),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    // busy 时禁用置灰（与其他提交按钮同款体验，老板 2026-12-10
                    // 拍板推翻早前"保持深蓝可点外观"的取舍——那曾被误读为没有
                    // 反馈）。重入另有 _unlock 内部的 _busy 守卫，禁用双保险。
                    onPressed: (locked || _busy) ? null : _unlock,
                    // 文字前的图标槽等宽（18×18）：闲时解锁图标、忙时旋转图标，
                    // 只换图标不动文字，按钮宽度与文字位置始终不变（老板 2026-12-10，
                    // 比"busy 时替换/叠加图标"更稳——后者会让文字位移或消失）。
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: _busy
                              ? CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  // 禁用态是浅灰底，图标必须用**实色深灰**才可见
                                  //（白色圈只在深蓝可点底上成立）。
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)
                              : const Icon(Icons.lock_open, size: 18),
                        ),
                        const SizedBox(width: 8),
                        Text(l10n.lockPageUnlock),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 13)),
                  ],
                  ],
                );
              }),
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}

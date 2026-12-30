import 'dart:async';
import 'dart:io' show exit;

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:dawn_shared/dawn_shared.dart' show pwhashRunsInIsolate;

import 'widgets/brand_loading_body.dart';
import 'widgets/brand_gradient_background.dart';
import 'brand_logo.dart';
import 'app_lock_enforcer.dart';
import 'theme/brand_tokens.dart';
import 'data/app_lock.dart';
import 'data/local_database.dart';
import 'data/local_reset.dart';
import 'data/locale_settings.dart';
import 'l10n/app_localizations.dart';
import 'lock_page.dart';
import 'widgets/dialog_keyboard.dart';
import 'widgets/dismiss_keyboard.dart';
import 'widgets/cancel_button.dart';
import 'widgets/top_notice.dart';
import 'wallet/asset_page.dart';
import 'wallet/coin_sheet_draft_store.dart';
import 'wallet/wallet_store.dart';
import 'wallet/wallet_wizard.dart';
import 'walletconnect/wc_models.dart' show wcCurrentAccount;
import 'walletconnect/wc_service.dart' show WcService;
import 'walletconnect/wc_ui.dart' show showWcProposalSheet, showWcRequestSheet;

/// DAWN Wallet 入口（2026-12-03 重写：einz 聊天栈裁剪后只剩本地钱包逻辑）。
///
/// 启动流程：初始化本地库 → 检查是否已设置启动锁 → 已设置进锁屏页
/// （PIN 解密 Vault），未设置直接进钱包路由（有账户 → 资产页；无 → 向导）。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Argon2id 移入后台 isolate（2026-12-10 同步 einz 1d7d6941）：解锁/设码约
  // 1 秒的计算不再冻结 UI——旋转图标连续转、反馈帧正常上屏。默认 false 是为
  // widget 测试环境（FakeAsync 里后台 isolate 回包送不进事件循环会挂起），
  // 生产在此打开。
  pwhashRunsInIsolate = true;
  // 恢复上次的币种弹层抽屉选择（纯 UI 元数据）：await 是为了资产页首轮
  // 余额查询就能拿到选择器，别用 unawaited 留竞态（2026-12-14 老板拍板）。
  // 失败一律吞掉（2026-12-14 评审）：这一步在 runApp 之前，异常抛出去就是
  // 卡死在启动画面——连启动门那个「初始化失败/重试」入口都进不去。纯 UI
  // 偏好丢了重来即可，用户不会察觉。
  try {
    await CoinSheetDraftStore.load();
  } catch (_) {}
  runApp(const DawnApp());
}

class DawnApp extends StatefulWidget {
  const DawnApp({super.key});

  @override
  State<DawnApp> createState() => _DawnAppState();
}

class _DawnAppState extends State<DawnApp> {
  Locale? _locale;
  AppLinks? _appLinks;
  StreamSubscription<Uri?>? _wcLinkSub;
  int? _shownWcProposalId;
  int? _shownWcRequestId;

  @override
  void initState() {
    super.initState();
    _initLocale();
    localeNotifier.addListener(_onLocaleChanged);
    // 根部锁屏执法器（2026-12-07 方案 A）：闲置计时/后台重锁不再依赖资产页，
    // 到点在根 Navigator 上盖 LockPage——向导、任何弹窗/弹层上都照锁。
    AppLockEnforcer.instance.start();
    _initWalletConnect();
  }

  @override
  void dispose() {
    localeNotifier.removeListener(_onLocaleChanged);
    _wcLinkSub?.cancel();
    WcService.instance.pendingProposal.removeListener(_onWcProposal);
    WcService.instance.pendingRequest.removeListener(_onWcRequest);
    super.dispose();
  }

  /// WalletConnect 根部初始化（老板 2026-12-24 M1）：
  /// 监听 `wc:` 深链配对、连接提案审批弹层；无 Project ID 时静默跳过。
  Future<void> _initWalletConnect() async {
    if (!WcService.instance.isAvailable) return;
    try {
      await WcService.instance.init();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    WcService.instance.pendingProposal.addListener(_onWcProposal);
    WcService.instance.pendingRequest.addListener(_onWcRequest);
    _appLinks = AppLinks();
    // 深链流错误兜底：不处理会以未捕获异常冒出（评审 #4）
    _wcLinkSub = _appLinks!.uriLinkStream.listen(_onWcUri, onError: (_) {});
    Uri? initial;
    try {
      initial = await _appLinks!.getInitialLink();
    } catch (_) {
      return;
    }
    // async gap 后复查：销毁竞态下不再对已拆除的根状态发起配对（评审 #9）
    if (!mounted) return;
    _onWcUri(initial);
  }

  void _onWcUri(Uri? uri) {
    if (uri == null || uri.scheme != 'wc') return;
    WcService.instance.pair(uri).catchError((_) {});
  }

  void _onWcProposal() {
    final proposal = WcService.instance.pendingProposal.value;
    if (proposal == null || proposal.id == _shownWcProposalId) return;
    final ctx = AppLockEnforcer.navigatorKey.currentContext;
    if (ctx == null) {
      // 导航器尚未构建（启动早期）：主动拒绝，不让请求滞留到 dApp 超时
      // （评审 #5；ValueNotifier 不重发，错过即永久错过）
      WcService.instance.reject(proposal).catchError((_) {});
      return;
    }
    wcCurrentAccount().then((account) {
      if (!ctx.mounted) return;
      if (account == null) {
        // 无可用账户：主动拒绝，不让 dApp 干等到超时、本地 pending 也不再滞留
        // （评审 #6，老板 2026-12-25 拍板全修）
        WcService.instance.reject(proposal).catchError((_) {});
        return;
      }
      // 确认要真正弹出前才记「已展示」：解析失败还能重试
      _shownWcProposalId = proposal.id;
      showWcProposalSheet(
        ctx,
        proposal: proposal,
        account: account,
      );
    }).catchError((_) {
      _shownWcProposalId = null;
      WcService.instance.reject(proposal).catchError((_) {});
    });
  }

  void _onWcRequest() {
    final request = WcService.instance.pendingRequest.value;
    if (request == null || request.id == _shownWcRequestId) return;
    final ctx = AppLockEnforcer.navigatorKey.currentContext;
    if (ctx == null) {
      // 同提案口径：导航器未构建也主动拒绝，不滞留（评审 #5）
      WcService.instance.rejectRequest(request).catchError((_) {});
      return;
    }
    // 通知条与文案在 await 前同步捕获（async 间隙后 context 不可靠）
    final overlay = Overlay.of(ctx, rootOverlay: true);
    final errorMessage =
        AppLocalizations.of(ctx)?.walletErrorRequest ?? 'Request failed';
    WcService.instance.resolveRequestAccount(request).then((account) {
      if (!ctx.mounted) return;
      if (account == null) {
        // 无可用账户：主动拒绝（EIP-1193 4001 同款），dApp 立即拿到明确结果
        WcService.instance
            .rejectRequest(
              request,
              message: 'No matching wallet account',
            )
            .catchError((_) {});
        return;
      }
      // 确认要真正弹出前才记「已展示」：解析失败还能重试
      _shownWcRequestId = request.id;
      showWcRequestSheet(
        ctx,
        request: request,
        account: account,
      );
    }).catchError((_) {
      // 解析账户失败不能静默吞掉：弹层不出、dApp 会一直干等——
      // 重置 id 允许重试，并给用户错误提示。
      _shownWcRequestId = null;
      if (overlay.mounted) {
        showTopNoticeOn(overlay, errorMessage, failed: true);
      }
    });
  }

  void _onLocaleChanged() {
    _initLocale();
  }

  Future<void> _initLocale() async {
    final settings = LocaleSettings(LocalDatabase.shared);
    final pref = await settings.load();
    if (!mounted) return;
    setState(() {
      // 偏好只有 zh/en（无 system 档）；无存档时 load() 已按系统语言兜底
      _locale = Locale(pref);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DAWN Wallet',
      // 根部锁屏执法器用它抓根 Navigator push 锁屏覆盖页
      navigatorKey: AppLockEnforcer.navigatorKey,
      // 根部交互信号（2026-12-07 方案 A）：点/滑由根 Listener 抓（含二级页、
      // 弹窗、弹层），滚轮滚动由滚动通知抓（指针事件抓不到滚轮）；打字由
      // 键盘事件抓（输入框在向导/弹窗里，没有本页控制器可挂）。
      builder: (context, child) {
        child = NotificationListener<ScrollUpdateNotification>(
          onNotification: (_) {
            AppLockEnforcer.instance.notifyInteraction();
            return false;
          },
          child: Focus(
            onKeyEvent: (_, _) {
              AppLockEnforcer.instance.notifyInteraction();
              return KeyEventResult.ignored;
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => AppLockEnforcer.instance.notifyInteraction(),
              child: child,
            ),
          ),
        );
        // 点输入区外收键盘（老板 2026-12-22）：挂根部一次，覆盖所有页面
        // （向导/锁屏/资产页）、弹窗、弹层；translucent 不抢子节点手势。
        return DismissKeyboard(child: child);
      },
      // 关掉 Flutter 默认的 DEBUG 角标（右上角斜条）：该角标只是 debug 模式
      // 提示，正式 App Store 截图/提审不允许出现（有被拒先例）；
      // debug 与正式包的其他差异（性能、断言）不受影响。
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          // DAWN 品牌主色（语义 token，见 theme/brand_tokens.dart——换主题色
          // 只改 token 一处，这里与所有引用点自动跟随）
          seedColor: BrandTokens.brandPrimary,
          brightness: Brightness.light,
        ).copyWith(
          // DAWN 冷光主色调：电蓝 primary + 薰衣草/青强调，navy 系表面
          secondary: const Color(0xFF8B7CF6), // 薰衣草强调
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFFE5E1FA), // 薰衣草浅容器
          onSecondaryContainer: const Color(0xFF2A2354),
          tertiary: const Color(0xFF00C2D1), // 青强调（亮缘高光同系）
          onTertiary: Colors.white,
          tertiaryContainer: const Color(0xFFD8F3F6),
          onTertiaryContainer: const Color(0xFF0A2E33),
          surface: const Color(0xFFF7F8FC), // 冷白基调表面
          surfaceContainerLowest: const Color(0xFFFFFFFF),
          surfaceContainerLow: const Color(0xFFF3F5FA),
          surfaceContainer: const Color(0xFFEEF1F8),
          surfaceContainerHigh: const Color(0xFFE8EBF4),
          surfaceContainerHighest: const Color(0xFFE1E5F0),
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F8FC), // 冷白纸感背景（navy 系亮面）
        // 全局关闭水波纹（老板 2026-12-08）：只去掉点击扩散波纹，悬停/按住
        // 变色反馈不受影响；个别想要波纹的地方可单点覆盖 InkRipple
        splashFactory: NoSplash.splashFactory,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F8FC),
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF1E2A44)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          // 悬停不泛灰（老板 2026-12-30）：M3 默认把 ThemeData.hoverColor
          // 混进 filled 输入框底色，看起来像禁用不可编辑；全局关掉，
          // 输入框一律保持自身 fillColor
          hoverColor: Colors.transparent,
          labelStyle: const TextStyle(fontSize: 16, color: Color(0xFF5A6580)),
          hintStyle: const TextStyle(color: Color(0xFFA6AEC4)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFDCE0EC)), // 冷灰描边
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            // 输入框焦点描边=选中/高亮语义色（焦点高亮属"选中/高亮"语义，统一）
            borderSide: const BorderSide(color: BrandTokens.activeColor, width: 1.6),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 50),
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            shape: const StadiumBorder(),
            // 提交按钮背景=选中/主操作语义色（主题 token，见 theme/brand_tokens.dart）
            backgroundColor: BrandTokens.activeColor,
          ).copyWith(
            mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
          ),
        ),
        // ── 桌面端鼠标光标：可点的一律手型（einz 同款）──
        //
        // 背景：Flutter 的 Material 按钮在桌面端**默认不会**变手型，所以同一
        // 界面里有的地方是手型、有的还是箭头，用户得靠猜。集中治理：按钮与
        // ListTile 走 Theme（一处覆盖），裸手势走 Clickable，InkWell 逐处补
        // mouseCursor（见 widgets/clickable.dart 的文件头注释）。
        //
        // 只改光标，不动命中测试/布局/配色 → 想撤销删掉这一段即可。
        iconButtonTheme: const IconButtonThemeData(
          style: ButtonStyle(mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click)),
        ),
        textButtonTheme: const TextButtonThemeData(
          style: ButtonStyle(mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click)),
        ),
        elevatedButtonTheme: const ElevatedButtonThemeData(
          style: ButtonStyle(mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click)),
        ),
        outlinedButtonTheme: const OutlinedButtonThemeData(
          style: ButtonStyle(mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click)),
        ),
        listTileTheme: const ListTileThemeData(
          mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click),
        ),
        // ── 选中高亮色约定（老板 2026-12-06 定）──
        //
        // 口径三条（老板 2026-12-06 与 AI 讨论后定稿）：
        // 1. **主蓝统一**：「代表被选中/已启用/主操作」的高亮态一律用**实心**
        //    选中色——引用语义 token `theme/brand_tokens.dart` 的 `BrandTokens.
        //    activeColor`（当前值=电光蓝；界面代码不直接引物理色，将来换色/上
        //    多主题只改 token 一处，老板 2026-12-06）。透明/低浓度主色叠浅底
        //    会显银灰、不显眼（老板实测），故实心。
        //    当前落点：选项弹层选中行、账户卡选中态、币种开关轨道、FilledButton、
        //    向导创建卡、输入框焦点描边、安全码双标签「更改」段。
        // 2. **控件留层次**：滑块、轨道这类"控件强调色"**不并入**选中色——Material
        //    派生蓝比 activeColor 略沉，与主蓝形成控件/动作的深浅差，是特性不是
        //    bug（时长轴原点+时长标签 vs 提交按钮的对比，老板 2026-12-06 确认）。
        // 3. **警示/次要语义独立**：粉（secondary/error）= 危险操作警示、紫
        //    （#8B7CF6）= 第二动作区分色，都不参与选中色统一。
        // ⚠ Switch 不适用实心主色——全局 switchTheme 试验过整块实心 thumb/track，
        // 发紫显眼且不像开关（老板 2026-12-06 否决）；开关只在开启态染 trackColor。
      ),
      locale: _locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const StartupGate(),
    );
  }
}

/// 启动门：查本地库锁状态后分流（锁屏 / 钱包路由）。
class StartupGate extends StatefulWidget {
  const StartupGate({super.key, this.db});

  /// 测试注入用本地库；生产为 null（内部建真实库）。
  final LocalDatabase? db;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  LocalDatabase? _db;
  bool? _hasLock;
  String? _initError; // 本地库初始化失败（isSetup 抛错）→ 展示重试页（不误进向导）
  int _retryCount = 0; // 自动重试计数（含连接重建），耗尽后转失败页

  /// 账户加载 future 缓存在 State：语言切换等任何重建不再新建 future
  /// （否则 FutureBuilder 重置回加载页、AssetPage 状态全丢，老板 2026-12-08）。
  /// 仅 _check() 里按需重建（向导新建账户回来自查后需要重新读取）。
  Future<Map<String, WalletAccount>>? _accountsFuture;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final db = widget.db ?? LocalDatabase.shared;
    if (!mounted) return;
    // 库打不开（迁移抛错/文件损坏）不能永远停在加载页：捕获后自动重试，
    // 耗尽后转失败页给"试试手气/清空数据"（不误进向导——配置并未丢失）。
    bool hasLock;
    try {
      hasLock = await AppLockService(db).isSetup;
    } catch (e) {
      if (!mounted) return;
      if (_retryCount < 4) {
        _retryCount++;
        // 重试前**重建数据库连接**（移植 einz 2026-12-11）：失败可能是连接
        // 本身 wedged（句柄泄漏/竞态卡死）——光重跑查询救不回来，先 close
        // 旧连接再建新的（close 失败不阻塞：hardReset 同款尽力而为）。
        // 库文件真损坏时重建也无用，耗尽后仍落到"清空数据"。
        try {
          await db.close();
        } catch (_) {}
        LocalDatabase.resetShared();
        await Future<void>.delayed(const Duration(seconds: 1));
        if (mounted) _check();
      } else {
        setState(() => _initError = e.toString());
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _db = db;
      _hasLock = hasLock;
      _accountsFuture = WalletStore.loadAccounts();
    });
  }

  /// 失败后的重试：重置计数 + `_check()`（einz 定稿交互，2026-12-12 移植）。
  ///
  /// [showLoading]：「试试手气」按钮点击 = true，先切回 Logo 旋转加载态
  /// （用户点了按钮，需要看到"正在做事"的反馈）；弹窗取消的隐式重试 = false，
  /// 界面停在原失败页不闪加载页。
  Future<void> _retryAfterFailure({required bool showLoading}) async {
    if (!mounted) return;
    _retryCount = 0;
    if (showLoading) {
      setState(() {
        _initError = null;
        _db = null; // 回到加载态：Logo 旋转页
      });
    }
    await _check();
  }

  /// 彻底关闭应用（硬重置后本进程的库已不可用，重启才能重新初始化）。
  Future<void> _exitApp() async {
    // 给硬重置的收尾留一拍，避免退出动作打断未完成的 IO
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(0);
  }

  // 逃生口（einz 同款）：本地库打不开把 App 锁死在启动页。确认后两条路：
  // ① 本地库还能打开 → 按行清（resetLocalData）后**原地**回向导；② 打不开
  // → 兜底 hardResetLocalData（关连接 + 删库文件 + 清安全存储）+ resetShared
  // 重建空库连接进向导；重建后首次查询仍失败 = 环境彻底坏，才退出应用。
  // 两条路都**不可逆**，故先过确认弹窗。
  Future<void> _clearLocalDataEscape() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showEscDialog<bool>(
      context: context,
      barrierDismissible: false, // 不可逆的清空：禁点弹窗外误触
      builder: (ctx) => AlertDialog(
        // 标题居中（einz 弹窗同款）
        title: Center(child: Text(l10n.startupFailedClearDataTitle)),
        content: Text(l10n.startupFailedClearDataMessage),
        actions: [
          // 取消钮与提交钮同一块头（grayButtonStyle 最小 96x50，与全局
          // FilledButton 主题一致），只靠颜色区分——原先的裸 TextButton
          // 没有灰底、高度也偏小（einz main.dart 同弹窗同款，2026-12-12）
          CancelButton(
            autofocus: true, // 销毁类弹窗：初始焦点在取消上，Enter 走安全项
            onPressed: () => Navigator.of(ctx).pop(false),
            style: dialogKeyboardFocusStyle(grayButtonStyle()),
          ),
          FilledButton(
            style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final db = widget.db ?? LocalDatabase.shared;
    try {
      await resetLocalData(db); // 库还能打开：清完可原地重来
    } catch (_) {
      // 库打不开：删库文件兜底，然后**重建空库连接**（drift 惰性打开会在
      // 新文件上建全新库），复用路①的原地回向导；重建后首次查询仍失败 =
      // 环境彻底坏，才退出应用让用户重开。
      await hardResetLocalData(db);
      if (!mounted) return;
      LocalDatabase.resetShared();
      try {
        await LocalDatabase.shared.customSelect('SELECT 1').get();
      } catch (_) {
        await _exitApp();
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _initError = null;
      _retryCount = 0;
      _db = null; // 回加载态，_check 重新起步（全新空库 → 向导）
    });
    _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_initError != null) {
      // 本地库初始化失败：品牌渐变 + Logo（与启动加载页同布局），错误文案
      // 居中，下方并排「重试」「清空本机数据」。不误进向导——配置并未丢失。
      final l10n = AppLocalizations.of(context)!;
      return Scaffold(
        body: Container(
          decoration: BrandGradientBackground.decoration,
          child: SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 2),
                const BrandLogo(size: 96, radius: 24),
                const Spacer(flex: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    // 友好文案不展示技术细节（einz 定稿口径）；原始错误留在日志
                    l10n.startupFailed,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      color: Colors.white,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                // 双按钮（einz 定稿交互）：「试试手气」= 重试（带 Logo 旋转
                // 加载态）；「清空数据」= 直接走清空流程（确认弹窗，不自动
                // 重试）。红色留给破坏性操作，重试是常规出口。
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: () => _retryAfterFailure(showLoading: true),
                      child: Text(l10n.startupFailedRetry),
                    ),
                    const SizedBox(width: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                      ),
                      onPressed: _clearLocalDataEscape,
                      child: Text(l10n.startupFailedClearData),
                    ),
                  ],
                ),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      );
    }
    if (_db == null) {
      // 启动加载：旋转 Logo + 小字说明（标准金蓝渐变背景，与全 app 统一）
      return Scaffold(
          body: BrandLoadingBody(
              text: AppLocalizations.of(context)!.loadingOpeningWallet));
    }
    // 有锁包 → 锁屏页（canDismiss=false：返回键/手势都挡掉，必须输对 PIN）
    if (_hasLock!) return LockPage(canDismiss: false, db: _db);
    // 无锁：看本地有无助记词账户——有 → 资产页；无 → 钱包向导
    return FutureBuilder<Map<String, WalletAccount>>(
      future: _accountsFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Scaffold(
              body: BrandLoadingBody(text: AppLocalizations.of(context)!
                  .loadingAccounts));
        }
        final accounts = snap.data ?? {};
        if (accounts.isEmpty) {
          return WalletWizard(onDone: (_) => _check(), db: _db);
        }
        // 冷启动后新建的首个账户：默认进它（accounts map 保序，first = 最先建的；
        // 新建完成回这里时 accounts 已含新账户，AssetPage 自己以 initialAccountId
        // 初始化 _currentId）
        return AssetPage(
          initialAccountId: accounts.keys.first,
          onAllAccountsDeleted: _check,
        );
      },
    );
  }
}

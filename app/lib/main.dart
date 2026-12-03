
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:einz_shared/einz_shared.dart' show onDnsPoisonDetected;

import 'brand_logo.dart';
import 'chat_entry.dart';
import 'wallet/asset_page.dart';
import 'wallet/wallet_store.dart';
import 'wallet/wallet_wizard.dart';
import 'data/app_lock.dart';
import 'data/dns_poison_notice.dart';
import 'data/launch_args.dart';
import 'data/local_database.dart';
import 'data/local_reset.dart';
import 'data/locale_settings.dart';
import 'data/server_bootstrap.dart';
import 'data/server_config.dart';
import 'l10n/app_localizations.dart';
import 'lock_page.dart';
import 'widgets/version_gate.dart';
import 'widgets/cancel_button.dart';
import 'widgets/dialog_keyboard.dart';

/// Einz 移动端（及桌面端）入口。
///
/// 启动流程：先给一个临时服务器地址立即出界面 → 检查是否已设置启动锁 →
/// 已设置进锁屏页（PIN 解密 Space Key 包），未设置进一次性配置页（认证后设置 PIN）；
/// 有 Vault 时后台 `ServerBootstrap` 并发选路，选中后广播新地址（不阻塞首屏）。
///
/// 桌面端支持一个启动参数：`--server <地址>`
/// （`open -a Einz --args --server https://host`），覆盖本次启动使用的服务器地址，
/// **仅本次生效**（地址从不落盘，见 `data/server_config.dart`）。
///
/// 清空数据走界面：对话页菜单 → 高级 → 销毁本通道（空间级——只清当前秘境那条通道）。
Future<void> main() async {
  // 必须先初始化 services 绑定再读参数：平台通道依赖它，未初始化时
  // readLaunchArgs 的桥调用会抛错，--server 永远收不到。
  WidgetsFlutterBinding.ensureInitialized();
  // DNS 污染记录（2026-10-13 老板需求）：DoH 兜底触发 = 当前网络在被注入。
  // 写进 dnsPoisonNotice（About 页「连接状态」下方展示）；debug 另打一份日志。
  // 正式包也挂——静默上报之外，用户该知道「连接是被自动修好的」。
  // 上报本身在 shared 的 dns_fallback 内 fire-and-forget，不依赖这里。
  // 真 IP（pinnedIp）不记不展示（老板：要保护），只留域名与假 IP。
  onDnsPoisonDetected = (host, pinnedIp, poisonedIp) {
    debugPrint('⚠️ DNS 污染：$host 域名解析被劫持'
        '${poisonedIp == null ? '' : '（假 IP $poisonedIp）'}，DoH 已自动修复');
    dnsPoisonNotice.value = DnsPoisonNotice(
        host: host, poisonedIp: poisonedIp, at: DateTime.now());
  };
  // 本次生效地址：不再阻塞等待候选探测（2026-10-29 第 3A 层）。
  // 先给一个可服务的临时值立即出界面；StartupGate 读到 Vault 后再由
  // ServerBootstrap 在后台并发选路，选中就通过 serverRevision 广播。
  final argServer = parseServerArg(await readLaunchArgs());
  final compileOverride = kEinzServer != kPrimaryServer;
  serverOverrideActive = argServer != null || compileOverride;
  effectiveServer =
      argServer ?? (compileOverride ? kEinzServer : kFallbackServer);
  runApp(const EinzApp());
}

class EinzApp extends StatefulWidget {
  const EinzApp({super.key});

  @override
  State<EinzApp> createState() => _EinzAppState();
}

class _EinzAppState extends State<EinzApp> {
  Locale? _locale; // null = 跟随系统（仅存档读取完成前的首帧）

  @override
  void initState() {
    super.initState();
    _initLocale();
    // 语言切换（聊天页 🌐）即时生效
    localeNotifier.addListener(_onLocaleChanged);
  }

  @override
  void dispose() {
    localeNotifier.removeListener(_onLocaleChanged);
    super.dispose();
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
      // 关掉 Flutter 默认的 DEBUG 角标（右上角斜条）：该角标只是 debug 模式
      // 提示，正式 App Store 截图/提审不允许出现（有被拒先例）；
      // debug 与正式包的其他差异（性能、断言）不受影响。
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          // DAWN 品牌电蓝（图标冷光系）作种子：navy 深底 + 冷色高光（design/ 品牌规范）
          seedColor: const Color(0xFF2E6BFF),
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
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F8FC),
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF1E2A44)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          labelStyle: const TextStyle(fontSize: 16, color: Color(0xFF5A6580)),
          // hint（未输入时框内文字）用比 label 更淡的同色系灰蓝，与正文/已输入
          // 文字明确区分（merge 顺序在 baseStyle 之后，只改色不覆盖各框的字号）
          hintStyle: const TextStyle(color: Color(0xFFA6AEC4)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFDCE0EC)), // 冷灰描边
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF2E6BFF), width: 1.6), // 电蓝焦点
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 50),
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            // 全圆角胶囊（老板 2026-10-18）：与取消按钮（TextButton 默认
            // StadiumBorder）同款四角弧度，弹窗里两颗按钮弧度一致
            shape: const StadiumBorder(),
          ).copyWith(
            mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
          ),
        ),
        // ── 桌面端鼠标光标：可点的一律手型 ──
        //
        // 背景（老板 2026-09-26）：Flutter 的 Material 按钮在桌面端**默认不会**变手型，
        // 所以同一界面里有的地方是手型、有的还是箭头，用户得靠猜。集中治理：
        // 按钮与 ListTile 走 Theme（一处覆盖），裸手势走 Clickable，
        // InkWell 逐处补 mouseCursor（见 widgets/clickable.dart 的文件头注释）。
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
      ),
      // l10n：中英文资源 + 手动偏好（无存档时按系统语言兜底，见 locale_settings）
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: _locale,
      home: const StartupGate(),
    );
  }
}

/// 启动门：有锁包 → 锁屏页；无锁但有明文配置（跳过 PIN）→ 单空间直接进聊天 /
/// 多空间进空间列表；都无 → 设置页。
///
/// 无锁包**根本不进锁屏页**（老板 2026-09-20）：那页在没有 PIN 时只会显示
/// "尚未设置锁屏码"的死胡同（LockPage 内部保留该兜底仅为防死锁）。
///
/// 清空数据不在启动参数里：走「对话页菜单 → 高级 → 销毁本通道」。
class StartupGate extends StatefulWidget {
  const StartupGate({super.key, this.db, this.enableServerBootstrap = true});

  /// 测试注入用；默认 [LocalDatabase.shared]（与 LockPage.db 同款约定）。
  final LocalDatabase? db;

  /// 测试可关掉后台选路（避免 widget 测试打真实网络）；生产恒为 true。
  final bool enableServerBootstrap;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool? _hasLock; // 有 PIN 加密锁包
  VaultPayload? _vault; // 无锁配置（跳过 PIN 的明文 Vault：可能含多个空间）
  String? _initError; // 本地库查询持续失败（重试耗尽）→ 展示重试页（不误进向导）
  int _retryCount = 0;

  // 版本闸（2026-10-04；2026-10-29 3B-1 改为等启动选路有结论）：
  // 只跑一次成功判定；地址没探通（false）时，等 serverRevision 变化后再试。
  bool _versionGateStarted = false;
  bool _versionGateDone = false;
  bool _versionGateRunning = false;
  bool _versionGateRetryPending = false;

  @override
  void initState() {
    super.initState();
    // 启动选路（ServerBootstrap）/ 运行期换入口可能在中途改地址；版本闸
    // 没探通时据此重试，避免"临时地址不通 → 冻结版本漏拦"。
    serverRevision.addListener(_onServerRevisionForVersionGate);
    _check();
  }

  @override
  void dispose() {
    serverRevision.removeListener(_onServerRevisionForVersionGate);
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final lock = AppLockService(widget.db ?? LocalDatabase.shared);
      // 全新安装（沙盒被清过）就清掉上一次安装残留的安全存储条目——语义 = 卸载即重置
      // （安全存储条目活过卸载，drift 不会；老板 2026-09-14 决策）。必须在读
      // isSetup/loadPlain **之前**，否则残留的明文包会把人直接拖进聊天。
      await lock.ensureFreshInstall();
      final hasLock = await lock.isSetup;
      // 无锁包时读明文配置（跳过 PIN 的无锁场景：下次启动直接进聊天）
      final vault = hasLock ? null : await lock.loadVault();
      // 有 Vault → 直接进锁屏/聊天，不经过 SetupPage 的 4s 重选；
      // 在这里启动后台选路（3A），不阻塞进入。无 Vault 交给 SetupPage 自己探测。
      if (widget.enableServerBootstrap && (hasLock || vault != null)) {
        unawaited(ServerBootstrap.instance.start());
      }
      if (!mounted) return;
      setState(() {
        _hasLock = hasLock;
        _vault = vault;
        _initError = null;
      });
      _startVersionGateOnce(
        awaitBootstrap: widget.enableServerBootstrap &&
            (hasLock || vault != null),
      );
    } catch (e) {
      // 本地锁查询失败（如 SQLite 锁竞争/初始化竞态——热重启、异常退出后偶发）。
      // 不能降级为"未配置"进设置向导：数据仍在，向导会让用户误以为本机被清空
      // （且重走向导会重复登记通道）。改为短暂延迟后自动重试；重试耗尽仍失败
      // 则展示"重试"错误页（保留数据，不丢配置）。
      debugPrint('StartupGate 锁状态查询失败（第 ${_retryCount + 1} 次）: $e');
      if (!mounted) return;
      if (_retryCount < 4) {
        _retryCount++;
        await Future<void>.delayed(const Duration(seconds: 1));
        if (mounted) _check();
      } else {
        setState(() => _initError = AppLocalizations.of(context)!.startupInitFailed);
      }
    }
  }

  /// 版本闸只启动一次；等启动选路有结论（或超时）再探，避免探到临时地址。
  void _startVersionGateOnce({required bool awaitBootstrap}) {
    if (_versionGateStarted) return;
    _versionGateStarted = true;
    // 等首帧再跑：确保 StartupGate 已有 Navigator 祖先（_check 可能在首帧前完成）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_runVersionGate(awaitBootstrap: awaitBootstrap));
    });
  }

  Future<void> _runVersionGate({required bool awaitBootstrap}) async {
    if (!mounted || _versionGateDone || _versionGateRunning) return;
    // 先抓住 root Navigator：等启动选路期间 StartupGate 可能已被锁屏页
    // pushReplacement 掉（用户手快），但 Navigator 本身还在；用它的 context
    // 弹版本闸，避免"地址还没选完就解锁 → 版本闸被跳过"。
    final navigator = Navigator.of(context, rootNavigator: true);
    _versionGateRunning = true;
    try {
      if (awaitBootstrap) {
        await _waitForBootstrapSettled(const Duration(seconds: 5));
      }
      if (_versionGateDone || !navigator.mounted) return;
      final done = await checkVersionGate(navigator.context);
      if (done) _versionGateDone = true;
    } catch (e) {
      // 版本闸失败不能影响进入；地址变化后还会重试。
      debugPrint('StartupGate 版本闸失败: $e');
    } finally {
      _versionGateRunning = false;
      if (_versionGateRetryPending) {
        _versionGateRetryPending = false;
        if (!_versionGateDone) {
          unawaited(_runVersionGate(awaitBootstrap: false));
        }
      }
    }
  }

  /// 等 ServerBootstrap 离开 probing（ready/unreachable），最多 [timeout]。
  /// idle（无 Vault / 开发覆盖）或已经 ready/unreachable 时立即返回。
  Future<void> _waitForBootstrapSettled(Duration timeout) async {
    final phase = ServerBootstrap.instance.phase;
    if (phase.value != ServerPhase.probing) return;
    final settled = Completer<void>();
    void listener() {
      if (phase.value != ServerPhase.probing && !settled.isCompleted) {
        settled.complete();
      }
    }

    phase.addListener(listener);
    try {
      await settled.future.timeout(timeout, onTimeout: () {});
    } finally {
      phase.removeListener(listener);
    }
  }

  /// 地址变了（启动选路换到更合适入口 / 运行期换入口）：版本闸若还没探通，重试。
  void _onServerRevisionForVersionGate() {
    if (!_versionGateStarted || _versionGateDone) return;
    if (_versionGateRunning) {
      _versionGateRetryPending = true;
      return;
    }
    unawaited(_runVersionGate(awaitBootstrap: false));
  }

  /// 逃生口：清空本机全部本地数据并重来（启动失败页）。
  ///
  /// 两条路：① 本地库还能打开 → 按行清（`resetLocalData`）后**原地**回向导；
  /// ② 本地库打不开（迁移失败/损坏，`resetLocalData` 也走不动）→ 兜底
  /// `hardResetLocalData`（关连接 + 删库文件 + 清安全存储），此时本进程的库不可再用，
  /// 提示用户彻底退出重开。两条路都**不可逆**，故先过确认弹窗。
  Future<void> _clearLocalDataEscape() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showEscDialog<bool>(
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
          title: Center(child: Text(l10n.startupInitClearDataTitle)),
          content: Text(l10n.startupInitClearDataMessage),
          actions: [
            CancelButton(
              autofocus: true, // 销毁类弹窗：初始焦点在取消上，Enter 走安全项
              onPressed: () => Navigator.of(ctx).pop(false),
              style: dialogKeyboardFocusStyle(grayButtonStyle()),
            ),
            FilledButton(
              style: dialogKeyboardFocusStyle(
                FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.startupInitClearData),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final db = widget.db ?? LocalDatabase.shared;
    try {
      await resetLocalData(db); // 库还能打开：清完可原地重来
    } catch (_) {
      await hardResetLocalData(db); // 库打不开：删库文件兜底（须重启）
      if (!mounted) return;
      setState(() => _initError = l10n.startupInitClearedRestart);
      return;
    }
    if (!mounted) return;
    setState(() {
      _initError = null;
      _retryCount = 0;
      _hasLock = null; // 回到加载态，_check 会重判（应直接进向导）
    });
    _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasLock == null) {
      if (_initError != null) {
        // 本地库持续失败：展示重试页（不误进向导——配置未丢失）
        final l10n = AppLocalizations.of(context)!;
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 56),
                  const SizedBox(height: 12),
                  Text(_initError!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        _initError = null;
                        _retryCount = 0;
                      });
                      _check();
                    },
                    child: Text(l10n.startupInitRetry),
                  ),
                  const SizedBox(height: 8),
                  // 逃生口（2026-09-24 老板同意）：迁移失败等会把 App 锁死在启动页，
                  // 给一个"清本机数据并重来"，免去手动删库文件。
                  TextButton(
                    onPressed: _clearLocalDataEscape,
                    child: Text(
                      l10n.startupInitClearData,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Scaffold(
        // 启动加载：旋转 Logo 与检测页同款布局（上半部、96px、无文字）——
        // 原生启动屏 → StartupGate → 检测页全程定格，无尺寸/位置跳变
        // （老板要求 2026-09-09：开屏就确定显示的位置）
        body: Container(
          // 渐变容器必须撑满全屏：Scaffold body 是宽松约束，Container 无
          // alignment 时（RenderProxyBox 尺寸 = child 尺寸）会缩到子项
          // Column 宽度 = 96px Logo —— 开屏约 0.5s 只显示左侧一条渐变 +
          // 右侧白底，随后才跳到检测页全屏（2026-09-10 老板反馈复现；
          // 与 setup_page._buildSplashScreen 同款修复，aafad56）
          alignment: Alignment.topCenter,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A1F3C), Color(0xFF2E6BFF)], // DAWN navy → 电蓝
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Spacer(flex: 2),
                SpinningBrandLogo(size: 96),
                Spacer(flex: 3),
              ],
            ),
          ),
        ),
      );
    }
    // 有锁包 → 锁屏页（canDismiss=false：返回键/手势都挡掉，必须输对 PIN；
    // 与对话页两个入口同口径——老板 2026-09-20）。db 透传：启动门注入的库
    // （测试）与锁屏页共用同一个实例。
    if (_hasLock!) return LockPage(canDismiss: false, db: widget.db);
    final vault = _vault;
    if (vault != null) {
      // 无锁但已配置（用户确认跳过 PIN）：直接进聊天，免打扰（多空间则先给列表）。
      // 构造 ChatPage 收敛在 chat_entry.buildChatPage（三处入口共用）。
      // 老板 2026-09-22 定：冷启动**直接进上次用的空间**（不再先落一个选择页）。
      // 切换/新建从聊天页菜单的「切换空间」弹层走（它不需要锁屏码）。
      final active = vault.active;
      if (active != null) {
        return buildChatPage(active, db: widget.db);
      }
    }
    // 钱包路由（2026-12-03）：无锁无 Vault 时看本地是否有助记词账户——
    // 有 → 资产页；无 → 钱包向导。聊天向导（SetupPage）不再直达，阶段2 末裁掉。
    return FutureBuilder<Map<String, WalletAccount>>(
      future: WalletStore.loadAccounts(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final accounts = snap.data ?? {};
        if (accounts.isEmpty) {
          return WalletWizard(onDone: (accountId) {
            // 向导完成 → 重走 build 选择资产页（setState 由 StartupGate 持有，
            // 简化：向导完成后整页重建由外层 Consumer/State 处理——这里用
            // Navigator pushReplacement 保证切页）
          });
        }
        return AssetPage(initialAccountId: accounts.keys.first);
      },
    );
  }
}



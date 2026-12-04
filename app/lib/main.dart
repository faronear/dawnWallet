import 'package:flutter/material.dart';

import 'brand_logo.dart';
import 'data/app_lock.dart';
import 'data/local_database.dart';
import 'data/locale_settings.dart';
import 'l10n/app_localizations.dart';
import 'lock_page.dart';
import 'wallet/asset_page.dart';
import 'wallet/wallet_store.dart';
import 'wallet/wallet_wizard.dart';

/// DAWN Wallet 入口（2026-12-03 重写：einz 聊天栈裁剪后只剩本地钱包逻辑）。
///
/// 启动流程：初始化本地库 → 检查是否已设置启动锁 → 已设置进锁屏页
/// （PIN 解密 Vault），未设置直接进钱包路由（有账户 → 资产页；无 → 向导）。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DawnApp());
}

class DawnApp extends StatefulWidget {
  const DawnApp({super.key});

  @override
  State<DawnApp> createState() => _DawnAppState();
}

class _DawnAppState extends State<DawnApp> {
  Locale? _locale;

  @override
  void initState() {
    super.initState();
    _initLocale();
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
            shape: const StadiumBorder(),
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

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final db = widget.db ?? LocalDatabase.shared;
    if (!mounted) return;
    final hasLock = await AppLockService(db).isSetup;
    if (!mounted) return;
    setState(() {
      _db = db;
      _hasLock = hasLock;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_db == null) {
      // 启动加载：旋转 Logo
      return const Scaffold(
        body: Center(child: SpinningBrandLogo(size: 96)),
      );
    }
    // 有锁包 → 锁屏页（canDismiss=false：返回键/手势都挡掉，必须输对 PIN）
    if (_hasLock!) return LockPage(canDismiss: false, db: _db);
    // 无锁：看本地有无助记词账户——有 → 资产页；无 → 钱包向导
    return FutureBuilder<Map<String, WalletAccount>>(
      future: WalletStore.loadAccounts(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
              body: Center(child: SpinningBrandLogo(size: 96)));
        }
        final accounts = snap.data ?? {};
        if (accounts.isEmpty) {
          return WalletWizard(onDone: (_) => _check());
        }
        // 冷启动后新建的首个账户：默认进它（accounts map 保序，first = 最先建的；
        // 新建完成回这里时 accounts 已含新账户，AssetPage 自己以 initialAccountId
        // 初始化 _currentId）
        return AssetPage(initialAccountId: accounts.keys.first);
      },
    );
  }
}

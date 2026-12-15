import 'package:flutter/material.dart';

import '../app_lock_enforcer.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/lock_timer.dart' show kLockSeconds;
import '../l10n/app_localizations.dart';
import 'main_menu.dart' show lockBadgeText;

/// 顶栏锁屏按钮（资产页 / 向导页共用，2026-12-07 参照 einz 抽取）：
/// 锁图标 + 锁屏时长徽标（量纲单位 d/h/m/s，复用 [lockBadgeText]）。
///
/// - 未设 PIN 也恒显示（老板 2026-12-14）：只是没有时长徽标——是否设 PIN
///   留给用户按环境自决（知情选择见复现助记词入口），入口不再隐藏；
/// - 已设 PIN：单击 = 根部执法器立即锁屏（快速防护屏幕信息），长按 =
///   [onConfigure] 由宿主注入的锁屏码设置/清除弹窗；未设 PIN：单击/长按
///   都进设置弹窗（老板 2026-12-15 拍板回归原职责分工）；
/// - PIN 状态与时长组件自查自治，回调完成后自动重查刷新，并监听执法器
///   [AppLockEnforcer.configRevision]——主菜单等其他设 PIN 路径也会即时刷新。
class LockAppBarButton extends StatefulWidget {
  const LockAppBarButton({super.key, this.db, this.onConfigure});

  /// 测试注入用；默认 `LocalDatabase.shared`。
  final LocalDatabase? db;

  /// 长按回调：打开锁屏码设置/清除弹窗。完成后组件自动重查 PIN/时长。
  final Future<void> Function()? onConfigure;

  @override
  State<LockAppBarButton> createState() => _LockAppBarButtonState();
}

class _LockAppBarButtonState extends State<LockAppBarButton> {
  bool _hasPin = false;
  int _lockSeconds = kLockSeconds;

  @override
  void initState() {
    super.initState();
    // 监听执法器配置变更：设 PIN 有长按徽标、主菜单两条路径，且任何路径
    // 改完都会集中回报执法器（setPinStatus/setSeconds）。只靠长按回调自查
    // 会漏掉主菜单路径——历史上"设完 PIN 顶栏不出现按钮"即此因复发。
    AppLockEnforcer.instance.configRevision.addListener(_onConfigChanged);
    _reload();
  }

  /// 执法器广播配置变更 → 重新读库自查（DB 是唯一真相源）。
  /// 只读不回报：回报要走写库路径，挂在这里会形成广播回环。
  void _onConfigChanged() => _reload();

  @override
  void dispose() {
    AppLockEnforcer.instance.configRevision.removeListener(_onConfigChanged);
    super.dispose();
  }

  Future<void> _reload() async {
    // 徽标是可选入口：读不到 PIN 状态（例如 widget 测试没注入 db、平台通道
    // 不可用）就当未设 PIN 隐藏它，别让 initState 抛未捕获异常拖垮整页。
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

  Future<void> _configure() async {
    await widget.onConfigure?.call();
    await _reload(); // 设置/清除/改时长后标签即时刷新
  }

  @override
  Widget build(BuildContext context) {
    // IconButton 没有长按回调，包 GestureDetector 补上。
    //
    // 两种状态两种职责（老板 2026-12-15）：
    // - 已设 PIN：单击 = 立即锁屏（快速防护屏幕信息），长按 = 设置弹窗；
    //   锁图标右侧带时长徽标。
    // - 未设 PIN：恒显示裸锁图标（无徽标），单击/长按都进设置弹窗——
    //   无 PIN 无锁屏可言，按钮此刻就是设 PIN 的入口。
    // 宿主没注入 onConfigure 且未设 PIN 时无任何响应路径，去掉点击光标
    // 避免可点击外观的死按钮。
    final interactive = _hasPin || widget.onConfigure != null;
    final VoidCallback? primaryAction = _hasPin
        ? () => AppLockEnforcer.instance.lockNow()
        : (widget.onConfigure == null ? null : _configure);
    final VoidCallback? configureAction =
        widget.onConfigure == null ? null : () => _configure();
    return GestureDetector(
      onLongPress: configureAction,
      child: Semantics(
        // 读屏语义（2026-12-15）：悬浮 Tooltip 不移除后改用 Semantics 补
        // 标签和动作（InkWell 的语义排除，避免出现两个按钮节点）
        button: true,
        enabled: interactive,
        label: AppLocalizations.of(context)?.chatPagePinLabel,
        onTap: primaryAction,
        onLongPress: configureAction,
        child: InkWell(
          excludeFromSemantics: true,
          mouseCursor:
              interactive ? SystemMouseCursors.click : MouseCursor.defer,
          borderRadius: BorderRadius.circular(16),
          onTap: primaryAction,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 24),
                // 时长徽标只在已设 PIN 时显示（无 PIN 就是裸锁图标）
                if (_hasPin) ...[
                  const SizedBox(width: 1),
                  Text(lockBadgeText(_lockSeconds),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

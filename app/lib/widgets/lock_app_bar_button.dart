import 'package:flutter/material.dart';

import '../app_lock_enforcer.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/lock_timer.dart' show kLockSeconds;
import 'main_menu.dart' show lockBadgeText;

/// 顶栏锁屏按钮（资产页 / 向导页共用，2026-12-07 参照 einz 抽取）：
/// 锁图标 + 锁屏时长徽标（量纲单位 d/h/m/s，复用 [lockBadgeText]）。
///
/// - 单击 = 根部执法器立即锁屏（盖住当前任何页面/弹窗）；
/// - 长按 = [onConfigure] 由宿主注入的锁屏码设置/清除弹窗；
/// - PIN 状态与时长组件自查自治，未设 PIN 恒隐藏；回调完成后自动重查刷新，
///   并监听执法器 [AppLockEnforcer.configRevision]——主菜单等其他设 PIN 路径
///   也会即时出现/消失。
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
    if (!_hasPin) return const SizedBox.shrink();
    // IconButton 没有长按回调，包 GestureDetector 补上。
    return GestureDetector(
      onLongPress: widget.onConfigure == null ? null : _configure,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(16),
        onTap: () => AppLockEnforcer.instance.lockNow(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 24),
              const SizedBox(width: 1),
              Text(lockBadgeText(_lockSeconds),
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

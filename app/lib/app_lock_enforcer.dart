/// 根部锁屏执法器（2026-12-07，方案 A，参照 einz 81ecc137/ac64bdfb/6972cd73）：
///
/// 此前锁屏逻辑（前台闲置计时 + 后台超时重锁）住在资产页里，且到点时
/// "被弹层/二级页盖着就重排新窗口不硬锁"——后果：停在向导、新建账户弹层、
/// 任何路由式弹窗（含"验证锁屏码"）上**永不锁屏**，他人点返回即可看到账户
/// 资产（老板 2026-12-07 实测安全洞）。本类把执法上收到 App 根部：
///
/// - 闲置计时 + 生命周期监听都挂在这里，与具体页面无关；
/// - 到点直接在**根 Navigator**（[navigatorKey]）push `LockPage(asOverlay:
///   canDismiss:false)`，无论当前是资产页、向导还是任何弹窗/弹层，一律盖住；
/// - 交互信号由 main.dart 的 MaterialApp.builder 根 Listener（点/滑）、滚动
///   通知（滚轮）与键盘事件（打字）喂给 [notifyInteraction]；
/// - 豁免口：无 PIN 不锁、冷启动锁屏页已显示时不叠层、通话保持（held，
///   本 App 暂无通话调用，保留接口以备扩展）；
/// - PIN 状态/自选时长即时回报（[setPinStatus]/[setSeconds]）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'data/app_lock.dart';
import 'data/local_database.dart';
import 'data/lock_timer.dart';
import 'lock_page.dart';

/// 根部锁屏执法器（单例：一个 App 只有一个根 Navigator / 一份计时）。
class AppLockEnforcer with WidgetsBindingObserver {
  AppLockEnforcer._();

  static final AppLockEnforcer instance = AppLockEnforcer._();

  /// 根 Navigator：main.dart 的 MaterialApp.navigatorKey 传它，到点从这里
  /// push 锁屏覆盖页，盖住当前任何页面/弹窗/弹层。
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'lockEnforcer');

  final LockTimer _lockTimer = LockTimer();
  Timer? _idleTimer;

  /// enforcer push 的覆盖锁屏是否已显示（防重复 push 竞态）。
  bool _overlayShown = false;

  /// 冷启动锁屏页（StartupGate.home，asOverlay=false）是否显示。它不经过
  /// [_pushOverlay]，但同样是"屏幕已锁"——不纳入状态机的话，idle 计时从 App
  /// 启动就开始，停在冷启动锁屏页上会叠第二层锁屏。
  bool _coldStartLockShown = false;
  bool get _lockVisible => _overlayShown || _coldStartLockShown;

  /// 是否已 start（LockPage 用它避免在没挂执法器的普通 widget 测试里改状态）。
  bool get isStarted => _started;

  bool _appResumed = true;
  bool _started = false;
  LocalDatabase? _db;

  /// 本机是否已设置锁屏码。由 PIN 状态确定处回报；start 时异步自查兜底。
  bool _hasPin = false;

  /// 通话保持豁免：置 true 记 owner，清 false 时仅清该 owner 置上的——
  /// 导航栈可短暂共存两个页面（pushReplacement 过渡期），离场页 dispose
  /// 不能误清新页面的豁免。
  bool held = false;
  Object? _heldOwner;

  /// 前台无操作阈值（秒），与后台锁共用一个用户自选值。
  int lockSeconds = kLockSeconds;

  /// PIN / 时长配置变更版本号：任何路径改完锁配置并回报
  /// [setPinStatus]/[setSeconds] 时自增，供顶栏锁按钮等 UI 自查刷新。
  ///
  /// 设 PIN 有多条路径（长按顶栏徽标、主菜单「锁屏码」行、向导页），只靠宿主
  /// 回调通知 UI 会漏——历史上因此复发过"设完 PIN 顶栏不出现按钮"、
  /// "向导页清 PIN 后主菜单仍显示时长"。统一由执法器广播，UI 监听后自查 DB。
  ///
  /// **契约（回环防护）**：只在写库路径调用 [setPinStatus]/[setSeconds] 回报；
  /// 广播的监听方只读 DB + setState，**绝不回报**，否则形成
  /// "广播→回报→广播"无限回环。asset_page._loadLockStatus 这类会回报的方法
  /// 不可挂到监听回调上。
  ///
  /// 这里刻意无条件自增而非比对缓存：缓存可能与库失同步（2026-12-07 曾因此
  /// 让锁按钮不刷新），真变守卫会漏掉纠正广播。
  final ValueNotifier<int> configRevision = ValueNotifier<int>(0);

  /// 启动执法：挂生命周期监听 + 读用户自选时长 + 自查 PIN 状态。幂等。
  void start({LocalDatabase? db}) {
    _db = db;
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    // 未知（启动极早期/测试未发过生命周期事件）按前台算：第一个真实回调会
    // 立即校正；宁在启动一瞬多锁一次，不可默认不锁。
    _appResumed = state == null || state == AppLifecycleState.resumed;
    _loadSeconds();
    _loadPinStatus();
    _arm();
  }

  /// 仅测试用：清空全部内部状态（单例跨测试互染）。
  void resetForTest() {
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
    _idleTimer?.cancel();
    _idleTimer = null;
    _overlayShown = false;
    _coldStartLockShown = false;
    _appResumed = true;
    held = false;
    _heldOwner = null;
    _hasPin = false;
    lockSeconds = kLockSeconds;
    _lockTimer.clear();
  }

  Future<void> _loadSeconds() async {
    final seconds = await AppLockService(_db ?? LocalDatabase.shared)
        .loadLockSeconds();
    lockSeconds = seconds;
    _lockTimer.backgroundLockSeconds = seconds;
    _arm();
  }

  Future<void> _loadPinStatus() async {
    final has = await AppLockService(_db ?? LocalDatabase.shared).isSetup;
    _hasPin = has;
    _arm();
  }

  /// PIN 状态确定/变化时回报（资产页刷新、设置弹窗改动后）。
  void setPinStatus(bool has) {
    _hasPin = has;
    _arm();
    // 无条件广播：缓存可能与实际库状态不同步（正是此类 bug 的根源），
    // 不能拿"缓存值没变"当"配置没变"。监听方自查 DB 才是唯一真相源。
    configRevision.value++;
  }

  /// 用户自选时长变化时回报。
  void setSeconds(int seconds) {
    lockSeconds = seconds;
    _lockTimer.backgroundLockSeconds = seconds;
    _arm();
    configRevision.value++;
  }

  /// 冷启动锁屏页出现/消失时由 LockPage 回报。它和 enforcer push 的覆盖页
  /// 一样算"屏幕已锁"：期间不排 idle timer；解锁离场后给完整新窗口。
  void setColdStartLockVisible(bool visible) {
    if (visible) {
      _coldStartLockShown = true;
      _idleTimer?.cancel();
      _idleTimer = null;
      return;
    }
    if (!_coldStartLockShown) return;
    _coldStartLockShown = false;
    _arm();
  }

  /// 通话保持状态变化。[owner] 为回报方身份；清 false 时仅当归属匹配才清。
  void setHeld(bool value, {Object? owner}) {
    if (value) {
      held = true;
      _heldOwner = owner;
      _arm();
      return;
    }
    if (owner != null && _heldOwner != owner) return;
    held = false;
    _heldOwner = null;
    _arm();
  }

  /// 交互信号（点/滑/滚/打字）：重排闲置窗口到"现在+lockSeconds"。
  void notifyInteraction() {
    _arm();
  }

  /// 立即锁屏（顶栏按钮等手动入口）。
  void lockNow() {
    _pushOverlay();
  }

  /// 安排/重排 idle 计时器。不满足锁条件时直接清掉（不排）。
  void _arm() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!_started) return;
    if (!_hasPin) return; // 没设 PIN 不锁
    if (!_appResumed) return; // 后台中：交给后台锁路径
    if (held) return; // 通话中不锁
    if (_lockVisible) return; // 锁屏已盖着：等解锁再排
    _idleTimer = Timer(Duration(seconds: lockSeconds), _fire);
  }

  void _fire() {
    // 兜底复查：布防后才进通话（held 翻转不重排旧 Timer）的，到点也不锁。
    if (held) return;
    _pushOverlay();
  }

  void _pushOverlay() {
    if (_lockVisible) return; // 冷启动锁屏已在，别再 push 第二层
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    _overlayShown = true;
    _idleTimer?.cancel(); // 锁屏盖着期间不计时
    _idleTimer = null;
    navigator
        .push(MaterialPageRoute(
            builder: (_) => const LockPage(asOverlay: true, canDismiss: false)))
        .whenComplete(() {
      _overlayShown = false;
      _arm(); // 解锁成功：重新计时，给一个完整的新窗口
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasResumed = _appResumed;
    _appResumed = state == AppLifecycleState.resumed;
    if (wasResumed && state != AppLifecycleState.resumed) {
      // 出向前台：记录后台开始时刻（wasResumed 守卫保证 iOS 回前台序列
      // inactive→resumed 的中转不会覆写后台起点 → 永不锁）。停 idle 计时，
      // 后台由后台锁接管。
      _lockTimer.recordBackgrounded(DateTime.now());
      _idleTimer?.cancel();
      _idleTimer = null;
      return;
    }
    if (state == AppLifecycleState.resumed) {
      final relock = _lockTimer.shouldRelock(now: DateTime.now());
      _lockTimer.clear();
      if (relock && _hasPin) {
        _pushOverlay();
        return;
      }
      _arm(); // 未超时回前台：给一个完整的 idle 窗口
    }
  }
}

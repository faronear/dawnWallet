/// 安全码设置弹窗（einz chat_page._SetLockDialog 的钱包版，2026-12-04 复刻）。
///
/// 三张分组卡：验证当前安全码（已设时）→ 新 PIN → 自动锁屏时长（对数轴）。
/// 标题按状态分两种文案（老板 2026-12-15）：无 PIN「新建安全码」、有 PIN
/// 「安全码」；PIN 只输一次（确认框已删，老板 2026-10-20）；改 PIN 与只调
/// 时长都要验旧码（防爆破同一套）。
///
/// 钱包差异：聊天时代的 payload 带空间密钥/通道密钥对，钱包用不到——调用方
/// 传一个占位包（随机 spaceKey + `wallet` 占位 id），钱包数据都在
/// WalletStore（Keychain），锁包只管 PIN 与时长。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_lock_enforcer.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../data/lock_timer.dart';
import '../l10n/app_localizations.dart';
import 'cancel_button.dart';
import 'busy_button.dart';
import 'dialog_keyboard.dart';
import 'sheet_metrics.dart';
import 'editable_field.dart';
import 'passphrase_field.dart';
import 'top_notice.dart';

/// 弹出安全码设置弹窗。[payload] 由调用方构造（钱包占位包）；[db] 测试注入用。
/// 返回 true = 有设置/清除动作落盘。
///
/// 落盘后**集中回报根部执法器**（einz 3577cd77 同款，2026-12-07）：PIN 有无与
/// 锁屏时长以库为准同步给 [AppLockEnforcer]，否则向导页长按清 PIN/改时长后
/// 执法器仍持旧值——继续按旧阈值布防，到点弹"尚未设置安全码"的无效锁屏，
/// 重启 App 才恢复。回报放在这里，任何调用方都不再需要自己记得同步。
Future<bool> showWalletSetLockDialog(
  BuildContext context, {
  required AppLockPayload payload,
  LocalDatabase? db,
}) async {
  final database = db ?? LocalDatabase.shared;
  // 是否已设安全码**在开弹窗前读好再传进去**（einz 同款：弹窗里要据此决定
  // 出不出现"当前安全码"验证框，异步读会有毫秒级窗口让验证被跳过）
  final hasPin = await AppLockService(database).isSetup;
  if (!context.mounted) return false;
  final ok = await showEscDialog<bool>(
    context: context,
    // 含输入框：禁误触关闭（点外面/系统返回都不行），必须点按钮（老板 2026-10-15）
    barrierDismissible: false,
    builder: (dialogContext) => PopScope(
      canPop: false,
      // Esc/系统返回 = 取消（老板 2026-11-26；2026-12-11 修复：9dfdcc1 把
      // Esc 动作改成 maybePop 后，maybePop 被 canPop:false 拦下而本弹窗没有
      // 补偿回调，Esc 失效）——被拦时程序化补 pop(false) 等同点取消；
      // 与 main_menu/lock_page 的弹窗同款。
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) Navigator.of(dialogContext).pop(false);
      },
      child: SetLockDialog(payload: payload, db: database, hasPin: hasPin),
    ),
  );
  if (ok != true) return false;
  final service = AppLockService(database);
  AppLockEnforcer.instance.setPinStatus(await service.isSetup);
  AppLockEnforcer.instance.setSeconds(await service.loadLockSeconds());
  return true;
}

/// 安全码设置弹窗本体（einz 同款：三张分组卡 + 时长对数轴 + 更换/清除双标签）。
class SetLockDialog extends StatefulWidget {
  const SetLockDialog({
    super.key,
    required this.payload,
    required this.db,
    required this.hasPin,
  });

  final AppLockPayload payload;
  final LocalDatabase db;

  /// 打开弹窗**之前**读好的"本机是否已设安全码"。
  final bool hasPin;

  @override
  State<SetLockDialog> createState() => _SetLockDialogState();
}

class _SetLockDialogState extends State<SetLockDialog> {
  final _oldCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  // 确认框已删（老板 2026-10-20）：PIN 只输一次——连错 5 次锁 30 秒的防爆破
  // 是真正的防线，confirm 对数字键盘误触防护有限。
  String? _error;
  // 新 PIN 框「点按解锁」交互（einz 同款）：初始只读 + 右侧编辑图标
  // （示意"这框可以不填"——只调时长时略过），点框内任意位置 → 进编辑态、
  // 尾标换成小眼睛（明文 3 秒自动回暗码）。
  final _newPinFocus = FocusNode();
  bool _newPinRevealed = false;
  Timer? _newPinRevealTimer;
  late final _newPinRevealFocus = FocusNode(
      skipTraversal: true, debugLabel: 'set-lock-pin-reveal');
  bool get _hasPin => widget.hasPin;
  bool _busy = false; // 当前安全码校验中（Argon2id）：防连点重复提交
  // 锁屏时长（前台闲置锁与后台锁共用）：对数刻度轴。_initialSeconds =
  // 打开弹窗时的档位，提交时判"是否真改过"。
  double _axisT = 0.0;
  int? _initialSeconds;

  /// 轴位置 → 当前档位（秒）。档位吸附：≤1 分钟吸附 10 秒（20/30/…/60 都能停），
  /// >1 分钟吸附整分钟——拖出来永远是 "30 秒 / 5 分钟" 这样的干净值，超过 1 分钟
  /// 不显示秒数（与焚毁轴同策略）。
  ///
  /// 时长段只占轴 [0, _kDurationTMax]：最右端 [0.95, 1.0] 是「停用」顶点的
  /// 专属区间（见 [_off]）。否则上限 60 分钟本身映射到 t=1.0，与停用顶点重合，
  /// 存了 60 分钟再进弹窗会被误判成停用（2026-12-09 实测 bug）。
  static int _lockSecondsFromT(double t) {
    final raw = kLockMinSeconds *
        math.pow(kLockMaxSeconds / kLockMinSeconds,
            (t.clamp(0.0, _kDurationTMax) / _kDurationTMax));
    final snapped =
        raw <= 60 ? (raw / 10).round() * 10 : (raw / 60).round() * 60;
    return snapped.clamp(kLockMinSeconds, kLockMaxSeconds);
  }

  /// 秒数 → 轴位置（对数刻度，映射到时长段 [0, _kDurationTMax]；越界先钳）。
  static double _lockTFromSeconds(int seconds) {
    final clamped = seconds.clamp(kLockMinSeconds, kLockMaxSeconds);
    return _kDurationTMax *
        (math.log(clamped / kLockMinSeconds) /
            math.log(kLockMaxSeconds / kLockMinSeconds));
  }

  /// 时长段占轴的前 90%，尾部留出停用顶点专属区（见 [_lockSecondsFromT]）。
  static const double _kDurationTMax = 0.9;

  /// 拖过 0.95 即吸附到停用顶点（0.9~0.95 之间吸附回 60 分钟档）。
  static const double _kOffSnapT = 0.95;

  int get _axisSeconds => _lockSecondsFromT(_axisT);

  /// 轴最右端「停用」顶点（老板 2026-12-09）：**真清除 PIN**（删锁包、写回明文
  /// Vault），不是"把自动锁时长设成无限"——时长被钳在 10 秒~60 分钟（`app_lock.dart`），
  /// 且冷启动解锁/手动锁屏按钮仍要 PIN，只有清锁包才是真的没有锁。
  /// 只在已设 PIN 时出现：未设时没有东西可停用。
  /// 判停用看专属区间 [_kOffSnapT, 1.0]，与 60 分钟档（t=0.9）不重叠。
  bool get _off => _hasPin && _axisT >= _kOffSnapT;

  // —— 弹窗宽度策略（老板 2026-12-06：连续宽度，无 resize 跳变）——
  // 旧版在屏宽 600 处 minWidth 从 360 突跳到 480（拉伸过断点时弹窗猛跳一格）。
  // 现改为 minWidth 连续跟随可用宽：窄窗吃满可用宽 → 360~480 区间平滑变宽 →
  // 480 封顶（与最大弹层同宽），全程单调连续。
  static const double _kDialogContentPadH = 24;
  static const double _kCardPadH = 14;
  // 自动锁屏轴套在 InputDecorator 里（einz 2026-12-30 同款）：子元素内缩 =
  // main.dart InputDecorationTheme.contentPadding.horizontal (16) +
  // OutlineInputBorder.gapPadding (4)，两侧共 40。
  static const double _kInputDecorInsetH = 16 + 4;

  /// 弹窗实际宽度（与 AlertDialog 的 constraints 同一套 clamp 逻辑）：
  /// 可用宽（屏宽 - 两侧 inset）夹在 [minWidth, 480] 区间。轴下标注定位
  /// 与 constraints 必须同源，否则标注对不准刻度。
  double _dialogWidthFor(double screenWidth) =>
      (screenWidth - 2 * kSheetInsetH).clamp(kSheetMinWidth, kSheetMaxWidth);

  /// InputDecorator 内容区宽 = Slider 与轴下标注 [_lockAxisLabels] 的宽。
  double _setLockAxisWidth(double screenWidth) {
    final dialogWidth = _dialogWidthFor(screenWidth);
    return dialogWidth -
        2 * _kDialogContentPadH -
        2 * _kCardPadH -
        2 * _kInputDecorInsetH;
  }

  // （老板 2026-12-09 复刻 einz 1622f324：更换/清除双标签已删——「停用」走
  // 时长轴右端顶点；表单共用，标题按有无 PIN 区分，2026-12-15。）

  @override
  void initState() {
    super.initState();
    AppLockService(widget.db).loadLockSeconds().then((value) {
      if (!mounted) return;
      setState(() {
        _axisT = _lockTFromSeconds(value);
        // 吸附后的档位作初始值：老库存值不会因归一化被误判成"改过"而白写盘
        _initialSeconds ??= _axisSeconds;
      });
    });
  }

  @override
  void dispose() {
    _oldCtrl.dispose();
    _pinCtrl.dispose();
    _newPinFocus.dispose();
    _newPinRevealFocus.dispose();
    _newPinRevealTimer?.cancel();
    super.dispose();
  }

  /// 验证当前安全码并取出整包 Vault（修改/清除 PIN 共用）。失败时已置 _error，
  /// 返回 null（含"没输当前安全码"——直接红字提示，不发后台）。
  Future<VaultPayload?> _verifyOldPin() async {
    final l10n = AppLocalizations.of(context)!;
    if (_oldCtrl.text.isEmpty) {
      setState(() => _error = l10n.setLockOldRequired);
      return null;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // Argon2id 已移入后台 isolate（passphrase_crypto.derivePassphraseKey），
    // UI 不再冻结，反馈帧由框架正常渲染，无需等帧。
    try {
      final vault = await AppLockService(widget.db).unlockVault(_oldCtrl.text);
      if (!mounted) return null;
      setState(() => _busy = false);
      return vault;
    } on AppLockLockedException catch (e) {
      if (!mounted) return null;
      setState(() {
        _busy = false;
        _error = l10n.lockPageTooManyAttempts(e.remainingSeconds);
      });
    } on AppLockException {
      if (!mounted) return null;
      setState(() {
        _busy = false;
        _error = l10n.setPinDialogOldWrong;
      });
    } catch (e) {
      if (!mounted) return null;
      setState(() {
        _busy = false;
        _error = l10n.setPinDialogSetupFailed('$e');
      });
    }
    return null;
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (_busy) return;
    // 每次点主按钮：先清掉上一轮残留的红字，再做本轮检测
    setState(() => _error = null);
    final pin = _pinCtrl.text;
    final changePin = pin.isNotEmpty;
    // async gap 前同步捕获 overlay（根 Overlay 在路由 pop 后仍存活）
    final overlay = Overlay.of(context, rootOverlay: true);
    // 时长是否真的动过（初始值还没异步读回时不写盘）
    final secondsChanged =
        _initialSeconds != null && _axisSeconds != _initialSeconds;
    // 实际是否无变化（跟随 einz 9c4c7d3，老板 2026-12-21）：新 PIN 填了但和旧码相同、
    // 且时长也没动，也算无变化——后台虽原样重写一次，提示仍用「未做修改」而非「已设置」。
    final unchanged = changePin
        ? pin == _oldCtrl.text && !secondsChanged
        : !secondsChanged;
    Future<void> saveSecondsIfChanged() async {
      if (secondsChanged) {
        await AppLockService(widget.db).saveLockSeconds(_axisSeconds);
      }
    }

    if (changePin) {
      // 已设安全码：修改必须先验证当前安全码——否则"清空 → 重设"两步即可绕过
      // 验证（einz 同款防绕过）。整包 Vault 取出来一起搬（重加密整包）。
      VaultPayload? existingVault;
      if (_hasPin) {
        existingVault = await _verifyOldPin();
        if (existingVault == null) return; // 校验失败已在表单内置 _error
      }
      // 新旧码相同不再拦（跟随 einz 9c4c7d3，老板 2026-12-21）：旧码已在上一步验过，
      // 原样重写一次即可；提示改走下方 unchanged 分支的「未做修改」，不再红字卡住用户。
      if (!AppLockService.isPinDigitsOnly(pin)) {
        setState(() => _error = l10n.setPinDialogPinDigitsOnly);
        return;
      }
      if (pin.length < AppLockService.pinMinLength) {
        setState(() => _error = l10n.setPinDialogPinTooShort);
        return;
      }
      // busy 置灰主按钮（dawnWallet 3c75d8 同款补漏）；Argon2id 已移入后台
      // isolate（passphrase_crypto.derivePassphraseKey），UI 不再冻结，反馈帧
      // 由框架正常渲染，无需等帧。
      setState(() => _busy = true);
      try {
        await AppLockService(widget.db)
            .setPin(pin, payload: widget.payload, existing: existingVault);
        await saveSecondsIfChanged();
        if (!mounted) return;
        setState(() => _busy = false);
        Navigator.of(context).pop(true);
        showTopNoticeOn(
          overlay,
          unchanged
              ? l10n.setLockNothingChanged
              : l10n.setLockDone(_formatLockSeconds(_axisSeconds, l10n)),
        );
      } catch (e) {
        if (!mounted) return; // 弹窗可能已被关闭（barrier/返回），避免 setState on disposed
        setState(() {
          _busy = false; // 失败要放开按钮让用户重试
          _error = l10n.setPinDialogSetupFailed('$e');
        });
      }
      return;
    }

    // 不改 PIN：只提交时长。已设安全码时**改时长同样要验老 PIN**（einz 同款）：
    // 时长也是锁配置的一部分，手机被他人短暂拿到不该能把自动锁改到永不/极短。
    // 什么都没动也按成功提交（跟随 einz 9c4c7d3，老板 2026-12-21）：不再红字拦住用户——
    // 后台忽略这次无变化的提交（不验码、不写盘），直接走到下方给提示并关闭弹窗。
    if (!_hasPin) {
      // 未设安全码时两框全空就点「启用」＝什么都没设：留在弹窗内红字要求输入
      setState(() => _error = l10n.setLockPinRequired);
      return;
    }
    // 只有时长真的动过才验老 PIN 并写盘；无变化跳过，按成功提交处理。
    if (secondsChanged) {
      final existingVault = await _verifyOldPin();
      if (!mounted) return;
      if (existingVault == null) return; // 校验失败已在表单内置 _error
      await AppLockService(widget.db).saveLockSeconds(_axisSeconds);
      if (!mounted) return;
    }
    // 回 true：调用方要重载时长，菜单右侧的「已设置 · 时长」显示随弹窗关闭即时刷新。
    // 无变化时说「未做修改」，不动"已设置"的谎报。
    showTopNoticeOn(
      overlay,
      unchanged
          ? l10n.setLockNothingChanged
          : l10n.setLockDone(_formatLockSeconds(_axisSeconds, l10n)),
    );
    Navigator.of(context).pop(true);
  }

  /// 「清除安全码」标签页的执行：验旧码 → 直接清除。标签页本身就是警示页
  /// （红色「清除」主按钮），不再叠二次确认弹窗；但验旧码仍然必须。
  Future<void> _clearPin() async {
    final l10n = AppLocalizations.of(context)!;
    if (_busy) return;
    setState(() => _error = null);
    final existingVault = await _verifyOldPin();
    if (!mounted) return;
    if (existingVault == null) return; // 校验失败已在表单内置 _error
    // async gap 前同步捕获 overlay，避免 use_build_context_synchronously
    final overlay = Overlay.of(context, rootOverlay: true);
    try {
      await AppLockService(widget.db).savePlain(widget.payload, existing: existingVault);
      await AppLockService(widget.db).clearPackage();
      if (!mounted) return;
      Navigator.of(context).pop(true); // 菜单刷新「PIN: 未设置」
      showTopNoticeOn(overlay, l10n.setLockCleared);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = l10n.setPinDialogSetupFailed('$e'));
    }
  }

  /// 锁屏时长档位 → 人读标签。超过 1 分钟只显示分钟、不显示秒数
  /// （轴上界 60 分钟，走不到小时）。
  String _formatLockSeconds(int seconds, AppLocalizations l10n) {
    if (seconds >= 60) return l10n.lockDurationMin(seconds ~/ 60);
    return l10n.lockDurationSecs(seconds);
  }

  /// 轴下的阶段性可点标注（einz 同款）：10 秒（最左）/ 1 分钟 / 5 分钟 /
  /// 60 分钟（最右），点了立刻把轴跳到该点。轴宽由调用方按弹窗自身几何算好
  /// 传进来（AlertDialog 的 IntrinsicWidth 不允许子树里出现 LayoutBuilder）。
  /// 老板 2026-12-09：已设 PIN 时最右端的 60 分钟换成红色加粗的「停用」顶点
  /// （点它 = 真清除 PIN），字号加大、选中时红底更明显。
  Widget _lockAxisLabels(
    AppLocalizations l10n,
    ColorScheme scheme,
    double axisWidth,
  ) {
    final theme = SliderTheme.of(context);
    final thumbWidth = theme.thumbShape?.getPreferredSize(true, false).width ?? 0;
    final overlayWidth = theme.overlayShape?.getPreferredSize(true, false).width ?? 0;
    final trackLeft = math.max(overlayWidth / 2, thumbWidth / 2);
    final trackInset = math.max(thumbWidth, overlayWidth);
    final width = axisWidth;
    final marks = <({double t, String label, bool rightAligned, bool isOff})>[
      (t: 0.0, label: l10n.lockDurationSecs(kLockMinSeconds), rightAligned: false, isOff: false),
      (t: _lockTFromSeconds(60), label: l10n.lockDurationMin(1), rightAligned: false, isOff: false),
      (t: _lockTFromSeconds(600), label: l10n.lockDurationMin(10), rightAligned: false, isOff: false),
      // 已设 PIN：最右端不再标 60 分钟，而是「停用」顶点——这是清除 PIN 的入口。
      if (_hasPin)
        (t: 1.0, label: l10n.setLockOffLabel, rightAligned: true, isOff: true)
      else
        (t: _kDurationTMax, label: l10n.lockDurationMin(kLockMaxSeconds ~/ 60), rightAligned: true, isOff: false),
    ];
    return SizedBox(
      height: 26,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final mark in marks)
            Align(
              alignment: Alignment(
                  mark.rightAligned
                      ? 1
                      : 2 * (trackLeft + mark.t * (width - trackInset)) / width - 1,
                  -1),
              child: Material(
                color: mark.isOff
                    ? scheme.error.withValues(alpha: _off ? 0.18 : 0.08)
                    : scheme.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  mouseCursor: SystemMouseCursors.click,
                  borderRadius: BorderRadius.circular(8),
                  hoverColor: Colors.black.withValues(alpha: 0.05),
                  highlightColor: Colors.black.withValues(alpha: 0.08),
                  onTap: () => setState(() => _axisT = mark.t),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      mark.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: mark.isOff ? 13 : 11,
                        height: 1.2,
                        fontWeight: mark.isOff ? FontWeight.w700 : FontWeight.normal,
                        color: mark.isOff ? scheme.error : scheme.outline,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 弹窗分组卡片（einz 同款）：白底 + 细描边，从弹窗底色上"浮"出来。
  Widget _setLockGroup({
    String? title,
    Widget? trailingInline,
    required List<Widget> children,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(_kCardPadH, title == null ? 14 : 12, _kCardPadH, 14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest, // 白卡：与弹窗底色分层
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                // trailingInline：紧跟标签（不推到行尾），拖轴时数值在标签旁变化
                if (trailingInline != null) ...[
                  const SizedBox(width: 12),
                  trailingInline,
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],
          ...children,
        ],
      ),
    );
  }

  /// 合并白卡内段与段之间的间距（老板 2026-12-04 试验版：无分割线，纯留白）。
  Widget _setLockGroupDivider() => const SizedBox(height: 20);

  /// 分组卡内的输入框行：obscure + 纯数字是安全码输入框的共性。
  /// [revealable]：true 时输入框右侧带小眼睛；[unlockable]：true 时走「点按
  /// 解锁」模式（仅更换 PIN 行）：初始只读 + 右侧编辑图标，点框进编辑态。
  /// [enabled]：false = 整框禁用（停用顶点时的新 PIN 框）。
  Widget _setLockPinRow({
    required TextEditingController controller,
    required String fieldLabel,
    String? hintText,
    bool autofocus = false,
    bool revealable = false,
    bool unlockable = false,
    bool enabled = true,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: unlockable
              // 点按解锁模式（新 PIN 行）：EditableField 管只读→编辑状态机
              ? EditableField(
                  controller: controller,
                  labelText: fieldLabel,
                  hintText: hintText,
                  focusNode: _newPinFocus,
                  readOnly: true,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  obscureText: !_newPinRevealed,
                  editIconTooltip: l10n.chatPageEdit,
                  editableSuffix: IconButton(
                    focusNode: _newPinRevealFocus, // TAB 跳过（State 持有，见上）
                    icon: Icon(
                      _newPinRevealed
                          ? Icons.visibility
                          : Icons.visibility_off,
                      semanticLabel: _newPinRevealed
                          ? l10n.hidePassword
                          : l10n.revealPassword,
                    ),
                    onPressed: () {
                      setState(() => _newPinRevealed = !_newPinRevealed);
                      _newPinRevealTimer?.cancel();
                      if (_newPinRevealed) {
                        // 明文只停留 3 秒（与 PassphraseField 同策略）
                        _newPinRevealTimer = Timer(
                            const Duration(seconds: 3),
                            () => mounted
                                ? setState(() => _newPinRevealed = false)
                                : null);
                      }
                    },
                  ),
              )
              // 常规模式：小眼睛统一走共用组件 PassphraseField（3 秒后自动变回
              // 暗码 + tooltip + TAB 跳过眼睛）
              : PassphraseField(
                  controller: controller,
                  labelText: fieldLabel,
                  hintText: hintText,
                  autofocus: autofocus,
                  showReveal: revealable,
                  revealTip: l10n.chatPagePassphraseRevealTip,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    // 连续宽度（无 600 断点跳变）：可用宽夹在 [360, 480]，见 [_dialogWidthFor]
    final dialogWidth = _dialogWidthFor(screenWidth);
    return AlertDialog(
      // 老板 2026-12-15：标题按有无 PIN 分开——无 PIN 是「新建安全码」，
      // 有 PIN 是「安全码」（改码/调时长/清码都在这一个弹窗里）。
      title: Center(
        child: Text(widget.hasPin
            ? l10n.setLockDialogTitleHasPin
            : l10n.setLockDialogTitleNoPin),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: kSheetInsetH, vertical: 24),
      constraints: BoxConstraints(
          minWidth: dialogWidth, maxWidth: kSheetMaxWidth),
      // 三组卡片比"提示+三框+轴"高：小屏（或键盘弹起挤压高度）时允许滚动，
      // 错误红字固定在按钮区上方不随内容滚走（einz 同款）
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                // 正文（小字提示/输入框）保持靠左——居中的只是标题
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 老板 2026-12-09：有无 PIN 共用一个表单——有 PIN 时多一行
                  // 旧码框；「停用」走时长轴右端顶点，不再是独立标签页。
                  // 标题下备注（居中）：未设 PIN 讲"为什么要设"，已设 PIN
                  // 讲"这里能做什么"
                  Center(
                    child: Text(
                      _hasPin
                          ? l10n.setLockHintHasPin
                          : l10n.setLockHintNoPin,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: colors.outline),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 三段（当前安全码/新 PIN/自动锁屏）合并到**一张**白卡里，
                  // 段间用细分割线区隔（老板 2026-12-04 试验版）
                  _setLockGroup(
                    children: [
                      // 第一段：验证当前安全码
                      if (_hasPin) ...[
                        _setLockPinRow(
                          controller: _oldCtrl,
                          fieldLabel: l10n.setLockOldLabel,
                          autofocus: true, // 已设安全码时这是第一个框
                          revealable: true,
                        ),
                        _setLockGroupDivider(),
                      ],
                      // 第二段：新 PIN（确认框已删，PIN 只输一次）。
                      // 停在「停用」顶点时整框隐藏（老板 2026-12-09）：停用 =
                      // 清 PIN，不改码，没有新 PIN 可输；移回时长段即恢复。
                      // 用 Visibility 维持占位——弹窗高度不变，不因隐藏突然缩小
                      Visibility(
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        visible: !_off,
                        child: _setLockPinRow(
                          controller: _pinCtrl,
                          // 首设（未设 PIN）与更换两个场景的文案不同：首设要讲清
                          // 位数要求，更换要讲清"留空=只调时长"
                          fieldLabel: _hasPin
                              ? l10n.setLockNewPinLabel
                              : l10n.setLockNewPinLabelNoPin,
                          // 两种场景的新安全码框都给位数提示（老板 2026-12-28）
                          hintText: l10n.setLockNewPinHint,
                          // 点按解锁（初始只读+编辑图标示意可略过）仅限更换场景；
                          // 首设 autofocus 直接取焦 + 小眼睛常驻
                          unlockable: _hasPin,
                          autofocus: !_hasPin,
                          revealable: !_hasPin,
                        ),
                      ),
                      // 第三段：自动锁屏时长（einz 2026-12-30 改版同步）：套
                      // InputDecorator 与上方两个 PIN 输入框同款描边/标题；标题
                      //「自动锁屏/Auto-lock」，轴上方居中显示当前选中时长，停在
                      //「停用」顶点时改红字停用说明。间距 20px 与上方两 PIN 框一致。
                      _setLockGroupDivider(),
                      SizedBox(
                        width: double.infinity,
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: l10n.setLockAutoLockLabel,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Center(
                                child: Text(
                                  // 停在「停用」顶点：居中换成红字说明
                                  _off
                                      ? l10n.setLockOffExplain
                                      : l10n.setLockAfterInactivityDuration(
                                          _formatLockSeconds(_axisSeconds, l10n),
                                        ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: _off ? colors.error : colors.primary,
                                  ),
                                ),
                              ),
                              // 轴线两端向外伸展（老板 2026-12-20）：与标注同源的
                              // _FullWidthTrackShape；波纹半径 24→16 让 Slider
                              // 高度 48→32，上方居中提示语紧贴轨道。标注与 Slider
                              // 共用本主题，刻度仍对齐。
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackShape: const _FullWidthTrackShape(),
                                  overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 16),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Slider(
                                      value: _axisT,
                                      min: 0,
                                      // 未设 PIN 时没有停用顶点，轴只到时长段末尾
                                      max: _hasPin ? 1.0 : _kDurationTMax,
                                      label: _off
                                          ? l10n.setLockOffLabel
                                          : _formatLockSeconds(_axisSeconds, l10n),
                                      onChanged: (value) =>
                                          setState(() => _axisT = value),
                                    ),
                                    _lockAxisLabels(
                                      l10n,
                                      colors,
                                      _setLockAxisWidth(screenWidth),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // 错误红字固定在按钮区上方、不随内容滚动；FullWidth 行左对齐 + 软换行
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
              ),
            ),
          ],
        ],
      ),
      actions: [
        CancelButton(onPressed: () => Navigator.of(context).pop()),
        // 老板 2026-12-09：轴拖到最右「停用」顶点时，主按钮变红底白字「停用」，
        // 走的仍是原 Clear 标签的 _clearPin（验旧码 → 删锁包 → 写回明文 Vault）。
        // 其余情况：未设 PIN=「启用」，已设=「更换」。
        BusyFilledButton(
          busy: _busy,
          onPressed: _off ? _clearPin : _submit,
          style: _off
              ? FilledButton.styleFrom(backgroundColor: colors.error)
              : null,
          label: _off
              ? l10n.setLockOffLabel
              : (_hasPin
                  ? l10n.setLockSubmitChange
                  : l10n.setPinDialogSetPin),
        ),
      ],
    );
  }
}

/// 无内缩的滑块轨道（老板 2026-12-20）：默认 RoundSliderTrackShape 两端
/// 各留半个 thumb 宽的内缩，轴线比两端正下方的标注更靠里；本 shape 让
/// 轴线从最左像素画到最右像素，与标注两端对齐。
class _FullWidthTrackShape extends SliderTrackShape {
  const _FullWidthTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4.0;
    // 轴线两端内缩到标注中心再向外 4px（老板 2026-12-20）：基准用与
    // _lockAxisLabels 同源的 max(overlayW/2, thumbW/2) 派生（默认 24），
    // 减 4 后 thumb/大圆点比标注中心略靠外（默认 20），比正中间更贴外沿。
    // 从主题派生而非硬编码，主题/字体尺寸变化时轴线与标注始终同步、不会错位。
    final thumbWidth =
        sliderTheme.thumbShape?.getPreferredSize(true, false).width ?? 0.0;
    final overlayWidth =
        sliderTheme.overlayShape?.getPreferredSize(true, false).width ?? 0.0;
    final inset = math.max(overlayWidth / 2, thumbWidth / 2) - 4;
    return Rect.fromLTWH(
      offset.dx + inset,
      offset.dy + (parentBox.size.height - trackHeight) / 2,
      parentBox.size.width - inset * 2,
      trackHeight,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    // 左右各收 2px 圆角半径内的胶囊轨道，视觉上仍延伸到行两端
    final paintRect = Rect.fromLTWH(
      trackRect.left + 2,
      trackRect.top,
      trackRect.width - 4,
      trackRect.height,
    );
    final activeEnd = thumbCenter.dx.clamp(
      paintRect.left,
      paintRect.right,
    );
    final activePaint = Paint()
      ..color = sliderTheme.activeTrackColor ?? Colors.blue;
    final inactivePaint = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? Colors.blueGrey;
    context.canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(paintRect.left, paintRect.top, activeEnd, paintRect.bottom),
        topLeft: const Radius.circular(2),
        bottomLeft: const Radius.circular(2),
      ),
      activePaint,
    );
    context.canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(activeEnd, paintRect.top, paintRect.right, paintRect.bottom),
        topRight: const Radius.circular(2),
        bottomRight: const Radius.circular(2),
      ),
      inactivePaint,
    );
  }
}

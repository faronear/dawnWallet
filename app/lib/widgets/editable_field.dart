import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';

/// 「点按解锁编辑」的输入框基础组件（2026-10-20 抽公用）。
///
/// 「只读态 + 右侧编辑图标 → 点框内任意位置进编辑态」这套交互已在改名弹窗、
/// 锁屏码弹窗（新 PIN 框初始只读以示意"可略过"）两处出现，再内联必然漂移——
/// 抽成基础组件，小眼睛等特性由上层组合（见 PassphraseField）。
///
/// 两种状态：
/// - 只读态（[readOnly] 为 true 时初始）：淡灰底、右侧编辑图标；点框内任意
///   位置或图标 → 进编辑态；
/// - 编辑态：白底可输入，尾部换成 [editableSuffix]（如小眼睛；null = 无尾标）。
///   点开后一个字都没输入就失焦 → 退回只读态（老板 2026-12-04：新 PIN 框
///   "可略过"，点了又空手离开不该留成白底可编辑）。只对初始只读的组件生效。
///
/// 语义用 **readOnly 而不是 enabled:false**：禁用框整个不吃点击，点框无法
/// 进入编辑态；readOnly 框仍派发 onTap，恰好承载"点任意处解锁"（与改名弹窗
/// 同手法——用 TextField 自带 onTap，不额外套 GestureDetector，避免与输入框
/// 内部手势抢 arena）。只读态点击不会自动取焦，进编辑态时对传入的
/// [focusNode] 显式 requestFocus（调用方要键盘即弹就传节点）。
class EditableField extends StatefulWidget {
  const EditableField({
    super.key,
    required this.controller,
    this.labelText,
    this.hintText,
    this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    this.keyboardType,
    this.inputFormatters,
    this.obscureText = false,
    this.maxLength,
    this.style,
    this.onChanged,
    this.editableSuffix,
    this.editIconTooltip,
    this.filled,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String? labelText;
  final String? hintText;
  final FocusNode? focusNode;
  final bool autofocus;

  /// true = 初始只读态（编辑图标尾标，点按解锁）；false = 一开始就可编辑。
  final bool readOnly;

  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final int? maxLength;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;

  /// 编辑态的尾部控件（小眼睛等）；null = 编辑态无尾标。只读态恒为编辑图标。
  final Widget? editableSuffix;

  /// 只读态编辑图标的 tooltip（如 l10n.chatPageEdit）。
  final String? editIconTooltip;

  /// 是否白底：null（默认）= 跟随编辑态（只读透明 / 编辑白，与改名弹窗一致）；
  /// false = 恒透明（保持普通输入框原观感，PassphraseField 组合时用）。
  final bool? filled;

  /// true = 整框禁用（老板 2026-12-09：锁屏码弹窗停在「停用」顶点时禁掉新 PIN
  /// 框——停用语义下不该同时输新码）：不取焦、点按不解锁、编辑图标变灰。
  /// 解除禁用（轴移回时长段）后恢复原 readOnly 状态机。
  final bool enabled;

  @override
  State<EditableField> createState() => _EditableFieldState();
}

class _EditableFieldState extends State<EditableField> {
  late bool _editing = !widget.readOnly;

  // 没传 focusNode 时自己持有一个，才能监听失焦（见 _onFocusChanged）
  FocusNode? _ownFocusNode;
  FocusNode get _focusNode => widget.focusNode ?? (_ownFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _ownFocusNode?.dispose();
    super.dispose();
  }

  /// 解锁后空手离开（没输入任何字符）→ 退回只读态。
  /// 只对初始只读的组件生效；PassphraseField 这类一开始就可编辑的不受影响。
  void _onFocusChanged() {
    if (_focusNode.hasFocus || !widget.readOnly || !_editing) return;
    if (widget.controller.text.isEmpty) setState(() => _editing = false);
  }

  void _enterEditing() {
    if (!widget.enabled) return; // 禁用态：点按不解锁、不取焦
    if (_editing) return;
    setState(() => _editing = true);
    // 只读态的点击不会自动取焦（readOnly 框不弹键盘），解锁后手动交焦
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      readOnly: !_editing,
      enabled: widget.enabled,
      keyboardType: widget.keyboardType,
      inputFormatters: widget.inputFormatters,
      obscureText: widget.obscureText,
      maxLength: widget.maxLength,
      style: widget.style,
      onChanged: widget.onChanged,
      onTap: _enterEditing, // 编辑态下是空操作（guard 挡住）
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        // 边框**不在此覆盖**：圆角描边全部由全局 InputDecorationTheme 提供
        // （main.dart，12px 圆角）。此前的 `border: OutlineInputBorder()` 覆盖成
        // 4px 小圆角，禁用态（enabled: false，如锁屏弹窗「停用」顶点的新 PIN 框）
        // 回退时四角变尖（老板 2026-12-09）。只补 disabledBorder 的深浅底色区分，
        // 形状同主题。
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.16)),
        ),
        // 三态底色（老板 2026-10-20：只读态不能与可编辑态同白，看不出"待激活"）：
        // - 调用方显式给 filled（false = 恒透明，PassphraseField 组合用）→ 照给；
        // - 否则编辑态白底、只读态淡灰——淡灰 = "这框还没激活/可略过"的视觉暗示
        filled: widget.filled ?? true,
        fillColor: _editing
            ? Colors.white
            // 只读态淡灰 = "这框还没激活/可略过"的视觉暗示。用 onSurface 8%：
            // 4% 叠白底太浅，与可编辑的白底几乎分不出（老板 2026-12-04 实测）；
            // 8% 与「添加秘境」等淡灰按钮同档，仍与 hover 5% 遮罩可区分
            : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
        // 不显示 "n/32" 计数器（与改名弹窗同口径：上限只是防超长）
        counterText: '',
        suffixIcon: _editing
            ? widget.editableSuffix
            : Semantics(
                button: true,
                label: AppLocalizations.of(context)!.chatPageEdit,
                excludeSemantics: true,
                child: IconButton(
                  icon: const Icon(Icons.edit, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: _enterEditing,
                ),
              ),
      ),
    );
  }
}

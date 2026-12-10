import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 确认/选择类弹窗的键盘支持共享件（老板 2026-11-26）：
/// - [showEscDialog]：Esc 等同点按「取消」（pop(false)/null），并给弹窗内
///   按钮套上键盘聚焦描边（[dialogKeyboardFocusStyle]）；
/// - [dialogKeyboardFocusStyle]：聚焦加 2px 深色描边，Tab 切换焦点一眼可辨。

/// 为什么必须子树覆写而不能靠路由默认行为：Flutter 的 `_DismissModalAction`
/// 只在 `route.barrierDismissible == true` 时启用（见 widgets/routes.dart），
/// 而我们的确认弹窗全是 `barrierDismissible: false` 禁误触——路由层 Esc 处理
/// 被整体禁用，Esc 按了没反应。这里在弹窗子树里注册更近的
/// DismissIntent → pop(false)（"点取消"），优先级高于路由默认，误触保护
/// （点外面不关）不受影响。
/// Esc 的取消值按 [T] 定：bool 弹窗 pop(false)（保持既有「取消=false」语义），
/// 其余（如 String 的 PIN 输入弹窗）pop(null)——pop 的结果类型必须与路由的
/// 泛型一致，否则抛 "pop a route with a result of type bool, but the route
/// expected a value of type String"（老板 2026-12-10 实测）。
/// （取消值泛型化为本仓独有：einz 的 EscDialog 仍是硬编码 pop(false)。）
class EscDialog<T> extends StatefulWidget {
  const EscDialog({super.key, required this.child, this.escCloses = true});

  final Widget child;

  /// false = 不注册 Esc 动作、不挂焦点锚点：唯一出口是弹窗内按钮。
  /// 用于「只许前进」的弹窗（欢迎/完成/冻结升级等），意图自文档化。
  final bool escCloses;

  @override
  State<EscDialog<T>> createState() => _EscDialogState<T>();
}

class _EscDialogState<T> extends State<EscDialog<T>> {
  /// 焦点落回弹窗外（点标签页、点输入框又离开）时，primaryFocus 会退回根
  /// FocusScope——此时 Shortcuts 不在焦点链上，Esc 按键根本到不了这里
  /// （老板 2026-12-04 实测：PIN 设置弹窗切换页签后 Esc 失效）。这个节点
  /// 常驻弹窗子树内，专门把焦点接回来。
  final _focusAnchor = FocusNode(debugLabel: 'esc-dialog-anchor');

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocusInside());
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    _focusAnchor.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocusInside());
  }

  void _keepFocusInside() {
    if (!mounted) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || primary.context == null) {
      _focusAnchor.requestFocus();
      return;
    }
    // 失焦后 primaryFocus 通常退回本弹窗所在 route 的 FocusScope（它是本组件
    // 的祖先，但在弹窗子树之外）——这时把焦点接回来。若焦点在另一条 route
    // 的菜单/弹层里（其 context 不是本组件的祖先），不能抢，否则会打断它。
    var ancestorScope = false;
    context.visitAncestorElements((element) {
      if (element == primary.context) {
        ancestorScope = true;
        return false;
      }
      return true;
    });
    if (ancestorScope) _focusAnchor.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    // 聚焦描边**基于现有主题样式叠加**，不从零构造——否则会把全局主题里
    // FilledButton 的 96×50 尺寸盖掉，弹窗里取消/发送两颗按钮就一大一小
    //（老板 2026-11-26 实测反馈）。
    final theme = Theme.of(context);
    // escCloses:false = 不注册 Esc 动作、不挂焦点锚点——唯一出口是弹窗内按钮
    //（欢迎/完成类「只许前进」弹窗，移植自 einz 2026-12-10）。
    if (!widget.escCloses) {
      return Theme(
        data: theme,
        child: widget.child,
      );
    }
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              // 取消值与路由泛型匹配：bool 弹窗=false，其他=null
              final cancelValue = (T == bool) ? false as T : null;
              // maybePop 而非 pop：弹窗自己声明了 PopScope(canPop:false) 时
              // 尊重其意愿（无补偿回调的"不许关"弹窗不被 Esc 绕过关掉）；
              // 带补偿回调（onPopInvokedWithResult 补 pop(false)）的"Esc=取消"
              // 弹窗语义不变。移植自 einz 2026-12-10。
              Navigator.of(context).maybePop(cancelValue);
              return null;
            },
          ),
        },
        // 焦点锚点：必须是 Shortcuts 的**后代**，这样它持有焦点时 Esc 仍走上面
        // 的子树覆写；正常焦点在弹窗内的按钮/输入框时它什么都不做。
        child: Focus(
          focusNode: _focusAnchor,
          child: Theme(
            data: theme.copyWith(
              textButtonTheme: TextButtonThemeData(
                style: dialogKeyboardFocusStyle(
                    theme.textButtonTheme.style ?? TextButton.styleFrom()),
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: dialogKeyboardFocusStyle(theme.filledButtonTheme.style ??
                    FilledButton.styleFrom()),
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// [showDialog] 的键盘增强替身：Esc = 取消（pop(false)/null）+ 按钮聚焦描边。
/// 其余参数与 showDialog 相同；barrierDismissible 等误触保护原样透传。
/// [escCloses]：false = Esc 不关闭弹窗（不注册 Esc 动作/焦点锚点），
/// 唯一出口是弹窗内按钮——「只许前进」的欢迎/完成类弹窗用。
Future<T?> showEscDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool escCloses = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) =>
        EscDialog<T>(escCloses: escCloses, child: builder(ctx)),
  );
}

/// 弹窗按钮的键盘聚焦样式：聚焦加 2px 深色描边（默认聚焦着色太淡，
/// Tab 切换时分不清焦点在哪），失焦/悬浮走原样式的处理。
ButtonStyle dialogKeyboardFocusStyle(ButtonStyle base) => base.copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: Colors.black.withValues(alpha: 0.6), width: 2)
            : const BorderSide(color: Colors.transparent),
      ),
    );

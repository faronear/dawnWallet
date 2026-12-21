/// 弹窗 / 弹层的统一尺寸策略（老板 2026-12-07 立宽度，2026-12-21 加高度：单一源）。
///
/// 此前 480 在锁屏页、添加币种弹窗、设置锁屏码弹窗各写一份私有常量，新增弹窗
/// 很容易又抄一个 480 或写成别的值，导致同屏弹窗宽窄不一。这里集中定义宽度
/// 与高度策略，所有弹窗/弹层引用同一组常量，改一处全局生效。
library;

import 'package:flutter/material.dart';

/// 桌面最大宽（弹窗/弹层的宽度封顶）。窄屏仍吃满可用宽，不受此上限影响。
const double kSheetMaxWidth = 480;

/// 连续宽度策略的下限：内容再窄也不缩过此宽。
const double kSheetMinWidth = 360;

/// 水平两侧 inset（与 Material `AlertDialog` 默认 insetPadding 一致）。
const double kSheetInsetH = 40;

/// 弹层最高高度：屏高 − 顶部安全区 − 顶栏 − 8 间距。
///
/// 与币种详情弹层同口径：顶部只留状态栏 + 顶栏 + 8，钱包名称行删掉后不再
/// 多留一条 kToolbarHeight（老板 2026-12-21）。[topInset] 必须从**调用方**
/// context 取——弹层 route 内顶部 padding 被 removePadding 抹成 0。
double kSheetMaxHeight(double screenHeight, double topInset) =>
    screenHeight - topInset - kToolbarHeight - 8;

/// 统一的底部弹层入口：解除默认 9/16 屏高上限，但封顶在 [kSheetMaxHeight]，
/// 不会盖住顶栏；内容矮时仍贴合内容。币种详情弹层自带固定高度，不走这里。
Future<T?> showDawnBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
}) {
  // topInset 从调用方 context 取（弹层 route 内 removePadding 抹成 0）。
  // maxHeight 不能传给 showModalBottomSheet 的 constraints：那值只在打开时
  // 算一次，桌面窗口 resize 后旧上限不动，高弹层会顶到窗口顶部，关闭钮压在
  // iPhone XR 的系统时间上点不到（老板 2026-12-21）。改在 builder 内按当前
  // MediaQuery 每次重建实时算，窗口变矮弹层随之收窄，始终只盖币种列表。
  final topInset = MediaQuery.paddingOf(context).top;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: backgroundColor,
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: kSheetMaxHeight(
          MediaQuery.sizeOf(sheetContext).height,
          topInset,
        ),
      ),
      child: builder(sheetContext),
    ),
  );
}

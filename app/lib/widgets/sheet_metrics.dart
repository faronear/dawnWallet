/// 弹窗 / 弹层的统一宽度策略（老板 2026-12-07：单一源）。
///
/// 此前 480 在锁屏页、添加币种弹窗、设置锁屏码弹窗各写一份私有常量，新增弹窗
/// 很容易又抄一个 480 或写成别的值，导致同屏弹窗宽窄不一。这里集中定义宽度
/// 策略，所有弹窗/弹层引用同一组常量，改一处全局生效。
library;

/// 桌面最大宽（弹窗/弹层的宽度封顶）。窄屏仍吃满可用宽，不受此上限影响。
const double kSheetMaxWidth = 480;

/// 连续宽度策略的下限：内容再窄也不缩过此宽。
const double kSheetMinWidth = 360;

/// 水平两侧 inset（与 Material `AlertDialog` 默认 insetPadding 一致）。
const double kSheetInsetH = 40;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 等「含本轮 setState 变化的一帧」真正画上屏再继续。
///
/// 用途：PIN 验证类入口（锁屏页 / 验证门 / 设锁弹窗旧码验证）在
/// `setState(清红字 + 忙碌反馈)` 之后、Argon2id 验证之前调用——Argon2id
/// （pwhash）是同步 FFI 计算，一跑就占满 UI isolate，不等到这一帧画完，
/// 用户就会看到旧红字冻在屏上直到验证结束。
///
/// 为什么连等两帧：单次 [WidgetsBinding.endOfFrame] 只等「当前帧」结束——
/// 如果调用时恰有一帧正在绘制中（输入框光标闪烁、水波纹动画都会周期性
/// 产生帧），那一帧是 setState **之前**就开始画的，不含本次变化；等完它
/// 就直接往下跑，清空动作没上屏。连等两帧保证第二帧必含本次变化。
/// （若首帧已包含变化，第二帧只是多等 ~16ms 的空帧，无害。）
Future<void> waitFramePainted() async {
  await WidgetsBinding.instance.endOfFrame;
  await SchedulerBinding.instance.endOfFrame;
}

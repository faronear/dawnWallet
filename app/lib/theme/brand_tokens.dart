import 'package:flutter/material.dart';

import '../widgets/brand_gradient_background.dart';

/// 界面语义色 token —— **语义 → 具体颜色**的唯一映射处。
///
/// 为什么要这一层（老板 2026-12-06）：「电光蓝代表选中/高亮」只是当前的选择，
/// 将来可能换别的颜色、或开放多个界面主题让用户自选。界面代码一律引用本文件的
/// **语义名**（"这是选中色"），不直接引用调色板里的物理色（`BrandGradientBackground.
/// electricBlue` 之类）——换色/上多主题时只改本文件一行，全部引用点自动跟随。
///
/// 分层：`brand_gradient_background.dart` 持**物理色板**（品牌渐变的具体色值），
/// 本文件持**语义映射**，界面代码只认语义。
abstract final class BrandTokens {
  /// 品牌主色 / 主题种子：派生 `colorScheme` 全家（primary、container 系列…）。
  /// 角色是"DAWN 这个品牌的底色"，与下面的 [kActiveColor] 是**不同语义**，
  /// 只是当前取值相同。
  static const Color brandPrimary = BrandGradientBackground.electricBlue;

  /// 选中 / 高亮 / 主操作色：代表"被选中、已启用、当前激活、主按钮"的强调色。
  ///
  /// 当前落点（换色时这些地方一起变）：选项弹层选中行、账户卡选中态、币种显示
  /// 开关的开启轨道、FilledButton（提交/主操作）、向导创建卡、输入框焦点描边、
  /// 锁屏码设置双标签「更改」段。
  ///
  /// 不在本语义内的（各守各的角色，换色不跟随）：
  /// - 控件强调（时长轴滑块等）——走 Material 派生色，与主色留层次差（特性）；
  /// - 危险操作（清除/删除）——`colorScheme.error` / `secondary`；
  /// - 第二动作区分色（向导「导入」卡的紫）——独立色值。
  static const Color activeColor = brandPrimary;
}

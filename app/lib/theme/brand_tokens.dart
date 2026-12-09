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

  /// 卡片悬停 / 点按反馈——中性半透明蒙版（老板 2026-12-09：金黄反馈太
  /// 显眼，改回默认那种灰色半透明蒙版）。余额卡、钱包卡、隐藏币圆卡与
  /// 拖拽拖影共用一处定义：
  /// - [inkScrimColor] 浅色卡（白底 / 灰底）用黑灰蒙版
  /// - [inkScrimOnDarkColor] 深色卡（自添币黑底 / 深圆卡）用白灰蒙版——
  ///   灰叠深底看不见，白蒙版与深色卡的既有白色系反馈一致
  static const Color inkScrimColor = Color(0xFF000000);
  static const Color inkScrimOnDarkColor = Color(0xFFFFFFFF);

  /// 透明度档位（黑白蒙版共用）：悬停 0.10 / 按住 0.14 / 水波纹 0.18。
  static const double inkHoverOpacity = 0.10;
  static const double inkHighlightOpacity = 0.14;
  static const double inkSplashOpacity = 0.18;

  /// 钱包卡渐变（老板 2026-12-09：纯色太没有质感，卡面改暖金渐变 +
  /// 柔光高光；仍保留金黄系，白底太没质感）：
  /// - [walletCardGradient] 常态：奶金 → 柔金，左上亮右下深
  /// - [walletCardActiveGradient] 选中：深琥珀金，与常态拉开明显差距
  ///   （老板 2026-12-09：原选中色和常态太接近，不够显眼）
  /// - [walletCardActiveBorderColor] 选中卡深金描边，勾出轮廓
  /// - [walletCardSheenGradient] 斜向白色高光带，叠在卡面上模拟反光
  static const LinearGradient walletCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFF9E6), Color(0xFFF7DFA0)],
  );
  static const LinearGradient walletCardActiveGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFD466), Color(0xFFF5A623)],
  );
  static const Color walletCardActiveBorderColor = Color(0xFFC98200);
  static const LinearGradient walletCardSheenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.28, 0.42, 0.62],
    colors: [
      Color(0x00FFFFFF), // 透明
      Color(0x2EFFFFFF), // 白 18%：柔光带峰值
      Color(0x0AFFFFFF), // 白 4%：拖尾
      Color(0x00FFFFFF), // 透明
    ],
  );
}

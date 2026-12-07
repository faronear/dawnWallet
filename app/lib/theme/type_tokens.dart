/// 字体 token（老板 2026-12-08：地址要等宽字体，逐字符对齐才好核对）。
///
/// 不打包字体文件——用各平台自带的等宽家族：Android/Linux 走通用名
/// `monospace`，Apple 平台用 Menlo，Windows 用 Consolas。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 当前平台的等宽字体家族名（平台自带，零依赖）。
String get monospaceFontFamily {
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return 'Menlo';
    case TargetPlatform.windows:
      return 'Consolas';
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
    case TargetPlatform.linux:
      return 'monospace';
  }
}

/// 在 [base] 上套等宽字体——地址这类需要逐字符对齐的文本用。
TextStyle monospaceStyle(TextStyle? base) =>
    (base ?? const TextStyle()).copyWith(fontFamily: monospaceFontFamily);

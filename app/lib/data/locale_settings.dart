import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';

import 'local_database.dart';

/// 语言偏好选项：zh / en（"跟随系统"已于 2026-12-02 删除——只在首启时用系统
/// 语言定一次默认，之后不存在 system 状态，见 [defaultLocalePref]）。
const List<String> kLocaleOptions = ['zh', 'en'];

/// 选项标签（自带双语，切换菜单直接用）。
const Map<String, String> kLocaleLabels = {
  'zh': '中文',
  'en': 'English',
};

/// 首启默认：无存档偏好时按系统语言映射（zh → zh，其他 → en）。
String defaultLocalePref() =>
    PlatformDispatcher.instance.locale.languageCode.startsWith('zh')
        ? 'zh'
        : 'en';

/// 语言切换通知：EinzApp 监听后重建 MaterialApp（即时生效）。
final ValueNotifier<String> localeNotifier =
    ValueNotifier<String>(defaultLocalePref());

/// 语言偏好设置（存本设备 app_state，key='locale'）。
class LocaleSettings {
  LocaleSettings(this.db);

  final LocalDatabase db;

  static const _kKey = 'locale';

  /// 当前语言偏好（'zh'/'en'，无存档时按系统语言兜底，见 [defaultLocalePref]）。
  Future<String> load() async {
    final row = await (db.select(db.appState)..where((s) => s.key.equals(_kKey))).getSingleOrNull();
    final v = row?.value;
    return (v == null || !kLocaleOptions.contains(v)) ? defaultLocalePref() : v;
  }

  /// 保存语言偏好并通知重建。
  Future<void> save(String locale) async {
    assert(kLocaleOptions.contains(locale), '非法语言偏好: $locale');
    await (db.into(db.appState))
        .insertOnConflictUpdate(AppStateCompanion.insert(key: _kKey, value: locale));
    localeNotifier.value = locale;
  }

  /// 解析实际 Locale：偏好即结果（仅 zh/en，无 system 分支）。
  Locale resolve(String pref, Locale systemLocale) {
    assert(kLocaleOptions.contains(pref), '非法语言偏好: $pref');
    return Locale(pref);
  }
}

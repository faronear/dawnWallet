import 'dart:io';

import 'package:flutter/foundation.dart';

/// dev 运行的数据目录隔离：`--dart-define=devDataDir=<子目录名>`。
///
/// **历史背景**：早期 debug 版与正式版是同一个 bundle id、同一个沙盒容器，无法分开
/// 数据，于是用这个 define 把这次运行用到的目录挪到基础目录下的 `dev-*/` 子目录：
/// DB 在 Documents、附件在 Application Support、媒体缓存在 Caches，三处都经
/// [applyDevDataDir]。当时密钥那边靠 `securePrefix` define 换命名空间。
///
/// **现状（2026-12-09 起）**：三平台 debug 已各有独立 bundle id（正式版 + `.dev`，
/// 见 `aimemo/appIdentifiers.md`），沙盒容器与 Keychain 天然隔离；Keychain 前缀也
/// 改由 bundle id 派生（见 `secure_store.dart`）。因此这层 `dev/` 子目录**已不再是
/// 隔离所必需**，属于历史遗留的额外一层。目前保留是为了不动现有测试数据（库就在
/// `dev/` 下），将来彻底切换时可连同 define 一起移除。
///
/// 用法见 `package.json` 的 `app-mac-run`。
///
/// ⚠ 发布脚本与 CI 绝不传这个 define（同 `docs/SERVER_SETTINGS.md` §6 的红线）。
/// 开关**只在非 release 构建生效**（[devDataDirIsolated] 内含 `!kReleaseMode`），
/// 万一被烘进发布包也只是被忽略，不会让正式版"看起来没数据"。
const String kDevDataDir = String.fromEnvironment('devDataDir');

/// 本次运行是否启用 dev 数据目录隔离。
bool get devDataDirIsolated => !kReleaseMode && kDevDataDir.isNotEmpty;

/// 在 [base] 目录下追加 dev 子目录并确保存在。
///
/// 只在 [devDataDirIsolated] 为真时调用（DB 那处是这个用法：`databaseDirectory` 传
/// null 等于"用 drift 默认"，所以生产路径连一次函数调用都不多）。
Future<Directory> devSubDir(Future<Directory> Function() base) async {
  final dir = await base();
  final sub = Directory('${dir.path}${Platform.pathSeparator}$kDevDataDir');
  await sub.create(recursive: true); // create 幂等，已存在时 no-op
  return sub;
}

/// 统一入口：启用隔离 → dev 子目录；否则原样返回基础目录（**生产行为不变**）。
Future<Directory> applyDevDataDir(Future<Directory> Function() base) =>
    devDataDirIsolated ? devSubDir(base) : base();

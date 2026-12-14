import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'app_lock.dart';
import 'dev_data_dir.dart';
import 'local_database.dart';
import 'secure_store.dart';
import '../wallet/wallet_store.dart' as wallet;

/// 清空**整机**全部本地数据，回到"新设备"状态（"整机清空"原语）。
///
/// 2026-12-03 聊天栈裁剪后只剩本地库 + 安全存储（einz 时代的附件/媒体缓存
/// 与内存会话已随聊天功能删除）。
///
/// **按行删除而不是删库文件**：`LocalDatabase.shared` 是静态单例，删文件要先
/// close、close 之后不能再复用；按行删则本次进程可以继续跑，清完直接进向导。
Future<void> resetLocalData(LocalDatabase db) async {
  await db.delete(db.appState).go();
  await SecureStore.deleteAll(AppLockService.secureKeys);
  // 钱包账户（含助记词）一并清空——整机清空不留任何密钥材料
  await SecureStore.deleteAll(['accounts']);
  wallet.WalletStore.clearInMemory();
  wallet.WalletStore.clearSessionCaches();
}

/// **兜底清空**（当 [resetLocalData] 本身失败时用——本地库**打不开**：迁移抛错 / 文件
/// 损坏）。**关连接 + 删库文件**（含 `-wal`/`-shm`，dev 隔离目录同款路径）+
/// 清安全存储。
///
/// close 后本进程的旧连接不可复用，但删掉的是旧库文件——调用 `LocalDatabase
/// .resetShared()` 重建连接后，drift 惰性打开会在新文件上建全新空库，可原地
/// 继续（2026-12-12 移植 einz）。仅当重建后仍查不动（环境彻底坏）才退出应用。
Future<void> hardResetLocalData(LocalDatabase db) async {
  // 1) 释放库连接（关不掉也要继续删文件，尽力而为）
  try {
    await db.close();
  } catch (_) {}
  // 2) 删库文件：drift_flutter 固定 `<Documents|dev-/ >/app.sqlite`
  try {
    final dir = devDataDirIsolated
        ? await devSubDir(getApplicationDocumentsDirectory)
        : await getApplicationDocumentsDirectory();
    for (final suffix in const ['', '-wal', '-shm']) {
      final f = File('${dir.path}${Platform.pathSeparator}app.sqlite$suffix');
      if (f.existsSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  } catch (_) {}
  // 3) 安全存储（含钱包助记词）
  try {
    await SecureStore.deleteAll(AppLockService.secureKeys);
  } catch (_) {}
  try {
    await SecureStore.deleteAll(['accounts']);
  } catch (_) {}
  wallet.WalletStore.clearInMemory();
  wallet.WalletStore.clearSessionCaches();
}

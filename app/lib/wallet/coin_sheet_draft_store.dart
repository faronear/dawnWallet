/// 弹层表单草稿（2026-12-14）：翻页不再依赖 keepAlive——虚拟副本可以无限
/// 翻，保活会让访问过的每一页（连同 3 个 TextEditingController 和可能的
/// HTTP 连接池）常驻。翻走时页面被销毁，这里记住用户填了一半的东西，翻回
/// 或重开时恢复；不含任何链上状态（余额/进度另有 SendProgressStore 等进程
/// 级 store）。
///
/// 草稿拆两层（2026-12-14 重构）：
/// - 币种级 `账户|coin.key`：地址格式/合约版本**选择器**、tab、费率档位。
///   选择器必须在币种级——读草稿时还不知道地址，键里带地址就查不到它；
/// - 地址级 `账户|coin.key|地址`（见 [CoinSheetFormDraftStore]）：转账表单
///   内容（收款地址/金额/附言），随 SegWit/Legacy、V5/V4 各存各的。
///
/// 持久化（2026-12-14 老板拍板）：**选择器**（地址格式/合约版本）落
/// LocalDatabase AppState（纯 UI 元数据，不进 Keychain），下次启动弹层
/// 停在上次选的抽屉；表单内容与 tab/费率档是会话级的，不落盘。
library;

import 'dart:convert';

import '../data/local_database.dart';
import 'fee_tier.dart';

/// 币种级草稿：地址类型选择器 + 弹层 UI 偏好。
class CoinSheetDraft {
  CoinSheetDraft();

  /// 底部标签 0=收款 1=转账 2=历史。
  int? tab;

  /// BTC 费率档位。
  FeeTier? feeTier;

  /// BTC 收款地址格式 0=SegWit 1=Legacy 2=P2SH。
  int? btcAddressType;

  /// TON 合约版本 0=V5 1=V4。
  int? tonContractVersion;
}

/// 地址级草稿：转账表单内容（随地址类型各存各的）。
class CoinSheetFormDraft {
  CoinSheetFormDraft();

  /// 转账表单：对方地址 / 金额 / TON 附言。
  String? to;
  String? amount;
  String? comment;
}

class CoinSheetDraftStore {
  CoinSheetDraftStore._();

  static final Map<String, CoinSheetDraft> _records = {};

  /// 选择器持久化在 LocalDatabase AppState（纯 UI 元数据，不进 Keychain，
  /// 与 wallet.hiddenCoins 同款读写模式）。
  static const _persistKey = 'wallet.coinSheetDrawers';
  static LocalDatabase get _db => LocalDatabase.shared;

  /// 取该币的草稿；没有就建一份（空草稿 = 各字段用默认值）。
  static CoinSheetDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetDraft.new);

  static CoinSheetDraft? get(String key) => _records[key];

  static void clear(String key) => _records.remove(key);

  /// 启动时把持久化的选择器读进内存（main 里调用；表单内容不持久化）。
  static Future<void> load() async {
    final row = await (_db.select(_db.appState)
          ..where((s) => s.key.equals(_persistKey)))
        .getSingleOrNull();
    if (row == null || row.value.isEmpty) return;
    final raw = jsonDecode(row.value) as Map<String, dynamic>;
    raw.forEach((key, v) {
      final map = v as Map<String, dynamic>;
      final draft = ensure(key);
      draft.btcAddressType = (map['btc'] as num?)?.toInt();
      draft.tonContractVersion = (map['ton'] as num?)?.toInt();
    });
  }

  /// 把 [key] 的选择器写进持久化层（抽屉切换/弹层销毁时调用；
  /// fire-and-forget）。
  static Future<void> persistSelector(String key) async {
    final draft = _records[key];
    final map = await _loadPersisted();
    if (draft == null) {
      map.remove(key);
    } else {
      map[key] = {
        if (draft.btcAddressType != null) 'btc': draft.btcAddressType,
        if (draft.tonContractVersion != null) 'ton': draft.tonContractVersion,
      };
    }
    await _db.into(_db.appState).insertOnConflictUpdate(
          AppStateCompanion.insert(key: _persistKey, value: jsonEncode(map)),
        );
  }

  /// 读出持久化的选择器表（整包 JSON）。
  static Future<Map<String, dynamic>> _loadPersisted() async {
    final row = await (_db.select(_db.appState)
          ..where((s) => s.key.equals(_persistKey)))
        .getSingleOrNull();
    if (row == null || row.value.isEmpty) return {};
    return jsonDecode(row.value) as Map<String, dynamic>;
  }

  /// 清掉某账户的全部草稿（账户删除/登出处调用）；持久化层同步清理。
  static Future<void> clearAccount(String accountId) async {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
    final map = await _loadPersisted();
    map.removeWhere((key, _) => key.startsWith('$accountId|'));
    await _db.into(_db.appState).insertOnConflictUpdate(
          AppStateCompanion.insert(key: _persistKey, value: jsonEncode(map)),
        );
  }
}

/// 地址级表单内容草稿，键 `账户|coin.key|地址`。
class CoinSheetFormDraftStore {
  CoinSheetFormDraftStore._();

  static final Map<String, CoinSheetFormDraft> _records = {};

  static CoinSheetFormDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetFormDraft.new);

  static CoinSheetFormDraft? get(String key) => _records[key];

  /// 清掉某地址的表单草稿（发送成功后清空表单用）。
  static void clear(String key) => _records.remove(key);

  /// 测试用：全部条目（键里的地址由派生决定，测试拿不到字面值）。
  static Map<String, CoinSheetFormDraft> get recordsForTest => _records;

  /// 清掉某账户的全部表单草稿（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }
}

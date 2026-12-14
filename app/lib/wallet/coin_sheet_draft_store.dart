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
library;

import 'fee_tier.dart';

/// 币种级草稿：地址类型选择器 + 弹层 UI 偏好。
class CoinSheetDraft {
  CoinSheetDraft();

  /// 底部标签 0=收款 1=转账 2=历史。
  int? tab;

  /// BTC 费率档位。
  FeeTier? feeTier;

  /// BTC 收款地址格式 0=SegWit 1=Legacy。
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

  /// 取该币的草稿；没有就建一份（空草稿 = 各字段用默认值）。
  static CoinSheetDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetDraft.new);

  static CoinSheetDraft? get(String key) => _records[key];

  static void clear(String key) => _records.remove(key);

  /// 清掉某账户的全部草稿（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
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

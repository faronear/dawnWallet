/// 弹层表单草稿（2026-12-14）：翻页不再依赖 keepAlive——虚拟副本可以无限
/// 翻，保活会让访问过的每一页（连同 3 个 TextEditingController 和可能的
/// HTTP 连接池）常驻。翻走时页面被销毁，这里按『账户|coin.key』记住用户
/// 填了一半的东西，翻回或重开时恢复；不含任何链上状态（余额/进度另有
/// SendProgressStore 等进程级 store）。
library;

import 'fee_tier.dart';

class CoinSheetDraft {
  CoinSheetDraft();

  /// 转账表单：对方地址 / 金额 / TON 附言。
  String? to;
  String? amount;
  String? comment;

  /// 底部标签 0=收款 1=转账 2=历史。
  int? tab;

  /// BTC 费率档位。
  FeeTier? feeTier;

  /// BTC 收款地址格式 0=SegWit 1=Legacy。
  int? btcAddressType;

  /// TON 合约版本 0=V5 1=V4。
  int? tonContractVersion;
}

class CoinSheetDraftStore {
  CoinSheetDraftStore._();

  static final Map<String, CoinSheetDraft> _records = {};

  /// 取该币的草稿；没有就建一份（空草稿 = 各字段用默认值）。
  static CoinSheetDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetDraft.new);

  static CoinSheetDraft? get(String key) => _records[key];

  static void clear(String key) => _records.remove(key);
}

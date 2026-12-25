/// 币种卡与币种弹层共用的 USD 估值快照（老板 2026-12-24 定稿，2026-12-25 修订）。
///
/// 按币累积最近一次成功价；成功响应缺价 / 已无报价 / 取价失败都不抹旧价，
/// 只标陈旧。资产估值在**初次计算成功前**一律不显示（不能计算就不显示），
/// 初次成功后按普遍规则：显示最新估值，或沿用历史单价按当前余额重算
/// （现价、余额任一为旧/失败即染红）；现价或余额任一在呼吸查询，资产估值也呼吸。
/// 市场单价不依赖余额，无历史价时显示 [kUsdPricePending]。
///
/// 共享范围：每个资产页一份实例，按 WalletCoin.key（chain / chain:合约）索引；
/// 可见卡、隐藏币托盘弹层及同一币种的不同地址格式抽屉共用这一份。余额按地址槽
/// 各自独立，资产价始终用「当前抽屉余额 × 共享币价」重算；余额为 '...' 时不渲染。
/// 不缓存历史估值文本，因此同一币的不同抽屉余额不同也不会串用彼此的数字。
/// 完整口径见 aimemo/20261225_usdValuation.md。
library;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart' as intl;

import 'price_provider.dart' show CoinPrice;

/// 余额尚未取到时的占位（coin_sheet.dart 的 balancePending 与之同源）。
const String kBalancePending = '...';

/// USD 单价占位：尚无历史价时显示（仅单价，资产估值不显示占位）。
const String kUsdPricePending = r'$—';

class UsdValuation extends ChangeNotifier {
  final Map<String, CoinPrice> _prices = {};
  final Set<String> _staleKeys = {};
  bool _failed = false;
  bool _loading = false;

  /// 币价查询中：资产估值/单价据此与余额呼吸同步。
  bool get loading => _loading;

  void setLoading(bool value) {
    if (_loading == value) return;
    _loading = value;
    notifyListeners();
  }

  /// 本轮取价成功：按币覆盖，未返回有效报价的已取价币种标陈旧（沿用旧价并染红）。
  void applyPrices(Map<String, CoinPrice> prices) {
    _prices.addAll(prices);
    _staleKeys
      ..clear()
      ..addAll(_prices.keys.where((key) => !prices.containsKey(key)));
    _failed = false;
    notifyListeners();
  }

  /// 本轮取价失败：保留旧价，估值行全部染红（含无历史价的单价占位）。
  void markFailure() {
    _failed = true;
    notifyListeners();
  }

  /// 切钱包：清陈旧标记；币价是全局行情，资产价按当前账户余额重算。
  void resetForAccount() {
    _staleKeys.clear();
    notifyListeners();
  }

  /// 市场单价文本（第三行左侧显示），不依赖余额；无历史价时 [kUsdPricePending]。
  String unitPriceTextFor(String coinKey) {
    final price = _prices[coinKey];
    if (price == null) return kUsdPricePending;
    final digits = price.usd >= 1 ? 2 : price.usd >= 0.01 ? 4 : 6;
    return intl.NumberFormat.currency(
      symbol: r'$',
      decimalDigits: digits,
    ).format(price.usd);
  }

  /// 市场单价行是否染红：取价失败（含 $— 占位）或缺价沿用旧价。
  bool unitPriceFailedFor(String coinKey) =>
      _failed || _staleKeys.contains(coinKey);

  /// 资产估值文本；[balance] 为 null、'...' 或不可解析，或该币从未取到价时
  /// 返回 null（不渲染，不显示 $— 占位，老板 2026-12-25）。
  /// 取价失败/缺价时沿用历史单价与**当前余额**重算并染红：估值是
  /// （余额 × 单价）的纯函数，同一币的不同抽屉余额不同也不会串用旧数字，
  /// 宁可空白也不错数（老板 2026-12-25）。
  String? textFor(String coinKey, String? balance) {
    if (balance == null || balance == kBalancePending) return null;
    final price = _prices[coinKey];
    final amount = double.tryParse(balance);
    if (price == null || amount == null) return null;
    final usd = amount * price.usd;
    // 小额（< $0.01 非零）用更多小数位，避免显示成 $0.00。
    final digits = usd > 0 && usd < 0.01 ? 6 : 2;
    return intl.NumberFormat.currency(
      symbol: r'$',
      decimalDigits: digits,
    ).format(usd);
  }

  /// 资产估值行是否染红：现价或余额任一为旧/失败即染红
  /// （[balanceFailed] 来自资产卡/弹层的余额失败标记）；
  /// 余额不可解析或 '...' 时估值不渲染，无所谓染红。
  bool failedFor(
    String coinKey,
    String? balance, {
    bool balanceFailed = false,
  }) {
    if (balance == null || balance == kBalancePending) return false;
    return _failed || _staleKeys.contains(coinKey) || balanceFailed;
  }
}

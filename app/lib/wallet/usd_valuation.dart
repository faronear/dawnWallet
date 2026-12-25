/// 币种卡与币种弹层共用的 USD 估值快照（老板 2026-12-24 定稿）。
///
/// 按币累积最近一次成功价；成功响应缺价 / 已无报价 / 取价失败都不抹旧价，
/// 只标陈旧。沿用历史估值时染红；该币从未成功估值过则显示 [kUsdPricePending]；
/// 取价失败时占位 [kUsdPricePending] 同样染红（同余额查询失败的三点逻辑）。
library;

import 'package:intl/intl.dart' as intl;

import 'price_provider.dart' show CoinPrice;

/// 余额尚未取到时的占位（coin_sheet.dart 的 balancePending 与之同源）。
const String kBalancePending = '...';

/// USD 估值占位：尚无历史估值时显示。
const String kUsdPricePending = r'$—';

class UsdValuation {
  final Map<String, CoinPrice> _prices = {};
  final Set<String> _staleKeys = {};
  final Map<String, String> _lastTexts = {};
  bool _failed = false;

  /// 本轮取价成功：按币覆盖，未返回有效报价的已取价币种标陈旧（沿用旧价并染红）。
  void applyPrices(Map<String, CoinPrice> prices) {
    _prices.addAll(prices);
    _staleKeys
      ..clear()
      ..addAll(_prices.keys.where((key) => !prices.containsKey(key)));
    _failed = false;
  }

  /// 本轮取价失败：保留旧价，估值行全部染红（含无历史价的 $— 占位，
  /// 与余额查询失败的三点同口径）。
  void markFailure() => _failed = true;

  /// 切钱包：估值文本按账户重置；币价是全局行情，不动。
  void resetForAccount() {
    _lastTexts.clear();
    _staleKeys.clear();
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

  /// 估值行文本；[balance] 为 null 或 '...' 时返回 null（不渲染）。
  /// 价与余额有效时刷新历史估值文本；否则沿用历史文本，从未成功过则占位。
  String? textFor(String coinKey, String? balance) {
    if (balance == null || balance == kBalancePending) return null;
    final price = _prices[coinKey];
    final amount = double.tryParse(balance);
    if (price == null || amount == null) {
      return _lastTexts[coinKey] ?? kUsdPricePending;
    }
    final usd = amount * price.usd;
    // 小额（< $0.01 非零）用更多小数位，避免显示成 $0.00。
    final digits = usd > 0 && usd < 0.01 ? 6 : 2;
    final formatted = intl.NumberFormat.currency(
      symbol: r'$',
      decimalDigits: digits,
    ).format(usd);
    _lastTexts[coinKey] = formatted;
    return formatted;
  }

  /// 估值行是否染红：取价失败时连 $— 占位一起染红（同余额三点）；
  /// 否则仅在沿用旧估值（缺价 / 余额不可解析）时染红。
  bool failedFor(String coinKey, String? balance) {
    if (_failed) return true;
    if (!_lastTexts.containsKey(coinKey)) return false;
    final balanceUnparseable = balance != null &&
        balance != kBalancePending &&
        double.tryParse(balance) == null;
    return _staleKeys.contains(coinKey) || balanceUnparseable;
  }
}

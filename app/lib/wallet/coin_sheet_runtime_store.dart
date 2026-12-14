/// 弹层单币的运行结果缓存（2026-12-14）：余额、失败标记、TON/BTC 各版本
/// 余额。页面改为「翻走即销毁」之后，这些跟着搬到这里：
///
/// - 余额与失败色：新页直接显示上一轮结果，不再闪 '...'；
/// - 各版本余额：切 V5/V4、SegWit/Legacy 时先回显上次结果再后台重查。
///
/// 刻意**不**存「在途查询」：翻回来就是正常再查一次，旧那轮自己跑完、
/// 结果照样写回这里与列表。多一次请求换掉跨页面的 future 管理（老板
/// 2026-12-14 拍板：体验差别不可见，实现简单优先）。
library;

class CoinSheetRuntime {
  /// 最近一次查询的结果文本（失败时保留旧值，只染红）。
  String? lastText;

  /// 最近一次查询是否失败；null = 还没查过。
  bool? lastFailed;

  /// TON 各合约版本（0=V5 1=V4）最近一次余额。
  final Map<int, String> tonVersionBalances = {};

  /// BTC 各地址格式（0=SegWit 1=Legacy）最近一次余额。
  final Map<int, String> btcTypeBalances = {};
}

class CoinSheetRuntimeStore {
  CoinSheetRuntimeStore._();

  static final Map<String, CoinSheetRuntime> _records = {};

  static CoinSheetRuntime ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetRuntime.new);

  static CoinSheetRuntime? get(String key) => _records[key];
}

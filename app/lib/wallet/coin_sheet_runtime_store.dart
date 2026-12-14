/// 弹层单币运行时状态（2026-12-14）：余额、失败标记、在途查询、以及
/// TON/BTC 各版本余额缓存。页面改为「翻走即销毁」之后，这些必须外置：
///
/// - 在途查询：翻走前那一轮还在跑时，翻回来的新页**不重复查**，而是附着
///   等它结束再取结果——与「在途请求吞掉翻回补刷」同一条原则；
/// - 余额与失败色：新页直接显示上一轮结果，不再闪 '...'；
/// - 各版本余额：切 V5/V4、SegWit/Legacy 时先回显上次结果再后台重查。
library;

class CoinSheetRuntime {
  /// 最近一次查询的结果文本（失败时保留旧值，只染红）。
  String? lastText;

  /// 最近一次查询是否失败；null = 还没查过。
  bool? lastFailed;

  /// 该币当前是否有一轮余额查询在跑（跨页面实例共享）。
  Future<void>? inFlight;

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

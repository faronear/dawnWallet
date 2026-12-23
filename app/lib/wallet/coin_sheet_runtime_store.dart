/// 单地址余额查询槽（2026-12-14 重构）：进程级 store，键 `账户|币种|地址`
/// （见 buildProgressKey）。TON V5/V4、BTC SegWit/Legacy 是互不相同的地址，
/// 各占一个槽；EVM 一地址一槽。页面「翻走即销毁」后这些留在进程里：
/// - 翻回/切换地址类型时直接显示本槽最近结果，不再闪 '...'；
/// - 各槽互不干扰，切换地址不需要任何类型特判（键就是身份）。
library;

/// 单地址的余额查询状态：数字、失败色、查询代次。
class CoinSheetRuntimeSlot {
  /// 最近一次查询的结果文本（失败时保留旧值，只染红）。
  String? lastText;

  /// 最近一次查询是否失败；null = 还没查过。
  bool? lastFailed;

  /// 余额查询代次（评审 2026-12-14）：每轮查询开始时递增，写回前核对——
  /// 翻走即销毁后旧轮不会被取消，若它比新轮晚返回，不得用旧数据覆盖。
  int balanceQuerySeq = 0;

  /// 「Updated at HH:MM:SS + 数据来源」说明（老板 2026-12-19）：和余额同槽
  /// 保存，切抽屉/切币种/重开弹层时直接回放，避免清空重取导致屏幕跳格。
  /// lastSource=null 表示这一槽还没成功取到过余额（不显示说明）。
  String? lastSource;
  DateTime? lastUpdatedAt;
}

class CoinSheetRuntimeStore {
  CoinSheetRuntimeStore._();

  static final Map<String, CoinSheetRuntimeSlot> _records = {};

  static CoinSheetRuntimeSlot ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetRuntimeSlot.new);

  static CoinSheetRuntimeSlot? get(String key) => _records[key];

  /// TON 原生余额（nanoton）跨币种共享缓存，键 `账户id|ton|owner地址`
  /// （老板 2026-12-23）：原生 GRAM 与 jetton 弹层的 coin.key 不同，但
  /// jetton 押金同样从这个 owner 地址的原生余额扣。jetton 余额查询顺带
  /// 查原生余额若偶发失败（429/超时），用这份缓存兜底「手续费不足」判断，
  /// 避免余额明明为 0 却静默放行。
  static final Map<String, int> tonNativeBalanceNanoton = {};

  static String tonNativeBalanceKey(String accountId, String ownerAddress) =>
      '$accountId|ton|$ownerAddress';

  /// 清掉某账户的全部槽位（账户删除/登出处调用；与草稿/反馈等 store 的
  /// clearAccount 口径一致：key 以「账户id|」开头）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
    tonNativeBalanceNanoton.removeWhere((key, _) => key.startsWith('$accountId|'));
  }

  /// 清空全部槽位（硬重置本地数据时调用，2026-12-14 评审）。
  static void clearAll() {
    _records.clear();
    tonNativeBalanceNanoton.clear();
  }
}

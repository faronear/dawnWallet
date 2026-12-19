/// 币种弹层「交易历史」的进程级缓存（2026-12-19）。
///
/// 弹层的历史页在 PageView 里，左右滑到别的币、或切 TON V5/V4、BTC 各格式
/// 时页面会被 dispose；把这些状态写进本 store（按 `账户|币种|地址` 分键，
/// 见 [buildProgressKey]），重开/切回时直接回放，不再从头拉取——和余额槽
/// [CoinSheetRuntimeStore] 同一套生命周期。
library;

import 'history_client.dart' show AddressTx;
import 'send_progress_store.dart' show buildProgressKey;

/// 单地址的历史缓存槽：列表、续页游标、失败态、刷新三点态、过期标记。
class CoinSheetHistorySlot {
  const CoinSheetHistorySlot({
    this.txs,
    this.nextCursor,
    this.failed = false,
    this.refreshFailed = false,
    this.stale = false,
    this.hasGap = false,
    this.gapCursor,
  });

  final List<AddressTx>? txs;
  final String? nextCursor;
  final bool failed;
  final bool refreshFailed;
  final bool stale;

  /// 断档补齐拉满上限仍没接上，中间有交易没显示（UI 提示）。
  final bool hasGap;

  /// 断档补齐停下的游标，「加载空缺」从此处继续拉。
  final String? gapCursor;
}

class CoinSheetHistoryStore {
  CoinSheetHistoryStore._();

  /// key = buildProgressKey(账户id, coinKey, 地址)
  static final Map<String, CoinSheetHistorySlot> _records = {};

  static CoinSheetHistorySlot? get(String key) => _records[key];

  static void put(String key, CoinSheetHistorySlot slot) => _records[key] = slot;

  /// 清掉某账户的全部历史槽（删账户时调用，键以「账户id|」开头）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }

  /// 清空全部（硬重置本地数据时调用；与其余进程级 store 口径一致）。
  static void clearAll() => _records.clear();
}

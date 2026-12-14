/// 转账进度/结果的跨弹层留存（2026-12-14 方案 1）。
///
/// 弹层（modal sheet）销毁后，发送流程与确认轮询仍在跑；把进度状态写到
/// 这里（按 `账户id|coin.key` 分键），重开详情弹层时回放，关掉也能看到结果。
///
/// 并发约定：
/// - 不同币种各自独立条目，互不干扰；
/// - 同一币种重复发送是**覆盖语义**：新交易开始时覆盖旧条目；
/// - 确认轮询写回前必须核对 [SendProgress.txid] 与自己的一致——旧轮询
///   晚到不得覆盖新交易的状态（同 asset_page 余额刷新的代数机制）。
library;

/// 单个币种的发送进度快照。
class SendProgress {
  const SendProgress({
    required this.busy,
    required this.failed,
    this.text,
    this.txid,
    this.explorerUrl,
    this.explorerText,
  });

  /// 该币种是否仍有发送流程在跑（弹层重开时据此禁用发送钮）。
  final bool busy;

  /// 进度/错误文案（本地化后的）。
  final String? text;

  /// 进度行是否失败色。
  final bool failed;

  /// 本条目对应的交易标识（写回校验：与正在轮询的 txid 一致才允许覆盖）。
  final String? txid;

  /// 区块浏览器链接与显示文本（确认成功后可点）。
  final String? explorerUrl;
  final String? explorerText;
}

class SendProgressStore {
  SendProgressStore._();

  /// key：`账户id|coin.key`（2026-12-14 起带账户——只按 `coin.key` 会把 A
  /// 钱包的转账提示串到 B 钱包，原生币的 coin.key 就是链名）。
  static final Map<String, SendProgress> _records = {};

  static SendProgress? get(String coinKey) => _records[coinKey];

  /// 无条件写入（发送开始/进度推进时用）。
  static void put(String coinKey, SendProgress record) =>
      _records[coinKey] = record;

  /// 带写回校验：仅当条目仍是 [expectedTxid] 对应的那笔交易时才写入，
  /// 防止旧轮询覆盖新交易的状态。`expectedTxid` 为 null 时跳过校验。
  static void putForTx(
    String coinKey,
    String? expectedTxid,
    SendProgress record,
  ) {
    final current = _records[coinKey];
    if (current?.txid != expectedTxid) return;
    _records[coinKey] = record;
  }

  static void clear(String coinKey) => _records.remove(coinKey);
}

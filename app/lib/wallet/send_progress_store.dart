/// 转账进度/结果的跨弹层留存（2026-12-14 方案 1）。
///
/// 弹层（modal sheet）销毁后，发送流程与确认轮询仍在跑；把进度状态写到
/// 这里（按 `账户id|coin.key|地址` 分键，见 [buildProgressKey]），重开详情
/// 弹层时回放，关掉也能看到结果。
///
/// 并发约定：
/// - 不同币种/地址各自独立条目，互不干扰；
/// - 同一地址重复发送是**覆盖语义**：新交易开始时无条件覆盖旧条目；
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

/// 进程级 store 的键：账户 + 币种 + （可选）具体地址。
///
/// 原生币的 `coin.key` 只是链名，而同一条链上可能有多个互不相同的账户：
/// BTC 的 SegWit / Legacy 是两套独立 UTXO，TON 的 V5 / V4 是两个不同合约
/// 出现在 Legacy 标签下（2026-12-14）。表单草稿的选择器（地址格式/合约
/// 版本）是币种级状态，传 [address] = null 保持按账户+币种共享；余额与
/// 失败色按地址槽位细分（在 CoinSheetRuntimeStore 里），不共用这一层键。
String buildProgressKey(String accountId, String coinKey, [String? address]) =>
    address == null || address.isEmpty
        ? '$accountId|$coinKey'
        : '$accountId|$coinKey|$address';

class SendProgressStore {
  SendProgressStore._();

  /// key：`账户id|coin.key`（2026-12-14 起带账户——只按 `coin.key` 会把 A
  /// 钱包的转账提示串到 B 钱包，原生币的 coin.key 就是链名）。
  static final Map<String, SendProgress> _records = {};

  static SendProgress? get(String coinKey) => _records[coinKey];

  /// 无条件写入（发送开始/进度推进时用）：新一轮发送认领条目，不被上一轮
  /// 的 txid 校验拒绝——否则同一地址第二笔交易永远写不进 store。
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

  /// 清掉某账户的全部条目（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }
}

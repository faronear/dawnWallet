/// 转账进度/结果的跨弹层留存（2026-12-14 方案 1）。
///
/// 弹层（modal sheet）销毁后，发送流程与确认轮询仍在跑；把进度状态写到
/// 这里（按 `账户id|coin.key|地址` 分键，见 [buildProgressKey]），重开详情
/// 弹层时回放，关掉也能看到结果。
///
/// 并发约定（2026-12-14 重构为「轮次累积」）：
/// - 不同币种/地址各自独立条目，互不干扰；
/// - 同一轮发送内的进度行**累积显示**（新行加在开头，[SendProgress.text]），
///   直到下一次点击「发送」时 [SendProgressStore.startRound] 清掉重新开始；
/// - 轮内写回走 [SendProgressStore.appendForRound]：旧挂死轮晚到不得覆盖
///   新一轮（同 faucet 反馈的轮次单调语义）。
library;

/// 进程级 store 的键：账户 + 币种 + （可选）具体地址。
///
/// 原生币的 `coin.key` 只是链名，而同一条链上可能有多个互不相同的账户：
/// BTC 的 SegWit / Legacy 是两套独立 UTXO，TON 的 V5 / V4 是两个不同合约
/// 地址。领水/转账反馈必须按具体地址隔离，否则在 SegWit 下领的水会同时
/// 出现在 Legacy 标签下（2026-12-14）。表单草稿的选择器（地址格式/合约
/// 版本）是币种级状态，传 [address] = null 保持按账户+币种共享；余额与
/// 失败色按地址槽位细分（在 CoinSheetRuntimeStore 里），不共用这一层键。
String buildProgressKey(String accountId, String coinKey, [String? address]) =>
    address == null || address.isEmpty
        ? '$accountId|$coinKey'
        : '$accountId|$coinKey|$address';

/// 一条进度记录及其失败态（老板 2026-12-16：失败只染那一行，不整块变色）。
class ProgressLine {
  const ProgressLine({
    required this.text,
    required this.failed,
    this.warning = false,
  });

  final String text;
  final bool failed;

  /// 警示行（如确认追踪超时，结果未知）：UI 显示橙色而非失败红。
  /// 与 failed 可并存（整轮仍算失败，但这一行是「未知」不是「确定失败」）。
  final bool warning;
}

/// 一笔转账的摘要（发起瞬间快照）：From/To/Amount/Notes 结构化保存，
/// 与进度行分开，UI 用标签样式独立渲染（老板 2026-12-19）。
class TransferSummary {
  const TransferSummary({
    required this.from,
    required this.to,
    required this.amount,
    required this.symbol,
    this.note,
  });

  final String from;
  final String to;
  final String amount;
  final String symbol;
  final String? note;
}

/// 单个地址的发送进度快照。
class SendProgress {
  const SendProgress({
    required this.busy,
    required this.failed,
    this.text,
    this.lines = const [],
    this.round,
    this.txid,
    this.explorerUrl,
    this.explorerText,
    this.summary,
  });

  /// 该地址是否仍有发送流程在跑（弹层重开时据此禁用发送钮）。
  final bool busy;

  /// 最新一条进度是否失败色。
  final bool failed;

  /// 累积的进度文案，新的在前，多行显示（2026-12-14 老板拍板：进度行
  /// 累积而不是覆盖，直到下一次点击「发送」时清掉重新开始）。
  final String? text;

  /// 逐行进度（新行在前），每行带自己的失败态。渲染时按行染色——只有
  /// 报告失败的那条翻红，其余保持品牌色（老板 2026-12-16）。
  /// 不变量：必须与 [text] 在 appendForRound 里同步追加（text 每多一行
  /// '\n' 分隔的文案，lines 就多一条）——渲染只用其中之一，两者失步
  /// 会导致文本与行染色状态不一致。新增写入方务必走 appendForRound。
  final List<ProgressLine> lines;

  /// 本轮发送的代次标识（写回校验：只接受同轮的追加，旧挂死轮被拒）。
  final DateTime? round;

  /// 最新一笔交易的标识（浏览器链接等）。
  final String? txid;

  /// 区块浏览器链接与显示文本（确认成功后可点）。
  final String? explorerUrl;
  final String? explorerText;

  /// 发起瞬间的转账摘要（结构化），与进度行分开渲染。
  final TransferSummary? summary;
}

/// [SendProgress.busy] 的失效阈值（2026-12-14 评审）：广播 future 若挂死
/// （网络层永不返回），busy 会一直留在 store 里，重开弹层发送钮永久禁用、
/// 只能重启进程。与领水反馈的 3 分钟同口径。
const Duration staleBusyAfter = Duration(minutes: 3);

/// 该条目是否还处在有效的「发送中」：能判断为失效时不再拿它禁发送钮
/// （[SendProgress.busy] 之外的兜底，2026-12-14 评审）。
bool isStaleBusy(SendProgress? progress, {DateTime? now}) {
  // round == null 且 busy：正常写入路径（startRound）恒带 round，走到这里
  // 说明数据形状异常——保守按失效处理，宁可放开发送钮也不能让它永久禁用
  // （2026-12-14 评审）。
  final round = progress?.round;
  if (progress == null || !progress.busy) return false;
  if (round == null) return true;
  return (now ?? DateTime.now()).difference(round) > staleBusyAfter;
}

class SendProgressStore {
  SendProgressStore._();

  /// key：`账户id|coin.key|地址`（2026-12-14 起带账户与地址——只按
  /// `coin.key` 会把 A 钱包/另一个地址格式的转账提示串过来）。
  static final Map<String, SendProgress> _records = {};

  static SendProgress? get(String coinKey) => _records[coinKey];

  /// 新一轮发送：无条件认领并清空累积（2026-12-14 老板拍板：下一次点击
  /// 「发送」时立刻清掉，重新开始）。上一轮是否成功不影响本轮开新。
  static void startRound(String coinKey, DateTime round) =>
      _records[coinKey] =
          SendProgress(busy: true, failed: false, round: round);

  /// 轮内追加：新进度行加在反馈内容开头；仅当条目仍是 [round] 那一轮时
  /// 才写入——旧挂死轮晚到不得覆盖新一轮。[txid]/浏览器链接取新值，
  /// 缺省沿用旧值（链接始终指向最新一笔交易）。
  static void appendForRound(
    String coinKey,
    DateTime round, {
    required bool busy,
    required bool failed,
    String? line,
    String? txid,
    String? explorerUrl,
    String? explorerText,
    bool warning = false,
  }) {
    final current = _records[coinKey];
    if (current == null || current.round != round) return;
    _records[coinKey] = SendProgress(
      busy: busy,
      failed: failed,
      text: line == null
          ? current.text
          : (current.text == null || current.text!.isEmpty
              ? line
              : '$line\n${current.text}'),
      lines: line == null
          ? current.lines
          : [ProgressLine(text: line, failed: failed, warning: warning), ...current.lines],
      round: round,
      txid: txid ?? current.txid,
      explorerUrl: explorerUrl ?? current.explorerUrl,
      explorerText: explorerText ?? current.explorerText,
      summary: current.summary,
    );
  }

  /// 写入本轮转账摘要（结构化，与进度行分开）。只接受同轮写入，旧轮拒绝。
  static void setSummary(
    String coinKey,
    DateTime round,
    TransferSummary summary,
  ) {
    final current = _records[coinKey];
    if (current == null || current.round != round) return;
    _records[coinKey] = SendProgress(
      busy: current.busy,
      failed: current.failed,
      text: current.text,
      lines: current.lines,
      round: current.round,
      txid: current.txid,
      explorerUrl: current.explorerUrl,
      explorerText: current.explorerText,
      summary: summary,
    );
  }

  /// 清掉某账户的全部条目（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }

  /// 清空全部条目（硬重置本地数据时调用，2026-12-14 评审）：重置删掉了
  /// 账户但不留任何可达的键，旧条目必须一起清，否则下次弹层 dispose 会把
  /// 它们重新写回新的持久化层。
  static void clearAll() => _records.clear();
}

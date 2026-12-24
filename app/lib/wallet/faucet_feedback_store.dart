/// 单币种领水反馈的进程级快照（2026-12-14）。公开以便测试注入；生产只在
/// 币种弹层里用。键按「账户|币种|具体地址」隔离（见 buildProgressKey）。
library;

import 'send_progress_store.dart' show ProgressLine;

/// 领水阶段（老板 2026-12-24：进度文案与转账一样走 l10n，底层只报阶段）。
enum FaucetStep { challenge, pow, claim }

/// 领水各阶段的进度回调（老板 2026-12-23：像转账一样每步有反馈）。
/// 传阶段枚举，调用方据此查 l10n 并打戳写入反馈行。
typedef FaucetStepCallback = void Function(FaucetStep step);

/// 单币种领水反馈快照（busy / 成功失败与文案）。[at] 是写入时刻：回放时
/// busy 超过 3 分钟按失效处理，避免进程内请求挂死后永远转圈（2026-12-14）。
/// [round] 是发起那一轮领水的时刻：旧轮挂死请求晚到写回时据此识别自己，
/// 不再属于当前条目就拒绝覆盖（评审 2026-12-14）。
class FaucetFeedback {
  const FaucetFeedback({
    this.busy = false,
    this.message,
    this.failed = false,
    required this.at,
    this.round,
    this.lines = const [],
  });

  final bool busy;
  final String? message;
  final bool failed;
  final DateTime at;
  final DateTime? round;

  /// 逐步累积的进度行（老板 2026-12-23：像转账一样每步有反馈）。
  /// 新行在前，每行带自己的失败/警示态；与转账共用 [ProgressLine]。
  /// 旧轮只有单条 [message] 时这列表为空，UI 回退显示 [message]。
  final List<ProgressLine> lines;
}

/// 领水进度/结果的跨弹层留存（2026-12-14，与 SendProgressStore 同款）：
/// 弹层销毁后 PoW 申请流程仍在跑，状态按「账户|coin.key」写在这里，
/// 重开详情弹层时在 initState 回放，关掉再开也能看到上一笔的结果。
/// 覆盖语义：新一轮领水开始时覆盖旧条目。
class FaucetFeedbackStore {
  FaucetFeedbackStore._();

  static final Map<String, FaucetFeedback> _records = {};

  static FaucetFeedback? get(String coinKey) => _records[coinKey];

  /// 清空某条记录（测试隔离用）。
  static void clearForTest(String coinKey) => _records.remove(coinKey);

  /// 清掉某账户的全部条目（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }

  /// 清空全部条目（硬重置本地数据时调用，2026-12-14 评审）。
  static void clearAll() => _records.clear();

  /// 轮次认领：新一轮发起时无条件覆盖旧条目（2026-12-14）。同一地址上一轮
  /// 已完成时 current.round 是旧轮的，若新轮也走校验会被拒——第二轮的进度
  /// 永远写不进 store。认领之后的同轮写回才走 [putForRound] 校验。
  static void put(String coinKey, FaucetFeedback record) =>
      _records[coinKey] = record;

  /// 带代次校验的写入，语义是**轮次单调**：只接受「不早于当前条目轮次」
  /// 的写回（2026-12-14）。于是——
  /// - 首次写入（无旧条目）总能落库：否则反馈从不进 store，切走再切回就空
  ///   （老板实测的回归）；
  /// - 同一轮的后续写回（busy → 终态）正常覆盖；
  /// - 同地址新一轮申请的认领总能覆盖上一轮的终态条目；
  /// - 旧挂死轮的迟到写回（轮次早于当前条目）被拒，不覆盖新一轮。
  /// 轮次缺失（null）时无法比较，放行。
  static void putForRound(
    String coinKey,
    DateTime? round,
    FaucetFeedback record,
  ) {
    final currentRound = _records[coinKey]?.round;
    if (currentRound != null && round != null && currentRound.isAfter(round)) {
      return;
    }
    _records[coinKey] = record;
  }

  /// 新一轮领水认领：无条件覆盖旧条目并清空累积进度行，busy=true。
  /// 与 SendProgressStore.startRound 同款口径——下一步起走 appendForRound。
  static void startRound(String coinKey, DateTime round) => _records[coinKey] =
      FaucetFeedback(busy: true, at: DateTime.now(), round: round);

  /// 轮内追加一条进度行（新行在前，同时更新 message / failed / busy）。
  /// 只接受同轮写回；旧挂死轮晚到不得覆盖新一轮（与 putForRound 同款代次校验）。
  static void appendForRound(
    String coinKey,
    DateTime round,
    String line, {
    required bool busy,
    bool failed = false,
    bool warning = false,
  }) {
    final current = _records[coinKey];
    if (current == null || current.round != round) return;
    _records[coinKey] = FaucetFeedback(
      busy: busy,
      message: line,
      failed: failed,
      at: DateTime.now(),
      round: round,
      lines: [
        ProgressLine(text: line, failed: failed, warning: warning),
        ...current.lines,
      ],
    );
  }
}


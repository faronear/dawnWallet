// 领水反馈 store 的代次校验（2026-12-14）：
// - 首次写入（没有旧条目）必须成功——否则反馈从不落库，切走再切回就空；
// - 旧轮的迟到写回不得覆盖新一轮；
// - 同一轮可以覆盖（busy → 终态）。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/faucet_feedback_store.dart';

void main() {
  const key = 'acc-1|ton-testnet|0Qv5';

  // 共享进程级 store：每个用例结束清掉，避免轮次时间戳串场
  // （测试 2 里 newRound = now+1s 是未来时刻，会污染后续用例）。
  setUp(() => FaucetFeedbackStore.clearForTest(key));

  test('首次写入成功（回归：原实现把空当前条目当成代次不匹配）', () async {
    final round = DateTime.now();
    FaucetFeedbackStore.putForRound(
      key,
      round,
      FaucetFeedback(busy: true, at: round, round: round),
    );
    expect(FaucetFeedbackStore.get(key), isNotNull);
    expect(FaucetFeedbackStore.get(key)!.busy, isTrue);
  });

  test('旧轮晚到的写回不覆盖新一轮', () async {
    final oldRound = DateTime.now();
    final newRound = oldRound.add(const Duration(seconds: 1));
    FaucetFeedbackStore.putForRound(
      key,
      oldRound,
      FaucetFeedback(busy: false, message: 'old', at: oldRound, round: oldRound),
    );
    FaucetFeedbackStore.putForRound(
      key,
      newRound,
      FaucetFeedback(
        busy: true,
        message: 'new',
        at: newRound,
        round: newRound,
      ),
    );
    FaucetFeedbackStore.putForRound(
      key,
      oldRound,
      FaucetFeedback(
        busy: false,
        message: 'stale',
        at: oldRound,
        round: oldRound,
      ),
    );
    expect(FaucetFeedbackStore.get(key)!.message, 'new');
  });

  test('同一轮 busy → 终态正常覆盖', () async {
    final round = DateTime.now();
    FaucetFeedbackStore.putForRound(
      key,
      round,
      FaucetFeedback(busy: true, at: round, round: round),
    );
    FaucetFeedbackStore.putForRound(
      key,
      round,
      FaucetFeedback(
        busy: false,
        message: 'queued',
        at: round,
        round: round,
      ),
    );
    final record = FaucetFeedbackStore.get(key)!;
    expect(record.busy, isFalse);
    expect(record.message, 'queued');
  });

  test('逐步进度行累积（新行在前，每行带自己的失败态）', () {
    final round = DateTime.now();
    FaucetFeedbackStore.startRound(key, round);
    FaucetFeedbackStore.appendForRound(key, round, '开始申请测试币', busy: true);
    FaucetFeedbackStore.appendForRound(key, round, '正在获取挑战', busy: true);
    FaucetFeedbackStore.appendForRound(key, round, '正在解算 PoW', busy: true);
    FaucetFeedbackStore.appendForRound(key, round, '已入队', busy: false);

    final record = FaucetFeedbackStore.get(key)!;
    expect(record.busy, isFalse);
    expect(record.message, '已入队');
    expect(record.lines.map((l) => l.text).toList(), [
      '已入队',
      '正在解算 PoW',
      '正在获取挑战',
      '开始申请测试币',
    ]);
    expect(record.lines.every((l) => !l.failed), isTrue);

    // 失败行只染那一行
    final failRound = round.add(const Duration(seconds: 1));
    FaucetFeedbackStore.startRound(key, failRound);
    FaucetFeedbackStore.appendForRound(key, failRound, '正在获取挑战', busy: true);
    FaucetFeedbackStore.appendForRound(key, failRound, '429 限流',
        busy: false, failed: true);
    final failed = FaucetFeedbackStore.get(key)!;
    expect(failed.lines.length, 2);
    expect(failed.lines.first.failed, isTrue);
    expect(failed.lines.last.failed, isFalse);
  });

  test('旧轮迟到的进度行不覆盖新一轮', () {
    final oldRound = DateTime.now();
    final newRound = oldRound.add(const Duration(seconds: 1));
    FaucetFeedbackStore.startRound(key, oldRound);
    FaucetFeedbackStore.appendForRound(key, oldRound, '旧轮', busy: true);
    FaucetFeedbackStore.startRound(key, newRound);
    FaucetFeedbackStore.appendForRound(key, oldRound, '迟到的旧轮', busy: false);
    FaucetFeedbackStore.appendForRound(key, newRound, '新轮', busy: true);

    final record = FaucetFeedbackStore.get(key)!;
    expect(record.lines.map((l) => l.text).toList(), ['新轮']);
    expect(record.round, newRound);
  });
}

// 进度/领水反馈的 store 键（2026-12-14 评审）：必须按「账户|币种|具体地址」
// 隔离——BTC SegWit/Legacy 是两套 UTXO，TON V5/V4 是两个合约账户；否则
// 在 SegWit 下领的水会同时出现在 Legacy 标签下。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/send_progress_store.dart';

void main() {
  test('没有具体地址时按账户|币种（EVM 共用同一地址）', () {
    expect(buildProgressKey('acc-1', 'sepolia'), 'acc-1|sepolia');
    expect(buildProgressKey('acc-1', 'sepolia', ''), 'acc-1|sepolia');
  });

  test('BTC SegWit 与 Legacy 的反馈互不串', () {
    final segwit = buildProgressKey('acc-1', 'bitcoin-testnet', 'tb1qsegwit');
    final legacy = buildProgressKey('acc-1', 'bitcoin-testnet', 'mlegacy');
    expect(segwit, isNot(legacy));
    expect(segwit, contains('tb1qsegwit'));
    expect(legacy, contains('mlegacy'));
  });

  test('TON V5 与 V4 的反馈互不串', () {
    final v5 = buildProgressKey('acc-1', 'ton-testnet', 'kQ_v5');
    final v4 = buildProgressKey('acc-1', 'ton-testnet', 'kQ_v4');
    expect(v5, isNot(v4));
  });

  test('不同钱包即使同币种同地址也不串', () {
    expect(
      buildProgressKey('acc-1', 'bitcoin-testnet', 'tb1qsame'),
      isNot(buildProgressKey('acc-2', 'bitcoin-testnet', 'tb1qsame')),
    );
  });

  // busy 失效兜底（2026-12-14 评审）：广播 future 挂死时 busy 会留在 store
  // 里，重开弹层若不判失效，发送钮会永久禁用、只能重启进程。
  group('busy 超时按失效处理', () {
    test('刚发起的 busy 仍有效', () {
      expect(
        isStaleBusy(SendProgress(busy: true, failed: false, round: DateTime.now())),
        isFalse,
      );
    });

    test('超过阈值即失效', () {
      final round =
          DateTime.now().subtract(staleBusyAfter + const Duration(seconds: 1));
      expect(
        isStaleBusy(SendProgress(busy: true, failed: false, round: round)),
        isTrue,
      );
    });

    test('无条目/已终结的条目都不算失效', () {
      expect(isStaleBusy(null), isFalse);
      expect(isStaleBusy(const SendProgress(busy: false, failed: true)), isFalse);
    });
  });

  test('逐行失败标记：只有报告失败的那条带 failed=true', () {
    const key = 'acc-lines|ethereum';
    final round = DateTime.now();
    SendProgressStore.startRound(key, round);
    SendProgressStore.appendForRound(
      key,
      round,
      busy: true,
      failed: false,
      line: '准备中',
    );
    SendProgressStore.appendForRound(
      key,
      round,
      busy: false,
      failed: false,
      line: '已广播',
    );
    SendProgressStore.appendForRound(
      key,
      round,
      busy: false,
      failed: true,
      line: '链上执行失败',
    );
    final lines = SendProgressStore.get(key)!.lines;
    // 新行加在开头；只有失败那条染色，其余保持正常
    expect(lines.map((l) => l.text).toList(), ['链上执行失败', '已广播', '准备中']);
    expect(lines[0].failed, isTrue);
    expect(lines[1].failed, isFalse);
    expect(lines[2].failed, isFalse);
  });
}

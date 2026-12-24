// TON V5/V4 切换时领水反馈按地址隔离：V5 的反馈切到 V4 不显示，切回 V5
// 必须还在（2026-12-14 老板实测的回归）。
// 2026-12-19 起标题下不再渲染领水反馈；2026-12-23 改为在收款 tab 底部、
// 地址下面显示（与转账进度行同款）。本测试验证存储层的按地址隔离——这正是
// 当初 UI 回归的根源保障。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/faucet_feedback_store.dart';
import 'package:dawn_wallet/wallet/send_progress_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _message = 'V5-领水已入队';

void main() {
  test('V5 领水反馈：V4 键取不到，V5 键保留', () {
    final ton = deriveTonAddress(_mnemonic);
    final v5Key = buildProgressKey('acc-1', 'ton-testnet', ton.v5.testnetAddress);
    final v4Key = buildProgressKey('acc-1', 'ton-testnet', ton.v4.testnetAddress);
    final round = DateTime.now();
    FaucetFeedbackStore.putForRound(
      v5Key,
      round,
      FaucetFeedback(
        busy: false,
        message: _message,
        failed: false,
        at: round,
        round: round,
      ),
    );
    addTearDown(() => FaucetFeedbackStore.clearForTest(v5Key));

    // V5 键有反馈，V4 键没有——按地址隔离
    expect(FaucetFeedbackStore.get(v5Key)?.message, _message,
        reason: 'V5 打开就该有反馈');
    expect(FaucetFeedbackStore.get(v4Key)?.message, isNull,
        reason: 'V4 不该显示 V5 的反馈');

    // 「切回 V5」：同一键再取，反馈必须还在（不被 V4 的空覆盖）
    expect(FaucetFeedbackStore.get(v5Key)?.message, _message,
        reason: '切回 V5 反馈不该丢');
  });
}

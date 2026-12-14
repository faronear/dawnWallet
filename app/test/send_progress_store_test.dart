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
}

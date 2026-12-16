// EVM 手续费模型：gasPrice 兜底三档（慢/标准 = 节点价，快 1.25x）；
// 有 feeHistory 时走 baseFee + p10/p50/p90 小费。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/evm_fee.dart';
import 'package:dawn_wallet/wallet/fee_tier.dart';

void main() {
  test('fromGasPrice 派生三档并保证下限', () {
    final rates = EvmFeeRates.fromGasPrice(BigInt.from(20) * evmWeiPerGwei);
    expect(evmWeiToGwei(rates.slowWei), 20);
    expect(evmWeiToGwei(rates.normalWei), 20);
    expect(evmWeiToGwei(rates.fastWei), 25);
    expect(rates.rateFor(FeeTier.slow), rates.slowWei);
    expect(rates.rateFor(FeeTier.normal), rates.normalWei);
    expect(rates.rateFor(FeeTier.fast), rates.fastWei);
  });

  test('极小/零 gasPrice 回退到 1 gwei 标准且各档非零', () {
    final zero = EvmFeeRates.fromGasPrice(BigInt.zero);
    expect(zero.normalWei, evmWeiPerGwei);
    expect(zero.slowWei, greaterThan(BigInt.zero));
    expect(zero.fastWei, greaterThan(zero.normalWei));
    expect(EvmFeeRates.fallback().normalWei, evmWeiPerGwei);
  });

  test('fromFeeHistory：baseFee + 小费 p10/p50/p90 派生三档', () {
    final history = <String, dynamic>{
      'baseFeePerGas': [
        evmGweiToWei(0.04),
        evmGweiToWei(0.05), // 最后一项 = 下一块 base fee
      ],
      'reward': [
        [
          evmGweiToWei(0.01),
          evmGweiToWei(0.05),
          evmGweiToWei(0.2),
        ],
      ],
    };
    final rates = EvmFeeRates.fromFeeHistory(history);
    expect(rates.baseFeeWei, evmGweiToWei(0.05));
    expect(evmWeiToGwei(rates.slowWei), closeTo(0.06, 1e-9));
    expect(evmWeiToGwei(rates.normalWei), closeTo(0.1, 1e-9));
    expect(evmWeiToGwei(rates.fastWei), closeTo(0.25, 1e-9));
    // 轴起点 = baseFee + 0.01 gwei，不会低于协议底价
    expect(evmAxisMinGwei(rates), closeTo(0.06, 1e-9));
  });

  test('feeHistory 缺小费时每档至少 baseFee + 0.01 gwei', () {
    final rates = EvmFeeRates.fromFeeHistory(<String, dynamic>{
      'baseFeePerGas': [evmGweiToWei(0.05)],
    });
    expect(evmWeiToGwei(rates.slowWei), closeTo(0.06, 1e-9));
    expect(evmWeiToGwei(rates.fastWei), closeTo(0.06, 1e-9));
  });

  test('feeHistory 的 baseFee 是字符串时也能解析（不再硬转抛异常）', () {
    final rates = EvmFeeRates.fromFeeHistory(<String, dynamic>{
      'baseFeePerGas': ['50000000'], // 0.05 gwei，节点可能给字符串
      'reward': [
        ['10000000', '50000000', '200000000'],
      ],
    });
    expect(rates.baseFeeWei, evmGweiToWei(0.05));
    expect(evmWeiToGwei(rates.normalWei), closeTo(0.1, 1e-9));
  });

  test('gwei/wei 换算', () {
    expect(evmGweiToWei(12.5), BigInt.from(12500000000));
    expect(evmWeiToGwei(BigInt.from(12500000000)), 12.5);
  });
}

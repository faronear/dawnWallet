// EVM 手续费模型：节点 gasPrice → 三档（慢 0.9x / 标准 1x / 快 1.25x）。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/evm_fee.dart';
import 'package:dawn_wallet/wallet/fee_tier.dart';

void main() {
  test('fromGasPrice 派生三档并保证下限', () {
    final rates = EvmFeeRates.fromGasPrice(BigInt.from(20) * evmWeiPerGwei);
    expect(evmWeiToGwei(rates.slowWei), 18);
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

  test('gwei/wei 换算', () {
    expect(evmGweiToWei(12.5), BigInt.from(12500000000));
    expect(evmWeiToGwei(BigInt.from(12500000000)), 12.5);
  });
}

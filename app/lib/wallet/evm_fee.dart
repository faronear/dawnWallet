/// EVM 系列（ethereum / sepolia / polygon / polygon-amoy）手续费估算（2026-12-15）。
///
/// 参照 BTC 的三档 + 自定义费率轴：以节点 eth_gasPrice 作为「标准」档，
/// 慢 = 0.9x、快 = 1.25x（不接第三方 gas oracle，全链/测试网通用，无需 key）。
/// 内部统一用 wei（BigInt），UI 层按 gwei 展示。
library;

import 'fee_tier.dart';
import 'rpc_client.dart';

/// 1 gwei = 10^9 wei。
final BigInt evmWeiPerGwei = BigInt.from(1000000000);

/// EVM 原生币转账的固定 gas 数（标准 21000）。
const int kEvmNativeTransferGasUnits = 21000;

/// ERC-20 transfer 的 gas 数估算（常见 51k–65k，取 65000 作保守估算；
/// 实际发送时 web3dart 会按节点 estimateGas 结果设置 maxGas）。
const int kEvmTokenTransferGasUnitsEstimate = 65000;

/// 三档 EVM gas price（wei）。语义与 BTC 三档一致：慢/标准/快。
class EvmFeeRates {
  const EvmFeeRates({
    required this.slowWei,
    required this.normalWei,
    required this.fastWei,
  });

  final BigInt slowWei;
  final BigInt normalWei;
  final BigInt fastWei;

  BigInt rateFor(FeeTier tier) => switch (tier) {
        FeeTier.slow => slowWei,
        FeeTier.normal => normalWei,
        FeeTier.fast => fastWei,
        FeeTier.custom => normalWei,
      };

  /// 由节点当前 gas price 派生三档：标准 = 节点价，慢 = 0.9x，快 = 1.25x。
  factory EvmFeeRates.fromGasPrice(BigInt gasPriceWei) {
    final normal = gasPriceWei > BigInt.zero ? gasPriceWei : evmWeiPerGwei;
    final slow = normal * BigInt.from(9) ~/ BigInt.from(10);
    final fast = normal * BigInt.from(125) ~/ BigInt.from(100);
    return EvmFeeRates(
      slowWei: slow > BigInt.zero ? slow : BigInt.one,
      normalWei: normal,
      fastWei: fast > normal ? fast : normal + BigInt.one,
    );
  }

  /// 取不到节点行情时的兜底（主网/测试网通用：1 gwei 标准）。
  factory EvmFeeRates.fallback() => EvmFeeRates.fromGasPrice(evmWeiPerGwei);
}

/// 从节点拉一次当前 gas price 并派生三档；失败返回 null，由调用方降级。
Future<EvmFeeRates?> fetchEvmFeeRates(EthRpcClient client) async {
  try {
    final gasPrice = await client.getGasPrice();
    return EvmFeeRates.fromGasPrice(gasPrice.getInWei);
  } catch (_) {
    return null;
  }
}

double evmWeiToGwei(BigInt wei) => wei.toDouble() / 1e9;

BigInt evmGweiToWei(double gwei) =>
    BigInt.from((gwei * 1e9).round());

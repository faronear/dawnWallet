/// EVM 系列（ethereum / sepolia / polygon / polygon-amoy）手续费估算（2026-12-15）。
///
/// 参照 BTC 的三档 + 自定义费率轴（2026-12-16 改造）：三档来自节点的
/// eth_feeHistory —— 下一块 baseFeePerGas + 小费 p10/p50/p90；取不到时
/// 退回 eth_gasPrice 的 0.9x/1x/1.25x 老口径。base fee 是协议动态下限，
/// 交易有效 gas price 必须 >= 它，否则永远进不了块。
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
    this.baseFeeWei,
  });

  final BigInt slowWei;
  final BigInt normalWei;
  final BigInt fastWei;

  /// 下一块的 base fee（eth_feeHistory 给出）；null = 老 gasPrice 回退，
  /// 此时轴下界按慢档比例估算。
  final BigInt? baseFeeWei;

  BigInt rateFor(FeeTier tier) => switch (tier) {
        FeeTier.slow => slowWei,
        FeeTier.normal => normalWei,
        FeeTier.fast => fastWei,
        FeeTier.custom => normalWei,
      };

  /// 由节点当前 gas price 派生三档：标准 = 节点价，快 = 1.25x；慢档不再
  /// 打 0.9 折——拿不到 feeHistory 时没有 baseFee 信息，低于节点建议价
  /// 可能直接卡在 mempool 永不确认（审查 P3，老板 2026-12-16）。
  factory EvmFeeRates.fromGasPrice(BigInt gasPriceWei) {
    final normal = gasPriceWei > BigInt.zero ? gasPriceWei : evmWeiPerGwei;
    final slow = normal;
    final fast = normal * BigInt.from(125) ~/ BigInt.from(100);
    return EvmFeeRates(
      slowWei: slow > BigInt.zero ? slow : BigInt.one,
      normalWei: normal,
      fastWei: fast > normal ? fast : normal + BigInt.one,
    );
  }

  /// 由 eth_feeHistory 派生三档：下一块 baseFee + 小费 p10/p50/p90。
  /// 小费至少 0.01 gwei（与 UI 量化步长一致），并保证慢 <= 标准 <= 快。
  factory EvmFeeRates.fromFeeHistory(Map<String, dynamic> history) {
    final baseFees = history['baseFeePerGas'] as List?;
    if (baseFees == null || baseFees.isEmpty) {
      throw const FormatException('feeHistory missing baseFeePerGas');
    }
    // 与下面 reward 的解析口径一致：web3dart 多数返回 BigInt，但部分节点
    // 给十进制/0x 字符串，硬转 as BigInt 会抛异常并静默降级到 gasPrice 路径
    final rawBaseFee = baseFees.last;
    final baseFee = rawBaseFee is BigInt
        ? rawBaseFee
        : BigInt.parse(rawBaseFee.toString());
    final rewards = history['reward'] as List?;
    final minTip = evmWeiPerGwei ~/ BigInt.from(100); // 0.01 gwei
    BigInt tipAt(int column) {
      if (rewards == null || rewards.isEmpty) return minTip;
      final row = rewards.last as List;
      if (column >= row.length) return minTip;
      final value = row[column];
      final tip = value is BigInt ? value : BigInt.parse(value.toString());
      return tip < minTip ? minTip : tip;
    }

    var slow = baseFee + tipAt(0);
    var normal = baseFee + tipAt(1);
    var fast = baseFee + tipAt(2);
    if (normal < slow) normal = slow;
    if (fast < normal) fast = normal;
    return EvmFeeRates(
      slowWei: slow,
      normalWei: normal,
      fastWei: fast,
      baseFeeWei: baseFee,
    );
  }

  /// 取不到节点行情时的兜底（主网/测试网通用：1 gwei 标准）。
  factory EvmFeeRates.fallback() => EvmFeeRates.fromGasPrice(evmWeiPerGwei);
}

/// 一次成功的 EVM 行情及其来源（含 RPC 方法与已掩 key 的 URL）。
typedef EvmFeeQuote = ({EvmFeeRates rates, String source});

/// 优先 eth_feeHistory（baseFee + p10/p50/p90 小费），失败退 eth_gasPrice；
/// 两者都失败返回 null，由调用方用兜底档。
Future<EvmFeeQuote?> fetchEvmFeeRates(EthRpcClient client) async {
  try {
    final history = await client.getFeeHistory();
    return (
      rates: EvmFeeRates.fromFeeHistory(history),
      // 费率轴下只标 RPC 方法名「eth_feeHistory」，不再带 (p10/p50/p90)
      // 后缀（老板 2026-12-19：分位说明对费率轴展示多余）
      source: '${client.currentUrlMasked}:eth_feeHistory',
    );
  } catch (_) {
    try {
      final gasPrice = await client.getGasPrice();
      return (
        rates: EvmFeeRates.fromGasPrice(gasPrice.getInWei),
        source: '${client.currentUrlMasked} · eth_gasPrice',
      );
    } catch (_) {
      return null;
    }
  }
}

/// EVM 费率轴下界（gwei）：有 base fee 时 = baseFee + 0.01 gwei，保证
/// 最小的自定义档也不会低于协议底价；老 gasPrice 回退时按慢档 0.9 倍估。
double evmAxisMinGwei(EvmFeeRates rates) {
  final base = rates.baseFeeWei;
  if (base != null) {
    return evmWeiToGwei(base + evmWeiPerGwei ~/ BigInt.from(100));
  }
  final estimate = evmWeiToGwei(rates.slowWei) * 0.9;
  return estimate < 0.01 ? 0.01 : estimate;
}

double evmWeiToGwei(BigInt wei) => wei.toDouble() / 1e9;

BigInt evmGweiToWei(double gwei) =>
    BigInt.from((gwei * 1e9).round());

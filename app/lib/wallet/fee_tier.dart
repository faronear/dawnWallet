/// 转账手续费档位（通用，2026-12-13 老板：先搭框架，BTC 先用，其他币种
/// 将来可直接复用）。
///
/// 三档语义跨链一致：慢 = 省钱但等得久，标准 = 默认，快 = 多付点尽快上链。
/// 各链的具体映射：
/// - BTC：mempool.space 的 hourFee / halfHourFee / fastestFee（sat/vB）
/// - EVM：gas price 的低/中/高三档（将来接）
/// - TON：目前固定费率，接档位时同样套这三档
///
/// 另有 [FeeTier.custom]（2026-12-15）：用户在 BTC 费率轴上拖出来的自定义
/// 费率，不走行情快照——费率由调用方单独传（sendBtcTransfer 的
/// customFeeRate），档位选择器走不到这一档。
library;

enum FeeTier { slow, normal, fast, custom }

/// 某一档的展示信息。[label] 由 UI 层给（本地化后的档位名），[detail] 是
/// 右侧的量化提示（"12 sat/vB"、"≈0.02 TON"），费率还没取到时为 null。
class FeeTierOption {
  const FeeTierOption({
    required this.tier,
    required this.label,
    this.detail,
  });

  final FeeTier tier;
  final String label;
  final String? detail;
}

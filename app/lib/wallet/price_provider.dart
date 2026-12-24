/// 币价归一层（老板 2026-12-22 立）：业务代码只认本文件的 [CoinPrice] /
/// [PriceProvider]，不认识任何外部供应商的字段或 URL。换数据源 = 新写一个
/// [PriceProvider] 实现 + 改 price_service.dart 的 defaultPriceProvider() 一处，
/// 业务代码一行不动。
library;

import 'wallet_coin_store.dart' show WalletCoin;

/// 归一化币价（所有供应商对外只吐这一种结构）。
class CoinPrice {
  const CoinPrice({
    required this.coinKey,
    required this.symbol,
    required this.usd,
    required this.updatedAt,
    required this.source,
  });

  /// 对应 WalletCoin.key（`chain` 或 `chain:合约地址`），业务据此回填。
  final String coinKey;

  /// 显示符号（ETH/BTC/…），来自供应商，可能与本地符号不同（如 GRAM↔TON）。
  final String symbol;

  /// 美元现价。
  final double usd;

  /// 行情时间（UTC）。
  final DateTime updatedAt;

  /// 数据来源名（如 CoinMarketCap），供 UI 标注。
  final String source;
}

/// 取价失败：key 未配置 / HTTP 非 200 / 业务 error_code 非零 / 解析失败。
/// 调用方据此保留旧值，不把失败说成成功（沿用手续费行情的失败口径）。
class PriceFetchException implements Exception {
  const PriceFetchException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'PriceFetchException(statusCode: $statusCode): $message';
}

/// 币价供应商接口：换源只需另写一个实现，取价方不感知。
abstract class PriceProvider {
  const PriceProvider();

  /// 来源名（用于 UI 标注）。
  String get sourceName;

  /// 该币是否有本供应商的报价映射；无映射的币 UI 不渲染 USD 估值行
  /// （老板 2026-12-24：不显示价格也不显示占位破折号）。
  bool supports(WalletCoin coin);

  /// 批量取价，返回 `coinKey → CoinPrice`。
  ///
  /// - 未映射 / 供应商未返回的币不在结果里，调用方据此保留旧值。
  /// - 失败抛 [PriceFetchException]，不静默返回假数据。
  Future<Map<String, CoinPrice>> fetchPrices(List<WalletCoin> coins);
}

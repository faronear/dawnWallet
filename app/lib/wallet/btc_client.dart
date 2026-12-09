/// 比特币余额查询客户端（2026-12-06）。
///
/// 职责：按地址查 confirmed 余额（satoshi）。只做只读查询——转账/签名
/// 不在这里（首版范围：地址派生 + 余额 + 收款，老板 2026-12-06 定）。
///
/// 端点：blockstream.info 主、mempool.space 备（顺序即优先级）。两个都是
/// 公共匿名 API；mempool.space 在部分代理环境（fake-ip 分流）连不上，故
/// blockstream 打头。任一失败抛异常由调用方兜底显示 '--'。
///
/// 余额语义：confirmed 余额 = chain_stats.funded_txo_sum - spent_txo_sum
/// （mempool 未确认不计——首版不显示 pending，简单可靠）。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

/// BTC 公共 API 端点（顺序即优先级）。
const List<String> btcApiBases = [
  'https://blockstream.info/api',
  'https://mempool.space/api',
];

/// 1 BTC = 10^8 satoshi。
const int btcSatoshiPerUnit = 100000000;

/// 查一个 BTC 地址的 confirmed 余额（satoshi）。
///
/// legacy（`1...`）与 native SegWit（`bc1...`）地址同一 API 通吃。
/// 两种端点都失败抛最后一个异常。
Future<int> fetchBtcBalanceSats(
  String address, {
  http.Client? client,
  List<String> bases = btcApiBases,
}) async {
  final http.Client c = client ?? http.Client();
  Object? lastError;
  for (final base in bases) {
    try {
      final res = await c.get(Uri.parse('$base/address/$address'));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final chain = json['chain_stats'] as Map<String, dynamic>? ?? {};
      final funded = (chain['funded_txo_sum'] as num?)?.toInt() ?? 0;
      final spent = (chain['spent_txo_sum'] as num?)?.toInt() ?? 0;
      return funded - spent;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw Exception('BTC 余额查询失败: $lastError');
}

/// satoshi → BTC 显示串（截断 8 位小数，不四舍五入——钱包惯例），
/// 小数末尾的 0 省略不显示（老板 2026-12-09：与 toEtherString 同策略，
/// 整数则不带小数点）。
String satoshiToBtcString(int sats, {int fractionDigits = 8}) {
  final whole = sats ~/ btcSatoshiPerUnit;
  // 全程 BigInt 运算（int 与 BigInt 不能直接混算）
  final frac = (BigInt.from(sats % btcSatoshiPerUnit) *
          BigInt.from(10).pow(fractionDigits)) ~/
      BigInt.from(btcSatoshiPerUnit);
  var fracStr = frac.toString().padLeft(fractionDigits, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
  return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
}

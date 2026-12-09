/// TON 余额查询客户端（2026-12-06）。
///
/// 职责：按地址查 balance（nanoton，TON 最小单位）。只做只读查询——转账
/// 不在这里（首版范围同 BTC 先例：地址派生 + 余额 + 收款）。
///
/// 端点：toncenter v2（主网 toncenter.com / 测试网 testnet.toncenter.com，
/// 2026-12-06 实测免 key 可用，返回 raw.fullAccountState.balance 字符串
/// 单位 nanoton）。toncenter 限流较严（无 key 约 1 次/秒）——资产页单账户
/// 单次查询频率够用；连续刷新失败显示 '--' 即可。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

/// TON 公共 API 端点（顺序即优先级；主网/测试网各自独立）。
const List<String> tonMainnetApis = [
  'https://toncenter.com/api/v2',
];

const List<String> tonTestnetApis = [
  'https://testnet.toncenter.com/api/v2',
];

/// 1 TON = 10^9 nanoton。
const int tonNanotonPerUnit = 1000000000;

/// 查一个 TON 地址的余额（nanoton）。[testnet] 选测试网端点。
///
/// toncenter v2 `getAddressInformation` 返回 `{ok, result: {balance: "<nanoton>"}}`；
/// 未上链地址（从未收款）返回 ok:true + balance "0"（不会 404）。
Future<int> fetchTonBalanceNanoton(
  String address, {
  bool testnet = false,
  http.Client? client,
}) async {
  final http.Client c = client ?? http.Client();
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final res = await c.get(Uri.parse('$base/getAddressInformation?address=$address'));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final result = json['result'] as Map<String, dynamic>;
      return int.parse(result['balance'] as String);
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw Exception('TON 余额查询失败: $lastError');
}

/// nanoton → TON 显示串（截断 9 位小数，不四舍五入——钱包惯例），
/// 小数末尾的 0 省略不显示（老板 2026-12-09：与 toEtherString 同策略，
/// 整数则不带小数点）。
String nanotonToTonString(int nanoton, {int fractionDigits = 9}) {
  final whole = nanoton ~/ tonNanotonPerUnit;
  // 全程 BigInt 运算（int 与 BigInt 不能直接混算）
  final frac = (BigInt.from(nanoton % tonNanotonPerUnit) *
          BigInt.from(10).pow(fractionDigits)) ~/
      BigInt.from(tonNanotonPerUnit);
  var fracStr = frac.toString().padLeft(fractionDigits, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
  return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
}

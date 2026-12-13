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

/// 广播签名后的外部消息 BOC（base64）到 toncenter v2 `sendBoc`。
/// 返回 true 表示端点接受；链上执行结果（交易哈希/失败原因）需另行查账
/// ——toncenter v2 sendBoc 只回 `{@type: sendBocResult}` 不带哈希。
Future<bool> sendTonBoc(String bocBase64, {bool testnet = false}) async {
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final res = await http.post(
        Uri.parse('$base/sendBoc'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'boc': bocBase64}),
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      return true;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw Exception('TON 广播失败: $lastError');
}

/// 查钱包合约当前 seqno（toncenter v2 runGetMethod "seqno"）。
/// 未部署地址（无 code）返回 0——首笔交易带 StateInit 部署钱包。
Future<int> fetchTonSeqno(String address, {bool testnet = false}) async {
  // 用顶层 http.post（每次自动关连接）——原先自建 http.Client 从不 close，
  // 每次转账查 seqno 泄漏一个客户端（老板 2026-12-12 审查发现）。
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final res = await http.post(
        Uri.parse('$base/runGetMethod'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'address': address,
          'method': 'seqno',
          'stack': [],
        }),
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final result = json['result'] as Map<String, dynamic>;
      // 未部署合约：exit_code -1 或 stack 空
      if (result['exit_code'] != 0) return 0;
      final stack = (result['stack'] as List).cast<List>();
      if (stack.isEmpty) return 0;
      // seqno 是 uint257：['num', '0x...']
      final cell = (stack.first.last as String?) ?? '0x0';
      return BigInt.parse(cell.startsWith('0x') ? cell.substring(2) : cell,
              radix: 16)
          .toInt();
    } catch (e) {
      lastError = e;
    }
  }
  throw Exception('TON seqno 查询失败: $lastError');
}

/// 查地址最近一笔入账交易的哈希（toncenter v2 getTransactions，limit=1）。
/// 广播后轮询本方法：external message 不回 tx hash，入链后才能在这里查到
/// （老板 2026-12-13 转账后跟踪）。地址无任何交易（未部署首笔还在路上）
/// 返回 null。
Future<String?> fetchTonLastTxHash(String address, {bool testnet = false}) async {
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final res = await http.post(
        Uri.parse('$base/getTransactions'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'address': address,
          'limit': 1,
          'archival': false,
        }),
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final txs = json['result'] as List? ?? const [];
      if (txs.isEmpty) return null;
      final tx = txs.first as Map<String, dynamic>;
      // hash 是 base64（tx 的 root cell hash），转 hex 便于对 UI 展示
      final hashB64 = tx['hash'] as String? ?? '';
      if (hashB64.isEmpty) return null;
      return hashB64;
    } catch (e) {
      lastError = e;
    }
  }
  throw Exception('TON 交易查询失败: $lastError');
}

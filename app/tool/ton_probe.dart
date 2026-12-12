/// 探测脚本（dart 直接跑，非 flutter test）：取测试助记词，查同一公钥的
/// V4R2 / V5R1 地址在 TON 测试网的链上状态（code 是否部署、余额），
/// 为签名版本策略提供事实依据。
library;
///
/// 运行：dart run tool/ton_probe.dart
import 'dart:convert';
import 'dart:io';

import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:http/http.dart' as http;

const mnemonic =
    'audit magnet zone proud olive crash solar number small classic broom spend';

const testnetBase = 'https://testnet.toncenter.com/api/v2';

Future<void> main() async {
  final w = deriveTonAddress(mnemonic, index: 0);
  final candidates = <String, String>{
    'V5R1 testnet (UQ)': w.v5.testnetAddress,
    'V5R1 testnet raw': w.v5.testnetRawAddress,
    'V4R2 testnet (UQ)': w.v4.testnetAddress,
    'V4R2 testnet raw': w.v4.testnetRawAddress,
  };
  for (final e in candidates.entries) {
    final info = await _addressInfo(e.value);
    final r = info['result'];
    stdout.writeln('${e.key.padRight(20)} ${e.value}');
    if (r is Map<String, dynamic>) {
      final code = (r['code'] as String?) ?? '';
      stdout.writeln('  status=${r['status']} state=${r['state']} '
          'balance=${r['balance']} '
          'codeLen=${code.isEmpty ? 0 : (code.length / 2).round()}B');
    } else {
      // 非 Map（错误串等）：原样打印
      stdout.writeln('  raw=$r');
    }
  }
}

Future<Map<String, dynamic>> _addressInfo(String address) async {
  final resp = await http.post(
    Uri.parse('$testnetBase/getAddressInformation'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'address': address}),
  );
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

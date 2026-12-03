// wei ↔ ether 换算与 RPC 参数构造的单测（2026-12-03）。不碰网络。
import 'package:flutter_test/flutter_test.dart';

import 'package:einz/wallet/rpc_client.dart';

void main() {
  group('wei ↔ ether 换算', () {
    test('1 ether = 10^18 wei', () {
      final wei = BigInt.from(10).pow(18);
      expect(wei.toEtherString(), equals('1.000000'));
    });

    test('带小数的 ether → wei → 还原', () {
      final wei = WeiFormatting.fromEtherString('0.001');
      expect(wei, equals(BigInt.from(10).pow(15)));
      expect(wei.toEtherString(), equals('0.001000'));
    });

    test('无整数位的金额', () {
      final wei = WeiFormatting.fromEtherString('.5');
      expect(wei, equals(BigInt.from(5) * BigInt.from(10).pow(17)));
      expect(wei.toEtherString(), equals('0.500000'));
    });

    test('超出 18 位小数拒绝', () {
      expect(
        () => WeiFormatting.fromEtherString('0.1234567890123456789'),
        throwsFormatException,
      );
    });

    test('空串拒绝', () {
      expect(() => WeiFormatting.fromEtherString(''), throwsFormatException);
    });

    test('截断展示不四舍五入', () {
      // 1.234567890123456789 ether → 6 位展示 = 1.234567（截断）
      final wei = BigInt.parse('1234567890123456789');
      expect(wei.toEtherString(), equals('1.234567'));
    });
  });
}

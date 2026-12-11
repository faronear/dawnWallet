import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/btc_client.dart';

void main() {
  group('satoshiToBtcString', () {
    test('整数与小数换算（截断 8 位，不四舍五入）', () {
      expect(satoshiToBtcString(0), '0');
      expect(satoshiToBtcString(1), '0.00000001');
      expect(satoshiToBtcString(100000000), '1');
      expect(satoshiToBtcString(150000000), '1.5');
      expect(satoshiToBtcString(123456789), '1.23456789');
      // 截断不四舍五入：0.999999999 satoshi 段仍是 0
      expect(satoshiToBtcString(99999999), '0.99999999');
    });
  });
}

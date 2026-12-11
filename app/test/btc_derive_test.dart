import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

void main() {
  test('BTC 派生：格式与稳定性', () {
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    final w = deriveBtcAddress(mnemonic, index: 0);
    expect(w.legacyAddress, startsWith('1'));
    expect(w.segwitAddress, startsWith('bc1'));
    final w2 = deriveBtcAddress(mnemonic, index: 0);
    expect(w.legacyAddress, w2.legacyAddress);
    expect(w.segwitAddress, w2.segwitAddress);
    final w1 = deriveBtcAddress(mnemonic, index: 1);
    expect(w1.legacyAddress, isNot(w.legacyAddress));
    expect(w1.segwitAddress, isNot(w.segwitAddress));
  });
}

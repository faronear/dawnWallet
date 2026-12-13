import 'package:bitcoin_base/bitcoin_base.dart';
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

  test('BTC 测试网地址：独立编码（0x6f / tb），与主网不可互换', () {
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    final w = deriveBtcAddress(mnemonic, index: 0);
    // 与主网 1LqBGSKu... 同一把公钥（BIP44 m/44'/0'/0'/0/0）。这两个测试网
    // 向量 2026-12-13 经 blockstream testnet 端点校验为合法地址；把主网
    // bc1.../1... 拿去查同一端点会 400 —— 这正是「测试网币种用主网地址」
    // 那个 P0 的回归防线。
    expect(w.testnetLegacyAddress, 'n1M8ZVQtL7QoFvGMg24D6b2ojWvFXCGpoS');
    expect(
      w.testnetSegwitAddress,
      'tb1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva2lsqjug',
    );
    expect(w.testnetLegacyAddress, isNot(w.legacyAddress));
    expect(w.testnetSegwitAddress, isNot(w.segwitAddress));
    expect(w.testnetLegacyAddress, startsWith('n'));
    expect(w.testnetSegwitAddress, startsWith('tb1'));
  });

  test('导出的私钥与派生地址是同一把（路径只写一处）', () {
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    final wallet = deriveBtcAddress(mnemonic, index: 0);
    final privateKeyHex = deriveBtcPrivateKeyHex(mnemonic, index: 0);
    final publicKey = ECPrivate.fromHex(privateKeyHex).getPublic();
    // 用这把私钥的公钥重新编码地址，必须与 deriveBtcAddress 的结果一致；
    // 派生路径写两遍时最容易出的就是「地址和签名密钥不是同一把」。
    expect(
      P2wpkhAddress.fromProgram(program: publicKey.toHash160Hex())
          .toAddress(BitcoinNetwork.mainnet),
      wallet.segwitAddress,
    );
    expect(
      publicKey.toAddress().toAddress(BitcoinNetwork.mainnet),
      wallet.legacyAddress,
    );
  });
}

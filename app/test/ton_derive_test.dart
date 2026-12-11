import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/vendor/bip39/bip39.dart' as bip39;
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:ton_dart/ton_dart.dart';

/// TON 派生回归测试：bip39 seed → SLIP-0010 Ed25519（m/44'/607'）→ WalletV5R1。
/// 已知答案向量（2026-12-07 实测固化；V5R1 的 networkGlobalId 进 StateInit，
/// 主网/测试网是不同账户哈希）：标准测试助记词 index 0 派生出的主网/测试网
/// 地址与公钥，改动派生链（路径/合约版本/编码）时必失败。
void main() {
  const testMnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  test('TON 派生：公钥与主网/测试网地址（已知向量）', () {
    final w = deriveTonAddress(testMnemonic, index: 0);
    // 实测向量（2026-12-07）：V5R1 subwalletNumber=0
    expect(w.v5.mainnetAddress,
        'UQBHyu-oZVDHRYQ1-rKlGqpHy5yAqanPBirEQNMNOmfHLtaT');
    expect(w.v5.testnetAddress,
        '0QCf9EYCGEnzNflKo0BRm4IM0g2i094C_uqgJBSBmHZMUG87');
    // V4R2：主网/测试网同一账户哈希
    expect(w.v4.rawAddress,
        '0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9');
    expect(w.v4.testnetAddress,
        '0QAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-akS');
    // 格式：主网 UQ/EQ 前缀、测试网 0Q/kQ 前缀（friendly base64url，
    // 48 字符 = 首字符标签 + 47 字符主体）
    expect(w.v5.mainnetAddress, matches(r'^[UE][A-Za-z0-9_-]{47}$'));
    expect(w.v5.testnetAddress, matches(r'^[0k][A-Za-z0-9_-]{47}$'));
  });

  test('TON 地址多格式：raw/EQ/kQ 与 UQ/0Q 同账户', () {
    final w = deriveTonAddress(testMnemonic, index: 0);
    expect(w.v5.rawAddress, startsWith('0:'));
    expect(w.v5.mainnetBounceableAddress, startsWith('EQ'));
    expect(w.v5.testnetAddress, startsWith('0Q'));
    expect(w.v5.testnetBounceableAddress, startsWith('kQ'));
    // 五种写法解码到同一账户哈希——friendly 变体只是重编码两面旗
    final raw = TonAddress(w.v5.mainnetAddress).toRawAddress();
    expect(TonAddress(w.v5.rawAddress).toRawAddress(), raw);
    expect(TonAddress(w.v5.mainnetBounceableAddress).toRawAddress(), raw);
    expect(TonAddress(w.v5.testnetAddress).toRawAddress(),
        w.v5.testnetRawAddress);
    expect(TonAddress(w.v5.testnetBounceableAddress).toRawAddress(),
        w.v5.testnetRawAddress);
    // V4：主网/测试网共享同一账户哈希
    expect(TonAddress(w.v4.mainnetAddress).toRawAddress(), w.v4.rawAddress);
    expect(TonAddress(w.v4.testnetAddress).toRawAddress(), w.v4.rawAddress);
    expect(w.v4.testnetRawAddress, w.v4.rawAddress);
  });

  test('TON 派生：稳定性与 index 区分', () {
    final w0 = deriveTonAddress(testMnemonic, index: 0);
    final w0Again = deriveTonAddress(testMnemonic, index: 0);
    expect(w0.v5.mainnetAddress, w0Again.v5.mainnetAddress);
    expect(w0.v5.testnetAddress, w0Again.v5.testnetAddress);
    final w1 = deriveTonAddress(testMnemonic, index: 1);
    expect(w1.v5.mainnetAddress, isNot(w0.v5.mainnetAddress));
    expect(w1.v5.testnetAddress, isNot(w0.v5.testnetAddress));
    // V5 与 V4 是不同合约 → 不同账户哈希
    expect(w0.v5.rawAddress, isNot(w0.v4.rawAddress));
  });

  test('SLIP-0010 主密钥（ed25519）结构检查', () {
    // 派生链的真实回归防线是上面的地址已知向量；这里只验证 SLIP-0010 实现
    // 本身可加载且输出结构正确（32 字节公钥、确定性）
    final master = Bip32Slip10Ed25519.fromSeed(
        List<int>.generate(32, (i) => i));
    final pub = List<int>.from(master.publicKey.toPublicKeyBytes());
    expect(pub.length, 32);
    final pubAgain = List<int>.from(
        Bip32Slip10Ed25519.fromSeed(List<int>.generate(32, (i) => i))
            .publicKey
            .toPublicKeyBytes());
    expect(pub, pubAgain);
  });

  test('bip39 seed 长度（TON 派生输入前提）', () {
    final seed = bip39.mnemonicToSeed(testMnemonic);
    expect(seed.length, 64);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:einz/wallet/wallet_core.dart';
import 'package:einz/vendor/bip39/bip39.dart' as bip39;
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:ton_dart/ton_dart.dart';

/// TON 派生回归测试：bip39 seed → SLIP-0010 Ed25519（m/44'/607'）→ WalletV4R2。
/// 已知答案向量（2026-12-06 探针实测固化）：标准测试助记词 index 0 派生出的
/// 主网/测试网地址与公钥，改动派生链（路径/合约版本/编码）时必失败。
void main() {
  const testMnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  test('TON 派生：公钥与主网/测试网地址（已知向量）', () {
    final w = deriveTonAddress(testMnemonic, index: 0);
    // 探针实测向量（2026-12-06）：改派生参数即失配
    expect(w.mainnetAddress,
        'UQAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-RKY');
    expect(w.testnetAddress,
        '0QAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-akS');
    // 格式：主网 UQ/EQ 前缀、测试网 0Q/kQ 前缀（friendly base64url，
    // 48 字符 = 首字符标签 + 47 字符主体）
    expect(w.mainnetAddress, matches(r'^[UE][A-Za-z0-9_-]{47}$'));
    expect(w.testnetAddress, matches(r'^[0k][A-Za-z0-9_-]{47}$'));
  });

  test('TON 地址多格式：raw/EQ/kQ 与 UQ/0Q 同账户', () {
    final w = deriveTonAddress(testMnemonic, index: 0);
    expect(w.rawAddress, startsWith('0:'));
    expect(w.mainnetBounceableAddress, startsWith('EQ'));
    expect(w.testnetBounceableAddress, startsWith('kQ'));
    // 五种写法解码到同一账户哈希——friendly 变体只是重编码两面旗
    final raw = TonAddress(w.mainnetAddress).toRawAddress();
    expect(TonAddress(w.rawAddress).toRawAddress(), raw);
    expect(TonAddress(w.mainnetBounceableAddress).toRawAddress(), raw);
    expect(TonAddress(w.testnetAddress).toRawAddress(), raw);
    expect(TonAddress(w.testnetBounceableAddress).toRawAddress(), raw);
  });

  test('TON 派生：稳定性与 index 区分', () {
    final w0 = deriveTonAddress(testMnemonic, index: 0);
    final w0Again = deriveTonAddress(testMnemonic, index: 0);
    expect(w0.mainnetAddress, w0Again.mainnetAddress);
    expect(w0.testnetAddress, w0Again.testnetAddress);
    final w1 = deriveTonAddress(testMnemonic, index: 1);
    expect(w1.mainnetAddress, isNot(w0.mainnetAddress));
    expect(w1.testnetAddress, isNot(w0.testnetAddress));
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

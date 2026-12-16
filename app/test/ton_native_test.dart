// TON 原生助记词派生回归（2026-12-13 评审 P1）。
//
// 这条路径管真钱，却一直只靠一次手工 spike 验证过：没人拦得住以后有人改坏
// HMAC/PBKDF2 参数或换掉 blockchain_utils。本测试用 package:crypto 手写一份
// PBKDF2-HMAC-SHA512 参考实现（与生产代码里的 QuickCrypto 是两套独立实现），
// 对一份固定的 24 词短语比对种子，再钉住由该种子推出的 V4R2 地址。
//
// 向量：23 个 abandon + clean（同属 BIP39 英文词表，且过了 TON basic seed
// 检查，是合法的 TON 原生助记词）。它不是任何人的真实钱包。
import 'dart:convert';

import 'package:crypto/crypto.dart' show Hmac, sha512;
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/ton_native.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

const String kVectorMnemonic = 'abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon abandon abandon abandon abandon abandon clean';

const String kVectorSeedHex =
    '479fcd812d29c0a2b5787459423f50e08578eb2f77f5009713241a600274a79f';

const String kVectorV4Raw =
    '0:ff5dd59ebce46d61c64132c863d994e141789485f5577f9c4301f319021d0c3b';

/// 参考实现：PBKDF2-HMAC-SHA512（RFC 8018），只用 package:crypto。
List<int> _referencePbkdf2(
  List<int> password,
  List<int> salt,
  int iterations,
  int dkLen,
) {
  final hmac = Hmac(sha512, password);
  final output = <int>[];
  var block = 1;
  while (output.length < dkLen) {
    final blockIndex = [
      (block >> 24) & 0xff,
      (block >> 16) & 0xff,
      (block >> 8) & 0xff,
      block & 0xff,
    ];
    var u = hmac.convert([...salt, ...blockIndex]).bytes;
    final accumulated = List<int>.from(u);
    for (var round = 1; round < iterations; round++) {
      u = hmac.convert(u).bytes;
      for (var i = 0; i < accumulated.length; i++) {
        accumulated[i] ^= u[i];
      }
    }
    output.addAll(accumulated);
    block++;
  }
  return output.sublist(0, dkLen);
}

String _toHex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

/// TON 规范第一步：entropy = HMAC-SHA512(key=助记词短语, message=空密码)；
/// 第二步：seed = PBKDF2-SHA512(entropy, salt='TON default seed', 100000)。
List<int> _referenceTonSeed(String mnemonic) {
  final entropy = Hmac(sha512, utf8.encode(mnemonic))
      .convert(utf8.encode(''))
      .bytes;
  return _referencePbkdf2(
    entropy,
    utf8.encode('TON default seed'),
    100000,
    32,
  );
}

void main() {
  test('生产实现的 seed 与独立参考实现一致（钉住固定向量）', () {
    final seed = deriveTonNativeSeed(kVectorMnemonic);
    expect(_toHex(seed), kVectorSeedHex);
    expect(_toHex(seed), _toHex(_referenceTonSeed(kVectorMnemonic)));
  });

  test('同一 seed 推出 V4R2 地址（主网/测试网同哈希，编码旗不同）', () {
    final wallet = deriveTonAddressFromNativeSeed(deriveTonNativeSeed(kVectorMnemonic));
    expect(wallet.v4.rawAddress, kVectorV4Raw);
    expect(wallet.v4.testnetRawAddress, kVectorV4Raw);
    expect(wallet.v4.testnetBounceableAddress, startsWith('kQ'));
    expect(wallet.v4.testnetAddress, startsWith('0Q'));
    expect(wallet.v4.mainnetAddress, startsWith('UQ'));
  });

  test('24 词是 TON 原生的硬性要求', () {
    final words = kVectorMnemonic.split(' ');
    for (final count in [12, 15, 18, 21, 25]) {
      final phrase = List<String>.generate(count, (i) => words[i % words.length]).join(' ');
      expect(
        isTonNativeMnemonic(phrase),
        isFalse,
        reason: '只有 24 词才是合法 TON 原生助记词',
      );
    }
    expect(isTonNativeMnemonic(kVectorMnemonic), isTrue);
  });

  test('标准 BIP39 助记词不会被认成 TON 原生', () {
    const bip39Mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    expect(isTonNativeMnemonic(bip39Mnemonic), isFalse);
  });

  test('非法助记词派生直接抛错，不静默给个假种子', () {
    expect(
      () => deriveTonNativeSeed('abandon abandon abandon abandon'),
      throwsA(isA<FormatException>()),
    );
  });

  test('多行/大写/多空格的粘贴归一化后仍能识别', () {
    final spaced = kVectorMnemonic.toUpperCase().replaceAll(' ', '  \n ');
    final messy = ['  ', spaced, '\n'].join();
    expect(isTonNativeMnemonic(messy), isTrue);
    expect(_toHex(deriveTonNativeSeed(messy)), kVectorSeedHex);
  });

  test('deriveAllAddresses(tonNative) 只填 TON 地址组，EVM/BTC 留空', () {
    final set = deriveAllAddresses(kVectorMnemonic, tonNative: true);
    expect(set.tonNative, isTrue);
    expect(set.evm, isEmpty);
    expect(set.btcSegwit, isEmpty);
    expect(set.tonRaw, kVectorV4Raw);
    // 老板 2026-12-17：displayAddress 统一成 friendly non-bounceable
    expect(set.displayAddress('ton'), set.tonMainnetFriendly);
    expect(set.displayAddress('ton'), matches(r'^UQ[0-9A-Za-z_-]+$'));
    expect(set.displayAddress('bitcoin'), isNull);
  });
}

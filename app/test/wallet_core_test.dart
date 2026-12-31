// 钱包核心单元测试：BIP39/BIP32/BIP44 官方标准向量（2026-12-03）。
//
// 向量出处：
// - BIP39: https://github.com/trezor/python-mnemonic 的 english.json
//   （128-bit "abandon...about" 与 256-bit 向量，seed 十六进制串逐位核对）
// - BIP44 以太坊: trezor python-mnemonic 同向量 + 惯例（m/44'/60'/0'/0/0），
//   地址对照 metcalf 协议实现（trustwallet/wallet-core 测试集同款）。
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/watch_address.dart'
    show derivedForWatchAddress;

void main() {
  group('BIP39 助记词', () {
    test('normalizeMnemonic：首尾/连续空白折成单空格并转小写', () {
      expect(
        normalizeMnemonic('  Abandon   abandon\nABANDON\tabout  '),
        'abandon abandon abandon about',
      );
    });

    test('validateMnemonic：官方合法向量通过', () {
      expect(
        validateMnemonic(
            'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about'),
        isTrue,
      );
      expect(
        validateMnemonic(
            'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon art'),
        isTrue,
      );
    });

    test('validateMnemonic：校验和错/词表外/空串拒绝', () {
      // 把最后一个 about 换成 abandon → 校验和必然不合法
      expect(
        validateMnemonic(
            'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon'),
        isFalse,
      );
      expect(validateMnemonic('not a real mnemonic phrase here ok'), isFalse);
      expect(validateMnemonic(''), isFalse);
    });

    test('generateMnemonic：12 词（128-bit）且通过校验', () {
      final m = generateMnemonic();
      expect(m.split(' ').length, 12);
      expect(validateMnemonic(m), isTrue);
    });

    test('generateMnemonic：256-bit 出 24 词', () {
      final m = generateMnemonic(entropyBits: 256);
      expect(m.split(' ').length, 24);
      expect(validateMnemonic(m), isTrue);
    });

    test('mnemonicToSeed：BIP39 官方向量（trezor python-mnemonic english.json）', () {
      final seed = mnemonicToSeed(
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
      );
      expect(
        _hex(seed),
        equals(
            '5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc19a5ac40b389cd370d086206dec8aa6c43daea6690f20ad3d8d48b2d2ce9e38e4'),
      );
    });

    test('mnemonicToSeed：passphrase（第 25 词）参与推导', () {
      final withPp = mnemonicToSeed(
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
        passphrase: 'TREZOR',
      );
      final without = mnemonicToSeed(
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
      );
      expect(_hex(withPp), isNot(equals(_hex(without))));
    });
  });

  group('BIP44 以太坊派生', () {
    // BIP39 官方向量对应的 m/44'/60'/0'/0/0 地址（trustwallet/wallet-core 与
    // 多实现交叉一致的公开对照值）。toString() = EIP-55 带 0x。
    test('deriveEthereumAddress：官方向量 index 0', () {
      final address = deriveEthereumAddress(
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
      );
      // 该助记词在 m/44'/60'/0'/0/0 的知名对照地址
      expect(
        address.toLowerCase(),
        equals('0x9858effd232b4033e47d90003d41ec34ecaeda94'),
      );
      expect(address.startsWith('0x'), isTrue); // EIP-55 形式带 0x
    });

    test('deriveEthereumAddress：index 不同 → 地址不同（卡号序号生效）', () {
      final m =
          'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
      final a0 = deriveEthereumAddress(m, index: 0);
      final a1 = deriveEthereumAddress(m, index: 1);
      expect(a0, isNot(equals(a1)));
      expect(a0.startsWith('0x'), isTrue);
      expect(a0.length, equals(42)); // 0x + 40 hex
    });

    test('deriveEthereumCredentials：同助记词推导确定性可复现', () {
      final m =
          'legal winner thank year wave sausage worth useful legal winner thank yellow';
      final w1 = deriveEthereumCredentials(m);
      final w2 = deriveEthereumCredentials(m);
      expect(w1.address.toString(), equals(w2.address.toString()));
      expect(_hex(w1.privateKey.privateKey), equals(_hex(w2.privateKey.privateKey)));
    });

    test('地址缓存：预热后与现算一致，且重复调用命中同一结果', () {
      // 弹层每次打开都要地址；这里验证缓存预热出来的值与真派生一致
      const m =
          'letter advice cage absurd amount doctor acoustic avoid letter advice cage above';
      final set = deriveAllAddresses(m);
      warmAddressCache(set, m);
      expect(deriveEthereumAddressMemo(m), set.evm);
      final btc = deriveBtcAddressMemo(m);
      expect(btc.legacyAddress, set.btcLegacy);
      expect(btc.segwitAddress, set.btcSegwit);
      expect(btc.testnetSegwitAddress, set.btcTestnetSegwit);
      // TON 也预热：两套地址由 8 个 friendly 串重建（不派生），且与现算一致
      final ton = deriveTonAddressMemo(m);
      final fresh = deriveTonAddress(m);
      expect(ton.v5.rawAddress, fresh.v5.rawAddress);
      expect(ton.v4.rawAddress, fresh.v4.rawAddress);
      expect(ton.v5.mainnetBounceableAddress, fresh.v5.mainnetBounceableAddress);
      expect(ton.v4.testnetAddress, fresh.v4.testnetAddress);
      expect(deriveTonAddressMemo(m), same(ton));
    });

    test('导入流程：不同校验和大小写混入仍可恢复（trim + lower）', () {
      final messy =
          '  Abandon abandon ABANDON abandon abandon abandon abandon abandon abandon abandon abandon about  ';
      expect(validateMnemonic(messy), isTrue);
      expect(
        deriveEthereumAddress(messy),
        equals(deriveEthereumAddress(
            'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about')),
      );
    });
  });

  group('cardAddressFor：资产卡片默认地址跟随抽屉选择器', () {
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    late DerivedAddressSet derived;
    late DerivedAddressSet tonNativeDerived;
    setUpAll(() {
      derived = deriveAllAddresses(mnemonic);
      // TON 原生助记词（24 词、末尾 clean）见 ton_native_test.dart 官方向量
      tonNativeDerived = deriveAllAddresses(
        'abandon abandon abandon abandon abandon abandon '
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon '
        'abandon abandon abandon abandon abandon abandon abandon abandon clean',
        tonNative: true,
      );
    });

    test('BTC 按抽屉选择器返回对应格式，默认 SegWit', () {
      expect(cardAddressFor(chain: 'bitcoin', derived: derived), derived.btcSegwit);
      expect(
        cardAddressFor(chain: 'bitcoin', derived: derived, btcAddressType: 1),
        derived.btcLegacy,
      );
      expect(
        cardAddressFor(chain: 'bitcoin', derived: derived, btcAddressType: 2),
        derived.btcP2sh,
      );
      expect(
        cardAddressFor(chain: 'bitcoin', derived: derived, btcAddressType: 3),
        derived.btcTaproot,
      );
      expect(
        cardAddressFor(
            chain: 'bitcoin-testnet', derived: derived, btcAddressType: 1),
        derived.btcTestnetLegacy,
      );
    });

    test('TON 按抽屉版本返回 V5/V4，原生助记词默认 V4', () {
      expect(
        cardAddressFor(chain: 'ton', derived: derived, tonVersion: 0),
        derived.tonV5Mainnet,
      );
      expect(
        cardAddressFor(chain: 'ton', derived: derived, tonVersion: 1),
        derived.tonV4Mainnet,
      );
      expect(
        cardAddressFor(chain: 'ton-testnet', derived: derived, tonVersion: 1),
        derived.tonV4Testnet,
      );
      expect(
        cardAddressFor(chain: 'ton', derived: tonNativeDerived),
        tonNativeDerived.tonV4Mainnet,
      );
    });

    test('EVM 地址不受抽屉影响；未上线链返回 null', () {
      expect(
        cardAddressFor(
          chain: 'ethereum',
          derived: derived,
          btcAddressType: 3,
          tonVersion: 1,
        ),
        derived.evm,
      );
      expect(cardAddressFor(chain: 'unknown', derived: derived), isNull);
      final watch = derivedForWatchAddress(
        (address: '0x${'11' * 20}', chain: 'ethereum', btcType: -1),
      );
      expect(cardAddressFor(chain: 'bitcoin', derived: watch), isNull);
      expect(
        cardAddressFor(chain: 'ethereum', derived: watch, btcAddressType: 3),
        watch.watchAddress,
      );
    });
  });
}

String _hex(List<int> bytes) {
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

// Uint8List 引用保住 import（_hex 未来可能换 typed_data 实现）
// ignore: unused_element
final Uint8List _unused = Uint8List(0);

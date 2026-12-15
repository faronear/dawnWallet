// 私钥导入：识别/归一化/标量校验 +「同一把 key 同时派生 EVM 与 BTC」等价向量。
// 向量私钥 00…01 是公开的测试标量，不对应任何真实资产。
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/private_key.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _keyOneHex =
    '0000000000000000000000000000000000000000000000000000000000000001';

String _bytesToHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('私钥识别与归一化', () {
    test('isRawPrivateKey：0x/大写/空白可识别，64 位以外或非 hex 不认', () {
      expect(isRawPrivateKey(_keyOneHex), isTrue);
      expect(isRawPrivateKey('  0x${_keyOneHex.toUpperCase()}  '), isTrue);
      expect(isRawPrivateKey('  0X${_keyOneHex.toUpperCase()}  '), isTrue);
      expect(isRawPrivateKey(_keyOneHex.substring(1)), isFalse);
      expect(isRawPrivateKey('${_keyOneHex}ff'), isFalse);
      expect(isRawPrivateKey('z' * 64), isFalse);
      expect(isRawPrivateKey('a' * 63), isFalse);
      // 带空格的 hex 不该被自动「修正」
      expect(isRawPrivateKey(_keyOneHex.replaceRange(8, 8, ' ')), isFalse);
      expect(isRawPrivateKey(_mnemonic), isFalse);
    });

    test('normalizePrivateKeyHex：去 0x、转小写、保留 64 位', () {
      expect(normalizePrivateKeyHex('  0x${_keyOneHex.toUpperCase()}  '),
          _keyOneHex);
      expect(normalizePrivateKeyHex('  0X${_keyOneHex.toUpperCase()}  '),
          _keyOneHex);
      expect(normalizePrivateKeyHex(_keyOneHex), _keyOneHex);
    });

    test('isValidPrivateKeyScalar：拒绝 0 与曲线阶，接受 1 与 n-1', () {
      expect(isValidPrivateKeyScalar('00' * 32), isFalse);
      expect(isValidPrivateKeyScalar('ff' * 32), isFalse, reason: '>= n');
      expect(isValidPrivateKeyScalar(_keyOneHex), isTrue);
      expect(
        isValidPrivateKeyScalar(
          (secp256k1CurveOrder - BigInt.one).toRadixString(16).padLeft(64, '0'),
        ),
        isTrue,
      );
    });

    test('压缩 WIF：主网/测试网都解出同一标量；未压缩 WIF 标出 compressed=false', () {
      const compressedMainnet =
          'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn';
      final main = decodeWifPrivateKey(compressedMainnet);
      expect(main, isNotNull);
      expect(main!.hex, _keyOneHex);
      expect(main.compressed, isTrue);
      expect(main.testnet, isFalse);

      final keyBytes = List<int>.generate(32, (i) => i == 31 ? 1 : 0);
      final testnetWif = WifEncoder.encode(keyBytes, netVer: const [0xef]);
      final test = decodeWifPrivateKey(testnetWif);
      expect(test!.hex, _keyOneHex);
      expect(test.compressed, isTrue);
      expect(test.testnet, isTrue);

      const uncompressed =
          '5HpHagT65TZzG1PH3CSu63k8DbpvD8s5ip4nEB3kEsreAnchuDf';
      final legacy = decodeWifPrivateKey(uncompressed);
      expect(legacy!.hex, _keyOneHex);
      expect(legacy.compressed, isFalse, reason: '未压缩 WIF 要识别出来好拒绝');
    });

    test('WIF 形状与坏 WIF：isWifLike 拦截形状，校验和错返回 null', () {
      expect(isWifLike(
          'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn'),
          isTrue);
      expect(isWifLike(_keyOneHex), isFalse);
      expect(isWifLike(_mnemonic), isFalse);
      // 改最后一个字符破坏校验和
      expect(decodeWifPrivateKey(
          'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWo'),
          isNull);
    });
  });

  group('私钥直接派生', () {
    test('公开向量：私钥 1 → ETH 与 BTC 主网地址', () {
      expect(
        deriveEthereumAddressFromKeyHex(_keyOneHex),
        '0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf',
      );
      final btc = btcWalletFromKeyHex(_keyOneHex);
      expect(btc.legacyAddress, '1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH');
      expect(btc.segwitAddress,
          'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4');
      // 四种格式 + 测试网都由同一把 key 得出
      expect(btc.p2shAddress, startsWith('3'));
      expect(btc.taprootAddress, startsWith('bc1p'));
      expect(btc.testnetSegwitAddress, startsWith('tb1q'));
      expect(btc.testnetLegacyAddress, startsWith('m'));
    });

    test('与助记词派生完全等价（同一把私钥字节，EVM + BTC 八种地址）', () {
      final ethKey = _bytesToHex(
        deriveEthereumCredentials(_mnemonic).privateKey.privateKey,
      );
      final btcKey = deriveBtcPrivateKeyHex(_mnemonic);
      // 两条助记词路径在 EVM/BTC 上用的是同一条 secp256k1 曲线的标量吗？
      // 不是叶子密钥相同，而是「把各自叶子私钥的字节当作私钥直接导入」，
      // 因此这里分别比对各自链的结果。
      expect(deriveEthereumAddressFromKeyHex(ethKey),
          deriveEthereumAddress(_mnemonic));

      final fromMnemonic = deriveBtcAddress(_mnemonic);
      final fromKey = btcWalletFromKeyHex(btcKey);
      expect(fromKey.legacyAddress, fromMnemonic.legacyAddress);
      expect(fromKey.segwitAddress, fromMnemonic.segwitAddress);
      expect(fromKey.p2shAddress, fromMnemonic.p2shAddress);
      expect(fromKey.taprootAddress, fromMnemonic.taprootAddress);
      expect(fromKey.testnetLegacyAddress, fromMnemonic.testnetLegacyAddress);
      expect(fromKey.testnetSegwitAddress, fromMnemonic.testnetSegwitAddress);
      expect(fromKey.testnetP2shAddress, fromMnemonic.testnetP2shAddress);
      expect(fromKey.testnetTaprootAddress, fromMnemonic.testnetTaprootAddress);
    });

    test('deriveAllAddresses(privateKey:true)：EVM/BTC 有值，TON 全空且不展示', () {
      final set = deriveAllAddresses(_keyOneHex, privateKey: true);
      expect(set.privateKey, isTrue);
      expect(set.evm, deriveEthereumAddressFromKeyHex(_keyOneHex));
      expect(set.btcSegwit, isNotEmpty);
      expect(set.tonRaw, isEmpty);
      expect(set.displayAddress('ethereum'), set.evm);
      expect(set.displayAddress('bitcoin'), set.btcSegwit);
      expect(set.displayAddress('ton'), isNull);
      expect(set.displayAddress('ton-testnet'), isNull);
    });

    test('memo 缓存按规范化 hex 命中，且与助记词路径隔离', () {
      final upper = '0x${_keyOneHex.toUpperCase()}';
      expect(deriveEthereumAddressFromKeyMemo(upper),
          deriveEthereumAddressFromKeyMemo(_keyOneHex));
      expect(deriveBtcAddressFromKeyMemo(upper).segwitAddress,
          deriveBtcAddressFromKeyMemo(_keyOneHex).segwitAddress);
      // 两串文本不同，即使走同一个缓存容器也不会互相命中
      expect(deriveEthereumAddressFromKeyMemo(_keyOneHex),
          isNot(deriveEthereumAddressMemo(_mnemonic)));
    });
  });
}

/// 助记词账户的派生核心（2026-12-03）。
///
/// 职责：BIP39 助记词 → BIP32 种子 → BIP44 以太坊派生路径 → 私钥/地址。
/// 只做纯计算，不碰存储与网络（存储见 secure_store，网络见 rpc_client）。
///
/// 概念（todo.md）：一份助记词 = 一个**账户**；每条链派生的地址 = **卡号**。
/// 以太坊标准路径 `m/44'/60'/0'/0/<index>`，index 即卡号序号（0 起）。
///
/// 依赖：vendor/bip39（BIP39 词表与种子推导）+ web3dart 3.x（secp256k1 与地址编码）
/// + bip32_plus（BIP32 派生；原 bip32 包 5 年未更，此为其维护版，API 同）。
library;

import 'dart:typed_data';

import 'package:bip32_plus/bip32_plus.dart' as bip32;
import 'package:bitcoin_base/bitcoin_base.dart' as btc;
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:ton_dart/ton_dart.dart';
// EthereumAddress 类型在 web3dart 的依赖 wallet 包里（web3dart 3.x 拆分后的结构）
import 'package:wallet/wallet.dart' as wallet;
import 'package:wallet/wallet.dart' show EthereumAddress;
import 'package:web3dart/web3dart.dart' as eth;

import '../vendor/bip39/bip39.dart' as bip39;

import 'private_key.dart';
import 'solana_core.dart'
    show deriveSolanaPrivateKeyBytesFromSeed, solanaAddressFromPrivateKeyBytes;
import 'ton_native.dart';

/// 以太坊的 BIP44 coin type（SLIP-44）。
const int ethereumCoinType = 60;

/// 比特币的 BIP44 coin type（SLIP-44）。
const int bitcoinCoinType = 0;

/// TON 的 BIP44 coin type（SLIP-44 注册值；TON 官方 TEP-0003 多链方案）。
const int tonCoinType = 607;

/// 生成 128-bit 熵的英文助记词（12 词）。[entropyBits] 可选 256（24 词）。
String generateMnemonic({int entropyBits = 128}) {
  return bip39.generateMnemonic(strength: entropyBits);
}

/// 助记词归一化：去首尾空白、连续空白（空格/换行/Tab）折成单空格、转小写。
/// 粘贴常带多行/多空格；导入页与创建流确认页共用同一判据（2026-12-31）。
String normalizeMnemonic(String raw) =>
    raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// 校验助记词（词表 + 校验和）。不合法返回 false——导入入口用它给用户即时反馈。
bool validateMnemonic(String mnemonic) {
  return bip39.validateMnemonic(normalizeMnemonic(mnemonic));
}

/// 助记词（+ 可选 passphrase，BIP39 第 25 词）→ 64 字节 BIP39 种子。
Uint8List mnemonicToSeed(String mnemonic, {String passphrase = ''}) {
  return bip39.mnemonicToSeed(
    normalizeMnemonic(mnemonic),
    passphrase: passphrase,
  );
}

/// 由助记词派生以太坊地址（BIP44 `m/44'/60'/0'/0/[index]`）。
/// [index] 是卡号序号：同一份助记词派生多个地址，0 是默认卡号。
/// 返回 EIP-55 校验和形式、带 0x 前缀。
String deriveEthereumAddress(String mnemonic, {int index = 0}) {
  final hex = deriveEthereumCredentials(
    mnemonic,
    index: index,
  ).address.toString(); // toString() = EIP-55 但不带 0x（wallet 包行为）
  return hex.startsWith('0x') ? hex : '0x$hex';
}

/// 同上，但返回带私钥的完整凭据（签名用）。私钥只在内存，调用方负责不落盘。
EthWallet deriveEthereumCredentials(String mnemonic, {int index = 0}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  final root = bip32.BIP32.fromSeed(seed);
  // hardened 三段 + 非硬化两段：标准 BIP44 以太坊
  final node = root.derivePath("m/44'/$ethereumCoinType'/0'/0/$index");
  final privateKey = eth.EthPrivateKey(Uint8List.fromList(node.privateKey!));
  return EthWallet(
    privateKey: privateKey,
    address: privateKey.address,
    index: index,
  );
}

/// 直接由 32 字节 hex 私钥构造以太坊凭据（私钥导入账户用，不走 BIP39）。
/// 同一把 key 控制全部 EVM 链与 ERC-20，没有 BIP44 index 概念。
EthWallet ethWalletFromKeyHex(String keyHex, {int index = 0}) {
  final privateKey = eth.EthPrivateKey(_keyBytesFromHex(keyHex));
  return EthWallet(
    privateKey: privateKey,
    address: privateKey.address,
    index: index,
  );
}

/// 私钥账户的 EVM 展示地址（EIP-55、带 0x），与 [deriveEthereumAddress] 同格式。
String deriveEthereumAddressFromKeyHex(String keyHex, {int index = 0}) {
  final hex = ethWalletFromKeyHex(keyHex, index: index).address.toString();
  return hex.startsWith('0x') ? hex : '0x$hex';
}

/// 一个以太坊卡号的完整凭据（内存对象，绝不序列化落盘）。
class EthWallet {
  const EthWallet({
    required this.privateKey,
    required this.address,
    required this.index,
  });

  final eth.EthPrivateKey privateKey;
  final EthereumAddress address;
  final int index;
}

/// 一个 BTC 卡号的地址对（2026-12-06 老板定：两种地址格式都要）。
/// 派生只算一次私钥，legacy 与 native SegWit 各自编码——**不存私钥**
/// （收款场景只要地址；转账将来需要私钥时再单独派生，避免无谓暴露面）。
class BtcWallet {
  const BtcWallet({
    required this.legacyAddress,
    required this.segwitAddress,
    required this.p2shAddress,
    required this.taprootAddress,
    required this.testnetLegacyAddress,
    required this.testnetSegwitAddress,
    required this.testnetP2shAddress,
    required this.testnetTaprootAddress,
    required this.index,
  });

  /// Legacy 地址（`1...` 开头，Base58Check；老交易所/服务只认这个）。
  final String legacyAddress;

  /// Native SegWit 地址（`bc1...` 开头，Bech32；当前主流，费率低）。
  final String segwitAddress;

  /// P2SH-P2WPKH 地址（`3...` 开头，BIP49 兼容格式；交易所常用提币格式）。
  final String p2shAddress;

  /// Taproot 地址（`bc1p...` 开头，BIP86 key-path；费率更低、隐私更好）。
  final String taprootAddress;

  /// 测试网 Legacy 地址（`m...`/`n...`，Base58Check 版本字节 0x6f）。
  /// 同一把公钥按网络参数重新编码，不能靠拼字符串从主网地址改出来。
  final String testnetLegacyAddress;

  /// 测试网 Native SegWit 地址（`tb1...`，bech32 hrp `tb`）。
  final String testnetSegwitAddress;

  /// 测试网 P2SH-P2WPKH 地址（`2...` 开头，Base58Check 版本字节 0xc4）。
  final String testnetP2shAddress;

  /// 测试网 Taproot 地址（`tb1p...`，bech32m）。
  final String testnetTaprootAddress;

  final int index;
}

/// 同一把 32 字节私钥字节 → 四种 BTC 地址（主/测网各一套）。
///
/// 抽成公用是为了让「助记词派生」与「直接导入私钥」共用同一套编码：
/// 私钥导入账户没有 index 概念，但地址编码规则完全一样。
BtcWallet _btcWalletFromKeyBytes(Uint8List pkBytes, {int index = 0}) {
  final legacy = _coinAddress(const wallet.Bitcoin(), pkBytes);
  final segwit = _coinAddress(const wallet.BitcoinBech32(), pkBytes);
  final testnet = _btcTestnetAddresses(pkBytes);
  final p2sh = _btcP2shAddresses(pkBytes);
  final taproot = _btcTaprootAddresses(pkBytes);
  return BtcWallet(
    legacyAddress: legacy,
    segwitAddress: segwit,
    p2shAddress: p2sh.mainnet,
    taprootAddress: taproot.mainnet,
    testnetLegacyAddress: testnet.legacy,
    testnetSegwitAddress: testnet.segwit,
    testnetP2shAddress: p2sh.testnet,
    testnetTaprootAddress: taproot.testnet,
    index: index,
  );
}

/// 由助记词派生 BTC 地址（BIP44 `m/44'/0'/0'/0/[index]`，外部链主路径）。
/// [index] 是卡号序号；四种地址格式一次返回。
///
/// 实现：bip32_plus 派生节点（与 ETH 同一套种子/派生代码）；主网地址用
/// wallet 包内置的 Bitcoin/BitcoinBech32 coin 编码，测试网地址用 bitcoin_base
///（见 [_btcTestnetAddresses]）。
BtcWallet deriveBtcAddress(String mnemonic, {int index = 0}) {
  final node = _deriveBtcNode(mnemonic, index: index);
  return _btcWalletFromKeyBytes(
    Uint8List.fromList(node.privateKey!),
    index: index,
  );
}

/// 直接由 32 字节 hex 私钥派生 BTC 四种地址（私钥导入账户用）。
/// 与 [deriveBtcAddress] 共用编码，只是省掉 BIP39→BIP32 派生那一段。
BtcWallet btcWalletFromKeyHex(String keyHex, {int index = 0}) =>
    _btcWalletFromKeyBytes(_keyBytesFromHex(keyHex), index: index);

/// hex → 32 字节私钥标量（调用前先验证形状与曲线范围，不把异常留给签名）。
Uint8List _keyBytesFromHex(String keyHex) {
  if (!isValidPrivateKeyScalar(keyHex)) {
    throw ArgumentError.value(keyHex, 'keyHex', 'Invalid secp256k1 private key');
  }
  final hex = normalizePrivateKeyHex(keyHex);
  return Uint8List.fromList(
    List<int>.generate(
      32,
      (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16),
    ),
  );
}

String _coinAddress(wallet.Coin coin, Uint8List privateKeyBytes) {
  final privateKey = coin.createPrivateKey(privateKeyBytes);
  final publicKey = coin.createPublicKey(privateKey);
  return coin.createAddress(publicKey);
}

/// 同一把压缩公钥的测试网两种地址（2026-12-13 评审 P0 修）。
///
/// wallet 包的 Bitcoin/BitcoinBech32 把 P2PKH 版本字节（0x00）与 bech32 hrp
///（`bc`）硬编码成主网，表达不了测试网（0x6f / `tb`）：拿主网地址去查 testnet
/// 端点必然 400，签测试网交易也会被 bitcoin_base 的 hrp 校验拒掉。故测试网由
/// bitcoin_base 从同一把公钥重编码，不做任何字符串替换。
({String legacy, String segwit}) _btcTestnetAddresses(
  Uint8List privateKeyBytes,
) {
  const coin = wallet.Bitcoin();
  final publicKey = coin.createPublicKey(
    coin.createPrivateKey(privateKeyBytes),
  );
  final ecPublic = btc.ECPublic.fromBytes(publicKey.value);
  return (
    legacy: ecPublic.toAddress().toAddress(btc.BitcoinNetwork.testnet),
    segwit: ecPublic.toSegwitAddress().toAddress(btc.BitcoinNetwork.testnet),
  );
}

/// 同一把压缩公钥的 P2SH-P2WPKH 地址（BIP49）：redeem script 为
/// `OP_0 <HASH160(pubkey)>`，主网 `3` 前缀、测试网 `2` 前缀。
({String mainnet, String testnet}) _btcP2shAddresses(
  Uint8List privateKeyBytes,
) {
  const coin = wallet.Bitcoin();
  final publicKey = coin.createPublicKey(
    coin.createPrivateKey(privateKeyBytes),
  );
  final ecPublic = btc.ECPublic.fromBytes(publicKey.value);
  return (
    mainnet: ecPublic.toP2wpkhInP2sh().toAddress(btc.BitcoinNetwork.mainnet),
    testnet: ecPublic.toP2wpkhInP2sh().toAddress(btc.BitcoinNetwork.testnet),
  );
}

/// 同一把压缩公钥的 Taproot 地址（BIP86 key-path）：bech32m 编码，
/// 主网 `bc1p` 前缀、测试网 `tb1p` 前缀。
({String mainnet, String testnet}) _btcTaprootAddresses(
  Uint8List privateKeyBytes,
) {
  const coin = wallet.Bitcoin();
  final publicKey = coin.createPublicKey(
    coin.createPrivateKey(privateKeyBytes),
  );
  final ecPublic = btc.ECPublic.fromBytes(publicKey.value);
  return (
    mainnet: ecPublic.toTaprootAddress().toAddress(btc.BitcoinNetwork.mainnet),
    testnet: ecPublic.toTaprootAddress().toAddress(btc.BitcoinNetwork.testnet),
  );
}

/// —— 派生结果缓存（2026-12-13）——
///
/// 币种弹层每次打开都要地址，而 BIP39 种子（PBKDF2 2048 轮）+ BIP32/SLIP-0010
/// + TON StateInit 全是同步计算：debug 下 seed 345ms、BTC 822ms、TON 743ms
/// （实测），砸在 UI 线程上就是「点卡片先顿一下」。助记词不变就永远命中。
///
/// 只缓存**地址**（公开数据）：私钥仍按需现算（deriveBtcPrivateKeyHex、
/// TON 签名私钥都不进这里），避免在内存里长期多存一份密钥。
final Map<String, String> _ethAddressCache = {};
final Map<String, BtcWallet> _btcWalletCache = {};
final Map<String, TonWallet> _tonWalletCache = {};
final Map<String, String> _solanaAddressCache = {};

String _derivationKey(String mnemonic, int index, String kind) =>
    '$kind|$index|$mnemonic';

/// 同 [deriveEthereumAddress]，命中缓存直接返回（弹层/资产页高频调用）。
String deriveEthereumAddressMemo(String mnemonic, {int index = 0}) =>
    _ethAddressCache.putIfAbsent(
      _derivationKey(mnemonic, index, 'eth'),
      () => deriveEthereumAddress(mnemonic, index: index),
    );

/// 同 [deriveBtcAddress]，命中缓存直接返回。
BtcWallet deriveBtcAddressMemo(String mnemonic, {int index = 0}) =>
    _btcWalletCache.putIfAbsent(
      _derivationKey(mnemonic, index, 'btc'),
      () => deriveBtcAddress(mnemonic, index: index),
    );

/// 私钥账户的 EVM 地址缓存。kind 用 `eth-key` 与助记词路径的 `eth` 隔开，
/// 即便两串文本碰巧相同也不会互相污染（实际也不可能相同）。
String deriveEthereumAddressFromKeyMemo(String keyHex) {
  final key = normalizePrivateKeyHex(keyHex);
  return _ethAddressCache.putIfAbsent(
    _derivationKey(key, 0, 'eth-key'),
    () => deriveEthereumAddressFromKeyHex(key),
  );
}

/// 私钥账户的 BTC 四地址缓存（kind `btc-key`，与助记词路径隔离）。
BtcWallet deriveBtcAddressFromKeyMemo(String keyHex) {
  final key = normalizePrivateKeyHex(keyHex);
  return _btcWalletCache.putIfAbsent(
    _derivationKey(key, 0, 'btc-key'),
    () => btcWalletFromKeyHex(key),
  );
}

/// 同 [deriveTonAddress] / [deriveTonAddressFromNativeSeed]，按账户格式分流
/// 并缓存（两条路径派生出的地址完全不同，key 里带格式）。
TonWallet deriveTonAddressMemo(
  String mnemonic, {
  int index = 0,
  bool tonNative = false,
}) => _tonWalletCache.putIfAbsent(
  _derivationKey(mnemonic, index, tonNative ? 'ton-native' : 'ton-slip10'),
  () => tonNative
      ? deriveTonAddressFromNativeSeed(
          deriveTonNativeSeed(mnemonic),
          index: index,
        )
      : deriveTonAddress(mnemonic, index: index),
);

/// 用资产页（isolate 里算好）的派生结果预热缓存：同一个助记词的弹层
/// 第一次打开也不用再跑一遍 PBKDF2。只预热 EVM/BTC——TON 的 V5+V4 全套
/// 地址不在 [DerivedAddressSet] 里，留待首次打开现算（之后命中缓存）。
void warmAddressCache(
  DerivedAddressSet set,
  String mnemonic, {
  int index = 0,
  bool tonNative = false,
}) {
  if (set.evm.isNotEmpty) {
    _ethAddressCache.putIfAbsent(
      _derivationKey(mnemonic, index, 'eth'),
      () => set.evm,
    );
  }
  if (set.btcSegwit.isNotEmpty) {
    _btcWalletCache.putIfAbsent(
      _derivationKey(mnemonic, index, 'btc'),
      () => BtcWallet(
        legacyAddress: set.btcLegacy,
        segwitAddress: set.btcSegwit,
        p2shAddress: set.btcP2sh,
        taprootAddress: set.btcTaproot,
        testnetLegacyAddress: set.btcTestnetLegacy,
        testnetSegwitAddress: set.btcTestnetSegwit,
        testnetP2shAddress: set.btcTestnetP2sh,
        testnetTaprootAddress: set.btcTestnetTaproot,
        index: index,
      ),
    );
  }
  // TON：用 8 个 friendly 字段重建两套地址（不派生）；老缓存字段为空则跳过
  final ton = tonWalletFromDerived(set, index: index);
  if (ton != null) {
    _tonWalletCache.putIfAbsent(
      _derivationKey(mnemonic, index, tonNative ? 'ton-native' : 'ton-slip10'),
      () => ton,
    );
  }
}

/// 由助记词取该卡号的 BTC 私钥（32 字节 hex）——与 [deriveBtcAddress] 同一
/// 派生路径，供 bitcoin_base 签名交易用（老板 2026-12-13 BTC 转账上线）。
String deriveBtcPrivateKeyHex(String mnemonic, {int index = 0}) {
  final node = _deriveBtcNode(mnemonic, index: index);
  return BytesUtils.toHexString(Uint8List.fromList(node.privateKey!));
}

/// BTC 卡号的 BIP32 节点（BIP44 `m/44'/0'/0'/0/[index]`）。
///
/// 地址派生与私钥导出共用这一处路径定义：路径写两遍时改了一处、忘了另一处，
/// 就会出现「地址和签名密钥不是同一把」这种灾难（2026-12-13 评审 P2）。
bip32.BIP32 _deriveBtcNode(String mnemonic, {required int index}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  final root = bip32.BIP32.fromSeed(seed);
  return root.derivePath("m/44'/$bitcoinCoinType'/0'/0/$index");
}

/// 一个 TON 卡号在同一钱包合约版本下的一组地址（2026-12-06 老板定：主网 +
/// 测试网都要）。同一公钥 + 合约版本 → 同一 StateInit；V4 的主网/测试网
/// 共享同一账户哈希（chain 只影响编码旗），V5 的 networkGlobalId 进入
/// StateInit，故主网/测试网是不同账户哈希。每种 5 种常见写法：raw +
/// 主网/测试网 × non-bounceable/bounceable 的 friendly 格式。
/// **不存私钥**（收款场景只要地址；转账将来需要私钥时再单独派生）。
class TonAddressSet {
  const TonAddressSet({
    required this.rawAddress,
    required this.testnetRawAddress,
    required this.mainnetAddress,
    required this.mainnetBounceableAddress,
    required this.testnetAddress,
    required this.testnetBounceableAddress,
  });

  /// 原始格式：`0:<64 位十六进制账户 ID>`（部分服务/合约接口只要这种）。
  final String rawAddress;

  /// 测试网 raw。V5 的 networkGlobalId 进 StateInit，主网/测试网哈希不同；
  /// V4 二者相同（与 [rawAddress] 等值）。
  final String testnetRawAddress;

  /// 主网 non-bounceable（`UQ...` 前缀，toncenter 主网 API 查余额）。
  final String mainnetAddress;

  /// 主网 bounceable（`EQ...` 前缀）——交易所/老服务常要这种。
  final String mainnetBounceableAddress;

  /// 测试网 non-bounceable（`0Q...` 前缀，toncenter 测试网 API 查余额）。
  final String testnetAddress;

  /// 测试网 bounceable（`kQ...` 前缀）。
  final String testnetBounceableAddress;
}

/// 一个 TON 卡号：V5R1（多链生态当前默认，Tonkeeper 风格）与 V4R2（老合约，
/// 部分交易所/服务仍只认）两个合约版本的地址都保留。
class TonWallet {
  const TonWallet({required this.v5, required this.v4, required this.index});

  /// WalletV5R1 地址组——对外展示与余额查询的默认版本。
  final TonAddressSet v5;

  /// WalletV4R2 地址组（与 V5 不同账户哈希，二者都有效）。
  final TonAddressSet v4;

  final int index;
}

/// 由助记词派生 TON 签名用的 Ed25519 私钥（32 字节）——与
/// [deriveTonAddress] 同一 SLIP-0010 派生链（m/44'/607'/{index}'），
/// 供 ton_wallet_signer 签名使用（老板 2026-12-11）。
List<int> deriveTonPrivateKeyBytes(String mnemonic, {int index = 0}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  final master = Bip32Slip10Ed25519.fromSeed(seed);
  final tonKey = master.derivePath("m/44'/$tonCoinType'/$index'");
  return List<int>.from(tonKey.privateKey.toBytes());
}

/// 由助记词派生 TON 地址（BIP44 `m/44'/607'/{index}'`，TON 官方 TEP-0003
/// 多链方案：SLIP-0010 Ed25519，三段全 hardened，无 /0/0 后缀）。
/// [index] 是卡号序号（映射到 V5R1 的 subwalletNumber，与 BIP44 account 同义）。
///
/// 实现：blockchain_utils 的 Bip32Slip10Ed25519 做 SLIP-0010 Ed25519 HD 派生
/// （bip32_plus 只支持 secp256k1，不支持 Ed25519，故用 ton_dart 的依赖链），
/// ton_dart 的 WalletV5R1 从公钥算地址（WalletV5 是当前多链钱包生态
/// Tonkeeper 等的默认合约版本；曾用 V4R2 导致与外部工具地址不一致）。
TonWallet deriveTonAddress(String mnemonic, {int index = 0}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  // SLIP-0010 主密钥（ed25519）
  final master = Bip32Slip10Ed25519.fromSeed(seed);
  // TON 标准路径 m/44'/607'/{index}'（全 hardened，TEP-0003 §11）
  final tonKey = master.derivePath("m/44'/$tonCoinType'/$index'");
  return _tonWalletFromPubKey(
    List<int>.from(tonKey.publicKey.toPublicKeyBytes()),
    subwalletNumber: index,
  );
}

/// TON 原生助记词路径（2026-12-13 并列账户方案）：公钥来自 TON 原生
/// 助记词算法（ton_native.dart），其余地址构造与 SLIP-0010 路径共用。
TonWallet deriveTonAddressFromNativeSeed(
  List<int> nativeSeed, {
  int index = 0,
}) {
  final pub = ED25519PrivateKey.fromBytes(nativeSeed).publicKey.toBytes();
  return _tonWalletFromPubKey(List<int>.from(pub), subwalletNumber: index);
}

/// 同一公钥 + V5R1/V4R2 → 全套地址组（原 deriveTonAddress 的构造主体，
/// SLIP-0010 与 TON 原生两条派生路径共用）。
TonWallet _tonWalletFromPubKey(
  List<int> pubBytes, {
  required int subwalletNumber,
}) {
  // WalletV5R1（basechain，non-bounceable，Tonkeeper 风格）：networkGlobalId
  // 进入 StateInit，故主网/测试网是不同的账户哈希。
  TonAddress walletV5(TonChainId chainId) => WalletV5R1.create(
    context: V5R1ClientContext(
      subwalletNumber: subwalletNumber,
      chainId: chainId,
      workchain: TonWorkChain.basechain,
    ),
    publicKey: pubBytes,
    workchain: TonWorkChain.basechain,
    chainId: chainId,
  ).address;

  // WalletV4R2：主网/测试网共享同一账户哈希（chain 只影响编码旗）。
  TonAddress walletV4(TonChainId chainId) => WalletV4.create(
    publicKey: pubBytes,
    workchain: TonWorkChain.basechain,
    chainId: chainId,
  ).address;

  // 基础地址是 non-bounceable friendly（UQ/0Q）；bounceable 变体（EQ/kQ）用
  // ovverideBounceable 重编码——同一账户哈希，只换友好编码的两面旗。
  TonAddressSet encodeSet({
    required TonAddress Function() main,
    required TonAddress Function() test,
  }) {
    final mainAddr = main();
    final testAddr = test();
    return TonAddressSet(
      rawAddress: mainAddr.toRawAddress(),
      testnetRawAddress: testAddr.toRawAddress(),
      mainnetAddress: mainAddr.toString(),
      mainnetBounceableAddress: TonAddress(
        mainAddr.address,
        ovverideBounceable: true,
      ).toString(),
      testnetAddress: testAddr.toString(),
      testnetBounceableAddress: TonAddress(
        testAddr.address,
        ovverideBounceable: true,
      ).toString(),
    );
  }

  return TonWallet(
    v5: encodeSet(
      main: () => walletV5(TonChainId.mainnet),
      test: () => walletV5(TonChainId.testnet),
    ),
    v4: encodeSet(
      main: () => walletV4(TonChainId.mainnet),
      test: () => walletV4(TonChainId.testnet),
    ),
    index: subwalletNumber,
  );
}

/// 由助记词派生 Solana 私钥（SLIP-0010 Ed25519 `m/44'/501'/<index>'/0'`），
/// 供 solana_client 的签名层使用（绝落盘）。
List<int> deriveSolanaPrivateKeyBytes(String mnemonic, {int index = 0}) =>
    deriveSolanaPrivateKeyBytesFromSeed(
      mnemonicToSeed(mnemonic),
      index: index,
    );

/// 由助记词派生 Solana 地址（base58，32 字节 Ed25519 公钥）。
String deriveSolanaAddress(String mnemonic, {int index = 0}) =>
    solanaAddressFromPrivateKeyBytes(
      deriveSolanaPrivateKeyBytes(mnemonic, index: index),
    );

/// 同 [deriveSolanaAddress]，命中缓存直接返回（弹层高频调用）。
String deriveSolanaAddressMemo(String mnemonic, {int index = 0}) =>
    _solanaAddressCache.putIfAbsent(
      _derivationKey(mnemonic, index, 'solana'),
      () => deriveSolanaAddress(mnemonic, index: index),
    );

/// 观察地址账户的币种可见性：EVM 各链共用 0x 地址（含其 ERC-20），
/// BTC / TON / Solana 则严格限定导入地址所属的那条链（主网/测试网不可混用）。
bool isWatchChainVisible(String chain, String watchChain) {
  if (watchChain.isEmpty) return false;
  const evmChains = {'ethereum', 'sepolia', 'polygon', 'polygon-amoy', 'bsc'};
  return evmChains.contains(watchChain)
      ? evmChains.contains(chain)
      : chain == watchChain;
}

/// 一个账户在所有已上线链上的派生地址（纯字符串字段，便于经 `compute`
/// 跨 isolate 返回；资产页按账户缓存用，老板 2026-12-11）。
class DerivedAddressSet {
  const DerivedAddressSet({
    required this.evm,
    required this.btcLegacy,
    required this.btcSegwit,
    required this.btcTestnetLegacy,
    required this.btcTestnetSegwit,
    this.btcP2sh = '',
    this.btcTestnetP2sh = '',
    this.btcTaproot = '',
    this.btcTestnetTaproot = '',
    required this.tonRaw,
    required this.tonTestnetRaw,
    required this.tonMainnetFriendly,
    required this.tonTestnetFriendly,
    this.tonV5Mainnet = '',
    this.tonV5MainnetBounce = '',
    this.tonV5Testnet = '',
    this.tonV5TestnetBounce = '',
    this.tonV4Mainnet = '',
    this.tonV4MainnetBounce = '',
    this.tonV4Testnet = '',
    this.tonV4TestnetBounce = '',
    this.solana = '',
    this.tonNative = false,
    this.privateKey = false,
    this.watchOnly = false,
    this.watchChain = '',
    this.watchAddress = '',
    this.watchBtcType = -1,
  });

  /// EVM 地址（ethereum/sepolia/polygon/polygon-amoy 及合约代币共用）。
  final String evm;

  /// BTC legacy（`1...`，收款地址行用）。
  final String btcLegacy;

  /// BTC native segwit（`bc1...`，余额查询用）。
  final String btcSegwit;

  /// BTC 测试网 legacy（`m...`/`n...`）。
  final String btcTestnetLegacy;

  /// BTC 测试网 native segwit（`tb1...`，测试网余额查询用）。
  final String btcTestnetSegwit;

  /// BTC P2SH-P2WPKH（`3...`，BIP49；2026-12-14 新增，老缓存空串）。
  final String btcP2sh;

  /// BTC 测试网 P2SH-P2WPKH（`2...`）。
  final String btcTestnetP2sh;

  /// BTC Taproot（`bc1p...`，BIP86 key-path；2026-12-14 新增，老缓存空串）。
  final String btcTaproot;

  /// BTC 测试网 Taproot（`tb1p...`）。
  final String btcTestnetTaproot;

  /// TON V5R1 主网 raw（`0:<hex>`）。
  final String tonRaw;

  /// TON V5R1 测试网 raw。
  final String tonTestnetRaw;

  /// TON 主网 friendly non-bounceable（`UQ...`，toncenter 查余额用）。
  final String tonMainnetFriendly;

  /// TON 测试网 friendly non-bounceable。
  final String tonTestnetFriendly;

  /// TON 两个合约版本的全套 friendly 写法（2026-12-13）：弹层要展示 V5/V4 的
  /// 5 种写法，现算一次 TonWallet 是 700ms 级开销；这里把结果随派生一起
  /// 传出来，弹层直接用字符串拼 [TonAddressSet]（raw 由 friendly 反解，微秒级）。
  /// 老缓存没有这些字段 → 空串，由 `_readyDerived` 判定重算。
  final String tonV5Mainnet;
  final String tonV5MainnetBounce;
  final String tonV5Testnet;
  final String tonV5TestnetBounce;
  final String tonV4Mainnet;
  final String tonV4MainnetBounce;
  final String tonV4Testnet;
  final String tonV4TestnetBounce;

  /// Solana 地址（base58，32 字节 Ed25519 公钥；mainnet/devnet 同址）。
  /// 老缓存没有该字段 → 空串，由 _readyDerived 判定重算一次。
  final String solana;

  /// TON 原生助记词账户（2026-12-13 并列账户方案）：只支持 TON 链。
  /// EVM/BTC 字段为空串占位（该类账户的币种列表在 UI 层已过滤，这些
  /// 字段不会被消费）；false = 标准 BIP39 多链账户。
  final bool tonNative;

  /// 私钥导入账户（2026-12-15 并列账户方案）：EVM/BTC 字段是同一把私钥
  /// 的派生结果，TON 字段全空串占位（币种列表在 UI 层过滤）。默认 false，
  /// 存量缓存/测试构造不受影响。
  final bool privateKey;

  /// 观察地址账户（无凭据，只跟踪余额/历史）：地址直接来自用户导入的
  /// 公开地址，不经任何密钥派生。默认 false。
  final bool watchOnly;

  /// 观察地址所属链（如 `ethereum` / `bitcoin` / `ton-testnet`）。
  final String watchChain;

  /// 观察地址本体（与下面对应链字段同值，供 UI 直接取用）。
  final String watchAddress;

  /// 观察的 BTC 地址格式（0=SegWit 1=Legacy 2=P2SH 3=Taproot）；非 BTC 为 -1。
  final int watchBtcType;

  /// 卡片地址行/币种弹层展示用：每链取一种最通用写法（唯一真相，取代旧
  /// deriveDisplayAddress）。未上线的链返回 null。
  /// - EVM（含合约代币宿主链）：EIP-55 `0x`（各 EVM 链共用）
  /// - bitcoin：legacy `1...`（最通用）
  /// - ton / ton-testnet：friendly non-bounceable（`UQ...`/`0Q...`，短地址；
  ///   与币种弹层默认选中写法一致。老板 2026-12-17：此前用 raw `0:<hex>`
  ///   与弹层默认friendly不一致，统一成 friendly）
  /// - solana / solana-devnet：base58 Ed25519 公钥（两网同址）
  String? displayAddress(String chain) {
    // 观察地址账户：只显示导入地址所属链族（EVM 各链共用 0x 地址）
    if (watchOnly) {
      return isWatchChainVisible(chain, watchChain) ? watchAddress : null;
    }
    // TON 原生账户只支持 TON 系链（并列账户方案，2026-12-13）
    if (tonNative && !chain.startsWith('ton')) return null;
    // 私钥账户只支持 EVM + BTC；TON / Solana 字段是空串，这里直接判 null
    // 让卡片在枚举层就消失（否则会显示一条空地址）
    if (privateKey &&
        (chain.startsWith('ton') || chain.startsWith('solana'))) {
      return null;
    }
    switch (chain) {
      case 'ethereum':
      case 'sepolia':
      case 'polygon':
      case 'polygon-amoy':
      case 'bsc':
        return evm;
      case 'bitcoin':
        // 默认显示 SegWit（老板 2026-12-13：segwit 更重要/更通用，列表卡片
        // 默认用它；legacy 仍在币种弹层里以标签形式可查）
        return btcSegwit;
      case 'bitcoin-testnet':
        // 测试网有自己的编码（tb1...），与主网 bc1... 不可互换
        return btcTestnetSegwit;
      case 'ton':
        return tonMainnetFriendly;
      case 'ton-testnet':
        return tonTestnetFriendly;
      case 'solana':
      case 'solana-devnet':
        return solana;
      default:
        return null;
    }
  }

  /// 该链是否已上线、能派生展示地址。与 [displayAddress] 的 case 一一对应，
  /// 供「派生中呼吸三点」判断区分「未上线链不渲染」两种 null 语义。
  static bool supportsChain(String chain) {
    switch (chain) {
      case 'ethereum':
      case 'sepolia':
      case 'polygon':
      case 'polygon-amoy':
      case 'bsc':
      case 'bitcoin':
      case 'bitcoin-testnet':
      case 'ton':
      case 'ton-testnet':
      case 'solana':
      case 'solana-devnet':
        return true;
      default:
        return false;
    }
  }

  /// 持久化到账户 JSON（地址缓存长期保存，老板 2026-12-12：免每次开 app
  /// 重算派生）。纯字符串 map，反序列化走 [fromJson]。
  Map<String, dynamic> toJson() => {
    'evm': evm,
    'btcLegacy': btcLegacy,
    'btcSegwit': btcSegwit,
    'btcTestnetLegacy': btcTestnetLegacy,
    'btcTestnetSegwit': btcTestnetSegwit,
    if (btcP2sh.isNotEmpty) 'btcP2sh': btcP2sh,
    if (btcTestnetP2sh.isNotEmpty) 'btcTestnetP2sh': btcTestnetP2sh,
    if (btcTaproot.isNotEmpty) 'btcTaproot': btcTaproot,
    if (btcTestnetTaproot.isNotEmpty) 'btcTestnetTaproot': btcTestnetTaproot,
    'tonRaw': tonRaw,
    'tonTestnetRaw': tonTestnetRaw,
    'tonMainnetFriendly': tonMainnetFriendly,
    'tonTestnetFriendly': tonTestnetFriendly,
    if (tonV5Mainnet.isNotEmpty) 'tonV5Mainnet': tonV5Mainnet,
    if (tonV5MainnetBounce.isNotEmpty) 'tonV5MainnetBounce': tonV5MainnetBounce,
    if (tonV5Testnet.isNotEmpty) 'tonV5Testnet': tonV5Testnet,
    if (tonV5TestnetBounce.isNotEmpty) 'tonV5TestnetBounce': tonV5TestnetBounce,
    if (tonV4Mainnet.isNotEmpty) 'tonV4Mainnet': tonV4Mainnet,
    if (tonV4MainnetBounce.isNotEmpty) 'tonV4MainnetBounce': tonV4MainnetBounce,
    if (tonV4Testnet.isNotEmpty) 'tonV4Testnet': tonV4Testnet,
    if (tonV4TestnetBounce.isNotEmpty) 'tonV4TestnetBounce': tonV4TestnetBounce,
    if (solana.isNotEmpty) 'solana': solana,
    if (tonNative) 'tonNative': true,
    if (privateKey) 'privateKey': true,
    if (watchOnly) 'watchOnly': true,
    if (watchChain.isNotEmpty) 'watchChain': watchChain,
    if (watchAddress.isNotEmpty) 'watchAddress': watchAddress,
    if (watchBtcType >= 0) 'watchBtcType': watchBtcType,
  };

  factory DerivedAddressSet.fromJson(Map<String, dynamic> json) =>
      DerivedAddressSet(
        evm: json['evm'] as String,
        btcLegacy: json['btcLegacy'] as String,
        btcSegwit: json['btcSegwit'] as String,
        // 2026-12-13 新增字段：老缓存没有，留空串由 _readyDerived 判定重算
        btcTestnetLegacy: json['btcTestnetLegacy'] as String? ?? '',
        btcTestnetSegwit: json['btcTestnetSegwit'] as String? ?? '',
        // 2026-12-14 新增：老缓存没有 → 空串（P2SH 槽位）
        btcP2sh: json['btcP2sh'] as String? ?? '',
        btcTestnetP2sh: json['btcTestnetP2sh'] as String? ?? '',
        // 2026-12-14 二期：老缓存没有 → 空串（Taproot 槽位）
        btcTaproot: json['btcTaproot'] as String? ?? '',
        btcTestnetTaproot: json['btcTestnetTaproot'] as String? ?? '',
        tonRaw: json['tonRaw'] as String,
        tonTestnetRaw: json['tonTestnetRaw'] as String,
        tonMainnetFriendly: json['tonMainnetFriendly'] as String,
        tonTestnetFriendly: json['tonTestnetFriendly'] as String,
        // 2026-12-13 新增：老缓存没有 → 空串，_readyDerived 据此重算一次
        tonV5Mainnet: json['tonV5Mainnet'] as String? ?? '',
        tonV5MainnetBounce: json['tonV5MainnetBounce'] as String? ?? '',
        tonV5Testnet: json['tonV5Testnet'] as String? ?? '',
        tonV5TestnetBounce: json['tonV5TestnetBounce'] as String? ?? '',
        tonV4Mainnet: json['tonV4Mainnet'] as String? ?? '',
        tonV4MainnetBounce: json['tonV4MainnetBounce'] as String? ?? '',
        tonV4Testnet: json['tonV4Testnet'] as String? ?? '',
        tonV4TestnetBounce: json['tonV4TestnetBounce'] as String? ?? '',
        solana: json['solana'] as String? ?? '',
        tonNative: json['tonNative'] as bool? ?? false,
        // 2026-12-15 新增：老缓存没有 → false（助记词账户行为不变）
        privateKey: json['privateKey'] as bool? ?? false,
        watchOnly: json['watchOnly'] as bool? ?? false,
        watchChain: (json['watchChain'] as String?) ?? '',
        watchAddress: (json['watchAddress'] as String?) ?? '',
        watchBtcType: (json['watchBtcType'] as num?)?.toInt() ?? -1,
      );
}

/// 用存好的 friendly 写法重建一套 [TonAddressSet]（raw 由 friendly 反解，
/// 只是 base64 解码 + 拼串，微秒级——不碰任何密钥派生）。
TonAddressSet tonAddressSetFromFriendly({
  required String mainnet,
  required String mainnetBounce,
  required String testnet,
  required String testnetBounce,
}) => TonAddressSet(
  rawAddress: TonAddress(mainnet).toRawAddress(),
  testnetRawAddress: TonAddress(testnet).toRawAddress(),
  mainnetAddress: mainnet,
  mainnetBounceableAddress: mainnetBounce,
  testnetAddress: testnet,
  testnetBounceableAddress: testnetBounce,
);

/// 从 [DerivedAddressSet] 的 8 个字段重建完整 [TonWallet]；字段不全（老缓存）
/// 返回 null，调用方回退到现算。
TonWallet? tonWalletFromDerived(DerivedAddressSet set, {int index = 0}) {
  if (set.tonV5Mainnet.isEmpty || set.tonV4Mainnet.isEmpty) return null;
  return TonWallet(
    v5: tonAddressSetFromFriendly(
      mainnet: set.tonV5Mainnet,
      mainnetBounce: set.tonV5MainnetBounce,
      testnet: set.tonV5Testnet,
      testnetBounce: set.tonV5TestnetBounce,
    ),
    v4: tonAddressSetFromFriendly(
      mainnet: set.tonV4Mainnet,
      mainnetBounce: set.tonV4MainnetBounce,
      testnet: set.tonV4Testnet,
      testnetBounce: set.tonV4TestnetBounce,
    ),
    index: index,
  );
}

/// 资产卡片默认地址（老板 2026-12-26）：先过 [DerivedAddressSet.displayAddress]
/// 的链可见性判定（观察账户链过滤、tonNative/privateKey 屏蔽、未上线链返回
/// null），再按该币种持久化的抽屉选择器覆盖 BTC / TON 地址，使卡片地址与
/// 余额、地址类型小标签始终同源。
/// [btcAddressType]：0=SegWit 1=Legacy 2=P2SH 3=Taproot；
/// [tonVersion]：0=V5R1 1=V4R2，缺省时按账户助记词格式取默认。
String? cardAddressFor({
  required String chain,
  required DerivedAddressSet derived,
  int? btcAddressType,
  int? tonVersion,
}) {
  final defaultAddress = derived.displayAddress(chain);
  if (defaultAddress == null) return null;
  final isTestnet = chain.endsWith('-testnet');
  switch (chain) {
    case 'bitcoin':
    case 'bitcoin-testnet':
      return switch (btcAddressType ?? 0) {
        1 => isTestnet ? derived.btcTestnetLegacy : derived.btcLegacy,
        2 => isTestnet ? derived.btcTestnetP2sh : derived.btcP2sh,
        3 => isTestnet ? derived.btcTestnetTaproot : derived.btcTaproot,
        _ => defaultAddress,
      };
    case 'ton':
    case 'ton-testnet':
      final ton = tonWalletFromDerived(derived);
      if (ton == null) return defaultAddress;
      final set = (tonVersion ?? (derived.tonNative ? 1 : 0)) == 1
          ? ton.v4
          : ton.v5;
      return isTestnet ? set.testnetAddress : set.mainnetAddress;
    default:
      return defaultAddress;
  }
}

/// 一次算齐一个账户的全部派生地址（在 isolate 里跑，见 compute 调用方）。
/// 三条派生链共享一次 BIP39 种子展开的代价远小于分别算三遍。
/// [tonNative] = TON 原生助记词账户：只派生 TON 地址组，EVM/BTC 留空串
/// （币种列表已在 UI 层过滤，这些字段不会被消费）。
DerivedAddressSet deriveAllAddresses(
  String mnemonic, {
  bool tonNative = false,
  bool privateKey = false,
  int index = 0,
}) {
  if (privateKey) {
    // 私钥导入（2026-12-15）：EVM 与 BTC 同用一把 secp256k1 key，TON 是
    // Ed25519、与这把 key 无数学关联，留空串由 UI 过滤掉。
    final key = normalizePrivateKeyHex(mnemonic);
    final eth = deriveEthereumAddressFromKeyHex(key);
    final btc = btcWalletFromKeyHex(key);
    return DerivedAddressSet(
      evm: eth,
      btcLegacy: btc.legacyAddress,
      btcSegwit: btc.segwitAddress,
      btcTestnetLegacy: btc.testnetLegacyAddress,
      btcTestnetSegwit: btc.testnetSegwitAddress,
      btcP2sh: btc.p2shAddress,
      btcTestnetP2sh: btc.testnetP2shAddress,
      btcTaproot: btc.taprootAddress,
      btcTestnetTaproot: btc.testnetTaprootAddress,
      tonRaw: '',
      tonTestnetRaw: '',
      tonMainnetFriendly: '',
      tonTestnetFriendly: '',
      privateKey: true,
    );
  }
  if (tonNative) {
    final ton = deriveTonAddressFromNativeSeed(
      deriveTonNativeSeed(mnemonic),
      index: index,
    );
    // 原生账户默认展示 V4R2（wallet.ton.org 同源口径）；V5 地址仍在
    // 币种弹层的 V5/V4 开关里可查
    return DerivedAddressSet(
      evm: '',
      btcLegacy: '',
      btcSegwit: '',
      btcTestnetLegacy: '',
      btcTestnetSegwit: '',
      tonRaw: ton.v4.rawAddress,
      tonTestnetRaw: ton.v4.testnetRawAddress,
      tonMainnetFriendly: ton.v4.mainnetAddress,
      tonTestnetFriendly: ton.v4.testnetAddress,
      tonV5Mainnet: ton.v5.mainnetAddress,
      tonV5MainnetBounce: ton.v5.mainnetBounceableAddress,
      tonV5Testnet: ton.v5.testnetAddress,
      tonV5TestnetBounce: ton.v5.testnetBounceableAddress,
      tonV4Mainnet: ton.v4.mainnetAddress,
      tonV4MainnetBounce: ton.v4.mainnetBounceableAddress,
      tonV4Testnet: ton.v4.testnetAddress,
      tonV4TestnetBounce: ton.v4.testnetBounceableAddress,
      tonNative: true,
    );
  }
  final eth = deriveEthereumAddress(mnemonic, index: index);
  final btc = deriveBtcAddress(mnemonic, index: index);
  final ton = deriveTonAddress(mnemonic, index: index);
  return DerivedAddressSet(
    evm: eth,
    btcLegacy: btc.legacyAddress,
    btcSegwit: btc.segwitAddress,
    btcTestnetLegacy: btc.testnetLegacyAddress,
    btcTestnetSegwit: btc.testnetSegwitAddress,
    btcP2sh: btc.p2shAddress,
    btcTestnetP2sh: btc.testnetP2shAddress,
    btcTaproot: btc.taprootAddress,
    btcTestnetTaproot: btc.testnetTaprootAddress,
    tonRaw: ton.v5.rawAddress,
    tonTestnetRaw: ton.v5.testnetRawAddress,
    tonMainnetFriendly: ton.v5.mainnetAddress,
    tonTestnetFriendly: ton.v5.testnetAddress,
    tonV5Mainnet: ton.v5.mainnetAddress,
    tonV5MainnetBounce: ton.v5.mainnetBounceableAddress,
    tonV5Testnet: ton.v5.testnetAddress,
    tonV5TestnetBounce: ton.v5.testnetBounceableAddress,
    tonV4Mainnet: ton.v4.mainnetAddress,
    tonV4MainnetBounce: ton.v4.mainnetBounceableAddress,
    tonV4Testnet: ton.v4.testnetAddress,
    tonV4TestnetBounce: ton.v4.testnetBounceableAddress,
    solana: deriveSolanaAddress(mnemonic, index: index),
  );
}

/// [compute] 跨 isolate 的消息包装：record 可直接跨 isolate 发送，
/// 回调要求顶层函数（asset_page 按账户格式传参用）。三个字段一起传，
/// 避免把私钥账户误当成助记词账户。
DerivedAddressSet deriveAllAddressesFor(
  ({String mnemonic, bool tonNative, bool privateKey}) args,
) => deriveAllAddresses(
  args.mnemonic,
  tonNative: args.tonNative,
  privateKey: args.privateKey,
);

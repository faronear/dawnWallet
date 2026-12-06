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
// EthereumAddress 类型在 web3dart 的依赖 wallet 包里（web3dart 3.x 拆分后的结构）
import 'package:wallet/wallet.dart' as wallet;
import 'package:wallet/wallet.dart' show EthereumAddress;
import 'package:web3dart/web3dart.dart' as eth;

import '../vendor/bip39/bip39.dart' as bip39;

/// 以太坊的 BIP44 coin type（SLIP-44）。
const int ethereumCoinType = 60;

/// 比特币的 BIP44 coin type（SLIP-44）。
const int bitcoinCoinType = 0;

/// 生成 128-bit 熵的英文助记词（12 词）。[entropyBits] 可选 256（24 词）。
String generateMnemonic({int entropyBits = 128}) {
  return bip39.generateMnemonic(strength: entropyBits);
}

/// 校验助记词（词表 + 校验和）。不合法返回 false——导入入口用它给用户即时反馈。
bool validateMnemonic(String mnemonic) {
  return bip39.validateMnemonic(mnemonic.trim().toLowerCase());
}

/// 助记词（+ 可选 passphrase，BIP39 第 25 词）→ 64 字节 BIP39 种子。
Uint8List mnemonicToSeed(String mnemonic, {String passphrase = ''}) {
  return bip39.mnemonicToSeed(mnemonic.trim().toLowerCase(),
      passphrase: passphrase);
}

/// 由助记词派生以太坊地址（BIP44 `m/44'/60'/0'/0/[index]`）。
/// [index] 是卡号序号：同一份助记词派生多个地址，0 是默认卡号。
/// 返回 EIP-55 校验和形式、带 0x 前缀。
String deriveEthereumAddress(String mnemonic, {int index = 0}) {
  final hex = deriveEthereumCredentials(mnemonic, index: index)
      .address
      .toString(); // toString() = EIP-55 但不带 0x（wallet 包行为）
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
    required this.index,
  });

  /// Legacy 地址（`1...` 开头，Base58Check；老交易所/服务只认这个）。
  final String legacyAddress;

  /// Native SegWit 地址（`bc1...` 开头，Bech32；当前主流，费率低）。
  final String segwitAddress;

  final int index;
}

/// 由助记词派生 BTC 地址（BIP44 `m/44'/0'/0'/0/[index]`，外部链主路径）。
/// [index] 是卡号序号；两种地址格式一次返回。
///
/// 实现：bip32_plus 派生节点（与 ETH 同一套种子/派生代码），wallet 包
/// 内置的 Bitcoin/BitcoinBech32 coin 做地址编码（零新依赖）。
BtcWallet deriveBtcAddress(String mnemonic, {int index = 0}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  final root = bip32.BIP32.fromSeed(seed);
  final node = root.derivePath("m/44'/$bitcoinCoinType'/0'/0/$index");
  final pkBytes = Uint8List.fromList(node.privateKey!);
  final legacy = _coinAddress(const wallet.Bitcoin(), pkBytes);
  final segwit = _coinAddress(const wallet.BitcoinBech32(), pkBytes);
  return BtcWallet(
    legacyAddress: legacy,
    segwitAddress: segwit,
    index: index,
  );
}

String _coinAddress(wallet.Coin coin, Uint8List privateKeyBytes) {
  final privateKey = coin.createPrivateKey(privateKeyBytes);
  final publicKey = coin.createPublicKey(privateKey);
  return coin.createAddress(publicKey);
}

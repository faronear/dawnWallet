/// TON 原生助记词派生 spike（2026-12-13，阶段 0 技术验证）。
///
/// 权威算法（toncenter/tonweb-mnemonic，Tonkeeper/wallet.ton.org 同源）：
/// 1. entropy = HMAC-SHA512(key=助记词短语, message=password 空串)
/// 2. seed = PBKDF2-SHA512(key=entropy, salt='TON default seed', 100000)[0:32]
/// 3. Ed25519 keypair from seed → V4R2 地址
/// 基准：老板的助记词必须得到 kQBhj6fkbvOAi-9UUA_oC4vfk8dRvGC62d6Goaq7FBSW3SPJ。
///
/// 用法：MNEMONIC="..." dart run tool/ton_native_spike.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:ton_dart/ton_dart.dart';

const benchmark = 'kQBhj6fkbvOAi-9UUA_oC4vfk8dRvGC62d6Goaq7FBSW3SPJ';

void main(List<String> args) {
  final mnemonic = Platform.environment['MNEMONIC'] ?? '';
  if (mnemonic.isEmpty) {
    print('ERROR: MNEMONIC env var not set');
    return;
  }
  final phrase = mnemonic.trim();

  // 1. entropy = HMAC-SHA512(key=phrase, message='')
  final entropy = QuickCrypto.hmacSha512Hash(
    utf8.encode(phrase),
    utf8.encode(''),
  );

  // 2. seed = PBKDF2-SHA512(key=entropy, salt='TON default seed', 100000)[0:32]
  final seed = QuickCrypto.pbkdf2Sha512DeriveKey(
    password: entropy,
    salt: utf8.encode('TON default seed'),
    iterations: 100000,
    dklen: 32,
  );

  // 3. Ed25519 → V4R2 地址（V4 账户哈希主网/测试网相同，编码旗不同）
  final pub = ED25519PrivateKey.fromBytes(seed).publicKey.toBytes();
  print('seed: ${BytesUtils.toHexString(seed)}');
  print('pub:  ${BytesUtils.toHexString(pub)}');
  final aMain = WalletV4.create(
    publicKey: pub,
    workchain: TonWorkChain.basechain,
    chainId: TonChainId.mainnet,
  ).address;
  final aTest = WalletV4.create(
    publicKey: pub,
    workchain: TonWorkChain.basechain,
    chainId: TonChainId.testnet,
  ).address;
  final kq = TonAddress(aTest.address, ovverideBounceable: true).toString();
  print('V4R2 kQ: $kq');
  print(kq == benchmark ? 'PASS: matches benchmark' : 'FAIL: != $benchmark');
}

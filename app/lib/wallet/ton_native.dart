/// TON 原生助记词（wallet.ton.org / Tonkeeper / acton 同源）的校验与
/// 密钥派生（2026-12-13，并列账户方案阶段 1）。
///
/// 权威算法（toncenter/tonweb-mnemonic，已用基准地址实测验证）：
/// 1. entropy = HMAC-SHA512(key=助记词短语(小写、单空格连接),
///    message=password(空串))
/// 2. basic seed 校验：PBKDF2-SHA512(key=entropy,
///    salt='TON seed version', 390 轮) 首字节 == 0
/// 3. Ed25519 种子 = PBKDF2-SHA512(key=entropy,
///    salt='TON default seed', 100000 轮) 前 32 字节
///
/// 注意：TON 原生助记词的词表/校验和与 BIP39 不同，两套助记词互不兼容；
/// 同一份词在 dawn 的 SLIP-0010 路径与 TON 原生路径下派生的是不同私钥。
library;

import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart';

/// 校验是否合法的 TON 原生 basic-seed 助记词（24 词，无密码）。
/// BIP39 助记词在此校验下返回 false（两套格式互斥）。
bool isTonNativeMnemonic(String mnemonic) {
  // TON 原生 basic seed 固定 24 词（tonweb 同款校验，2026-12-13 评审 P1）：
  // 少了这条，12/15/18/21 词的串也有 1/256 概率通过 basic seed 检查，
  // 会被建成本地能用的 TON 账户，但在 wallet.ton.org 无法恢复。
  if (_words(mnemonic).length != 24) return false;
  final entropy = _tonEntropy(mnemonic);
  final version = QuickCrypto.pbkdf2Sha512DeriveKey(
    password: entropy,
    salt: utf8.encode('TON seed version'),
    iterations: 390,
    dklen: 2,
  );
  return version[0] == 0;
}

/// TON 原生助记词 → Ed25519 种子（32 字节，即 Ed25519 私钥）。
/// 助记词不是合法的 TON 原生 basic-seed 时抛 [FormatException]。
List<int> deriveTonNativeSeed(String mnemonic) {
  if (!isTonNativeMnemonic(mnemonic)) {
    throw const FormatException('not a TON native basic-seed mnemonic');
  }
  return QuickCrypto.pbkdf2Sha512DeriveKey(
    password: _tonEntropy(mnemonic),
    salt: utf8.encode('TON default seed'),
    iterations: 100000,
    dklen: 32,
  );
}

/// 归一化：换行/制表/连续空格 → 单空格，并转小写（粘贴常带这些空白）。
String _normalize(String mnemonic) =>
    mnemonic.split(RegExp(r'\s+')).join(' ').trim().toLowerCase();

/// 归一化后按空格切词（空串得到空列表，方便数词数）。
List<String> _words(String mnemonic) =>
    _normalize(mnemonic).split(' ').where((word) => word.isNotEmpty).toList();

/// 助记词 → 64 字节 entropy：HMAC-SHA512，**助记词短语是 key**，
/// password 是 message（无密码 = 空串）。
List<int> _tonEntropy(String mnemonic) => QuickCrypto.hmacSha512Hash(
      utf8.encode(_normalize(mnemonic)),
      utf8.encode(''),
    );

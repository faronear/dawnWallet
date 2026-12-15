/// 私钥导入（2026-12-15，仿 TON 原生并列账户方案）：纯识别/校验/归一化。
///
/// 32 字节 secp256k1 私钥（MetaMask hex 或 BTC 压缩 WIF）与 BTC 用的是同一条
/// 曲线、同一个标量，所以导入后能同时派生 EVM 与 BTC 地址；TON 是 Ed25519，
/// 与这把 key 没有数学关联，故不显示（见 aimemo/20261209_privateKeyImport）。
///
/// WIF 只收压缩格式（K/L/c）：解出标量后归一化成 hex 走同一套派生；未压缩
/// WIF（5/9）的 Legacy 地址来自非压缩公钥、与本项目压缩派生不同，先拒绝，
/// 由调用方给出明确错误，不静默导入成错误地址。
///
/// 本文件只做纯计算、不碰存储与网络，和 [ton_native.dart] 同级。
library;

import 'package:blockchain_utils/blockchain_utils.dart';

/// 自动识别用的 hex 形状：可选的 0x/0X 前缀 + 64 位十六进制。
///
/// BIP39 助记词是空格分隔的英文单词，不可能匹配这条正则，所以导入页
/// 可以先识别私钥、再回落原助记词流程；带空格/换行的 hex 不会被悄悄
/// 「修正」——形状都不匹配，直接按助记词校验并报错。
final RegExp rawPrivateKeyPattern = RegExp(r'^(0[xX])?[0-9a-fA-F]{64}$');

/// secp256k1 曲线阶 n：合法标量必须落在 [1, n-1]。
final BigInt secp256k1CurveOrder = BigInt.parse(
  'fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141',
  radix: 16,
);

/// 输入看起来是不是一条 32 字节 hex 私钥（只判形状，不判标量范围）。
bool isRawPrivateKey(String input) =>
    rawPrivateKeyPattern.hasMatch(input.trim());

/// 归一化为不带 0x 的 64 位小写 hex：存账户 / 查重 / 缓存键都用它。
String normalizePrivateKeyHex(String input) {
  final trimmed = input.trim();
  final hex = (trimmed.startsWith('0x') || trimmed.startsWith('0X'))
      ? trimmed.substring(2)
      : trimmed;
  return hex.toLowerCase();
}

/// 标量合法性：非 0 且小于曲线阶。形状不合法也返回 false。
bool isValidPrivateKeyScalar(String input) {
  if (!isRawPrivateKey(input)) return false;
  final value = BigInt.parse(normalizePrivateKeyHex(input), radix: 16);
  return value > BigInt.zero && value < secp256k1CurveOrder;
}

/// 看起来像不像 WIF（Base58Check 私钥）：主网 `5/K/L`（0x80）、测试网
/// `9/c`（0xef），长度 51（未压缩）或 52（压缩）。仅用于「形状像但解不
/// 出来时报私钥错误」，真正解码仍以 [decodeWifPrivateKey] 为准。
final RegExp wifPattern = RegExp(r'^[5KL9c][1-9A-HJ-NP-Za-km-z]{50,51}$');

bool isWifLike(String input) => wifPattern.hasMatch(input.trim());

/// 解码后的 WIF：私钥标量（规范 hex）+ 压缩标记 + 网络版本。
class DecodedWifKey {
  const DecodedWifKey({
    required this.hex,
    required this.compressed,
    required this.testnet,
  });

  /// 规范化后的 64 位小写 hex（不带 0x）。
  final String hex;

  /// true = 压缩公钥 WIF（K/L/c）；false = 未压缩（5/9）。
  final bool compressed;

  /// true = 测试网版本字节 0xef（c/9）；false = 主网 0x80（K/L/5）。
  final bool testnet;
}

/// 解码 WIF 私钥；不是合法 WIF / 校验和错 / 标量越界返回 null。
/// 主网与测试网两个版本字节都接受：同一个标量在 dawn 同时用于主网与
/// 测试网卡片，版本前缀不改变账户归属。
DecodedWifKey? decodeWifPrivateKey(String input) {
  final wif = input.trim();
  if (wif.isEmpty) return null;
  for (final version in const [0x80, 0xef]) {
    try {
      final decoded = WifDecoder.decode(wif, netVer: [version]);
      final hex = normalizePrivateKeyHex(decoded.$1.toHex());
      if (!isValidPrivateKeyScalar(hex)) continue;
      return DecodedWifKey(
        hex: hex,
        compressed: decoded.$2.isCompressed,
        testnet: version == 0xef,
      );
    } catch (_) {
      // 换下一个版本再试；都失败返回 null
    }
  }
  return null;
}

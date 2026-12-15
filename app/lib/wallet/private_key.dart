/// 私钥导入（2026-12-15，仿 TON 原生并列账户方案）：纯识别/校验/归一化。
///
/// 32 字节 secp256k1 私钥（MetaMask 导出的那种）与 BTC 用的是同一条曲线、
/// 同一个标量，所以导入后能同时派生 EVM 与 BTC 地址；TON 是 Ed25519，
/// 与这把 key 没有数学关联，故不显示（见 aimemo/20261209_privateKeyImport）。
///
/// 本文件只做纯计算、不碰存储与网络，和 [ton_native.dart] 同级。
library;

/// 自动识别用的 hex 形状：可选的 0x 前缀 + 64 位十六进制。
///
/// BIP39 助记词是空格分隔的英文单词，不可能匹配这条正则，所以导入页
/// 可以先识别私钥、再回落原助记词流程；带空格/换行的 hex 不会被悄悄
/// 「修正」——形状都不匹配，直接按助记词校验并报错。
final RegExp rawPrivateKeyPattern = RegExp(r'^(0x)?[0-9a-fA-F]{64}$');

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
  final hex = trimmed.startsWith('0x') ? trimmed.substring(2) : trimmed;
  return hex.toLowerCase();
}

/// 标量合法性：非 0 且小于曲线阶。形状不合法也返回 false。
bool isValidPrivateKeyScalar(String input) {
  if (!isRawPrivateKey(input)) return false;
  final value = BigInt.parse(normalizePrivateKeyHex(input), radix: 16);
  return value > BigInt.zero && value < secp256k1CurveOrder;
}

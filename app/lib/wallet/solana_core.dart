/// Solana 纯计算核心：常量、密钥/地址派生、地址校验、金额换算（2026-12-26）。
///
/// 不碰网络与存储，供 wallet_core 的同步派生、watch_address 识别、
/// recipient_address 校验与 solana_client 的 RPC/签名层共用。
library;

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:solana/base58.dart' show base58encode;
import 'package:solana/solana.dart' as sol;

import 'wallet_coin_store.dart' show formatTokenAmount;

/// Solana 的 SLIP-44 coin type（Phantom/Solflare 同款）。
const int solanaCoinType = 501;

/// SOL 精度 9 位（lamports）。
const int solanaDecimals = 9;
const int solanaLamportsPerSol = 1000000000;

/// 每签名基础费（5000 lamports = 0.000005 SOL）；50% 销毁、50% 归验证者。
const int solanaBaseFeeLamports = 5000;

/// SPL ATA 账户（165 字节）一次性 rent 押金的保守上限，供同步 UI 校验用。
/// 2026-10 SIMD-0437 降费后主网实测约 1,488,440 lamports，这里保留旧费率的
/// 2,039,280 作上界，宁可略保守也不误放；精确值应以
/// SolanaRpcClient.getMinimumBalanceForRentExemption(165) 现查为准。
const int solanaAtaRentEstimateLamports = 2039280;

/// 同步派生 Solana 32 字节 Ed25519 私钥（SLIP-0010 `m/44'/501'/<index>'/0'`）。
/// 与 `Ed25519HDKeyPair.fromMnemonic(mnemonic, account: index, change: 0)` 同址。
List<int> deriveSolanaPrivateKeyBytesFromSeed(
  List<int> seed, {
  int index = 0,
}) {
  final master = Bip32Slip10Ed25519.fromSeed(seed);
  final key = master.derivePath("m/44'/$solanaCoinType'/$index'/0'");
  return List<int>.from(key.privateKey.toBytes());
}

/// 由 32 字节 Ed25519 私钥算 base58 地址。
String solanaAddressFromPrivateKeyBytes(List<int> privateKey) {
  final publicKey = ED25519PrivateKey.fromBytes(privateKey).publicKey.toBytes();
  return base58encode(publicKey);
}

/// 是否是合法的 Solana 公钥（base58 解码恰好 32 字节）。
/// 与 BTC legacy base58check 不冲突（后者解码 25 字节且带校验和）。
bool isValidSolanaAddress(String address) =>
    sol.Ed25519HDPublicKey.isValidFromBase58(address.trim());

/// lamports → 显示串（与 formatTokenAmount 同口径：截断 6 位小数、去尾零）。
String lamportsToSolString(int lamports) =>
    formatTokenAmount(BigInt.from(lamports), solanaDecimals);

/// 显示串 → lamports（小数位超过 9 抛 FormatException）。
BigInt parseSolAmountToLamports(String input) {
  final text = input.trim();
  final parts = text.split('.');
  if (parts.length > 2) throw const FormatException('too many dots');
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac =
      (parts.length == 2 ? parts[1] : '').padRight(solanaDecimals, '0');
  if (parts.length == 2 && parts[1].length > solanaDecimals) {
    throw const FormatException('too many fraction digits');
  }
  return BigInt.parse('$whole$frac');
}

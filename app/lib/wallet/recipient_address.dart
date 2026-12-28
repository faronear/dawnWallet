/// 收款地址合法性校验（老板 2026-12-25）：与发送路径共用同一套解析，
/// 纯本地 CPU、无网络/DB；供转账表单实时联动 _canSend 与延迟标红。
library;

import 'package:ton_dart/ton_dart.dart';
import 'package:wallet/wallet.dart' show EthereumAddress;

import 'btc_client.dart' show isValidBtcRecipient;
import 'solana_core.dart' show isValidSolanaAddress;
import 'wallet_coin_store.dart' show WalletCoin, isTestnetChain;

bool isValidRecipientAddress(String raw, WalletCoin coin) {
  final address = raw.trim();
  if (address.isEmpty) return false;
  if (coin.chain == 'bitcoin' || coin.chain == 'bitcoin-testnet') {
    return isValidBtcRecipient(address, testnet: isTestnetChain(coin.chain));
  }
  if (coin.chain == 'ton' || coin.chain == 'ton-testnet') {
    try {
      TonAddress(address);
      return true;
    } catch (_) {
      return false;
    }
  }
  if (coin.chain.startsWith('solana')) return isValidSolanaAddress(address);
  // EVM 系（ethereum / sepolia / 其余自定义 EVM 链）：`0x` 可选（老板
  // 2026-12-28，与观察地址识别口径一致）；底层 EthereumAddress.fromHex
  // 本身接受带或不带 0x，发送链路无需补前缀
  if (!RegExp(r'^(?:0x)?[0-9a-fA-F]{40}$').hasMatch(address)) return false;
  try {
    EthereumAddress.fromHex(address);
    return true;
  } catch (_) {
    return false;
  }
}

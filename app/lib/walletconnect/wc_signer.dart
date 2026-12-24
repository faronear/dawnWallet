/// WalletConnect dApp 请求的本地签名与广播（老板 2026-12-24 M2/M3）。
///
/// 私钥只在内存中经 [wcEvmWallet] 派生一次，不落盘、不进日志；
/// 所有请求都必须先经过用户审批弹层（+ PIN 门禁）才允许调到这里。
library;

import 'package:wallet/wallet.dart' show EthereumAddress;

import '../wallet/rpc_client.dart' show rpcClientForChain;
import '../wallet/wallet_store.dart' show WalletAccount;
import 'wc_models.dart' show WcSupportedChain, wcEvmWallet;
import 'wc_request_models.dart'
    show WcTxInfo, wcEncodeHex, wcHexToBytes;

/// EIP-191 `personal_sign`：`"\x19Ethereum Signed Message:\n" + len + message`。
/// 不传 chainId，使签名 v 固定为 27/28（EIP-191 标准，不能带 EIP-155 链 ID）。
Future<String> wcSignPersonalMessage(
  WalletAccount account,
  String messageHex,
) async {
  final bytes = wcHexToBytes('0x$messageHex');
  if (bytes == null) throw const FormatException('Invalid personal_sign message');
  final wallet = wcEvmWallet(account);
  final signature = wallet.privateKey.signPersonalMessageToUint8List(bytes);
  return '0x${wcEncodeHex(signature)}';
}

/// 按 dApp 的 `eth_sendTransaction` 参数签名并广播，返回交易 hash。
Future<String> wcSendTransaction(
  WalletAccount account,
  WcSupportedChain chain,
  WcTxInfo tx,
) async {
  final wallet = wcEvmWallet(account);
  final rpc = rpcClientForChain(chain.coinKey);
  return rpc.sendWcTransaction(
    wallet: wallet,
    to: tx.to == null ? null : EthereumAddress.fromHex(tx.to!),
    valueWei: tx.valueWei,
    data: wcHexToBytes('0x${tx.dataHex}'),
    gasLimit: tx.gasLimit,
    gasPriceWei: tx.gasPriceWei,
    maxFeePerGasWei: tx.maxFeePerGasWei,
    maxPriorityFeePerGasWei: tx.maxPriorityFeePerGasWei,
    nonce: tx.nonce,
  );
}

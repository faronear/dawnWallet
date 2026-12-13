/// 以太坊 RPC 客户端封装（2026-12-03，阶段1）。
///
/// 职责：查余额、取 nonce、gas 估算、签名并广播转账（EIP-155 由 web3dart 内建）。
/// 持久化与派生不在这里（见 wallet_store / wallet_core）。
///
/// RPC 端点来源：MVP 用免费匿名公共端点（顺序即优先级）；测试/自建传 [rpcUrl] 覆盖。
library;

import 'dart:math' show Random;

import 'package:http/http.dart' show Client;
import 'package:wallet/wallet.dart' show EthereumAddress, EtherAmount;
import 'package:web3dart/web3dart.dart' as eth;

import 'wallet_core.dart';

/// MVP 默认公共 RPC（匿名、免 key）。
const List<String> defaultEthereumRpcs = [
  'https://ethereum-rpc.publicnode.com',
  'https://eth.llamarpc.com',
  'https://cloudflare-eth.com',
];

/// Alchemy API key（编译期烘入，来自 --dart-define-from-file=localConfig.*.json
/// 的 APIKEY_ALCHEMY，老板 2026-12-13）。非空时该链直接走 Alchemy——
/// 免费档 30M CU/月 + 300 CU/s，远高于匿名公共端点。
/// key 属机密，不硬编码、不入 git（localConfig.*.json 已 gitignore）。
const String kAlchemyApiKey = String.fromEnvironment('APIKEY_ALCHEMY');

/// Alchemy 端点的子域与我们的 chain 名不是一一对应（2026-12-13 评审 P0：
/// 用 `$network.g.alchemy.com` 直拼时 mainnet/sepolia/polygon 三个子域
/// 根本不存在，实测 TLS 握手失败 → 配了 key 反而三条链全挂）。
/// 这张表就是唯一真相，新增链只在此登记。
const Map<String, String> _alchemySubdomains = {
  'mainnet': 'eth-mainnet',
  'sepolia': 'eth-sepolia',
  'polygon': 'polygon-mainnet',
  'polygon-amoy': 'polygon-amoy',
};

/// Alchemy 按 chain 注入端点：key 未配置或该链未登记返回 null（调用方原样
/// 用公共端点）。
String? alchemyRpcUrl(String network) {
  final subdomain = _alchemySubdomains[network];
  if (kAlchemyApiKey.isEmpty || subdomain == null) return null;
  return 'https://$subdomain.g.alchemy.com/v2/$kAlchemyApiKey';
}

/// Sepolia 测试网公共 RPC（匿名、免 key；顺序即优先级）。
const List<String> sepoliaRpcs = [
  'https://ethereum-sepolia-rpc.publicnode.com',
  'https://rpc.sepolia.org',
  'https://sepolia.gateway.tenderly.co',
];

/// Polygon 主网公共 RPC（匿名、免 key；顺序即优先级）。
/// 2026-12-06 实测：polygon-rpc.com 已死（403 + 非标准 error 响应会让
/// web3dart 的 JsonRPC.call 抛类型错误）、ankr 需授权、llamarpc 无响应——
/// 只留实测可用的端点。
const List<String> polygonRpcs = [
  'https://polygon-bor-rpc.publicnode.com',
  'https://1rpc.io/matic',
];

/// Polygon Amoy 测试网公共 RPC（匿名、免 key；顺序即优先级）。
/// 2026-12-06 实测：rpc-amoy.polygon.technology 在本机代理环境握手失败，
/// publicnode 稳定可用，打头。
const List<String> polygonAmoyRpcs = [
  'https://polygon-amoy-bor-rpc.publicnode.com',
  'https://rpc-amoy.polygon.technology',
];

/// 以太坊主网 chain id（EIP-155 签名重放保护用）。
const int ethereumMainnetChainId = 1;

/// Sepolia 测试网 chain id（签名重放保护用）。
const int sepoliaChainId = 11155111;

/// Polygon 主网 chain id（签名重放保护用）。
const int polygonChainId = 137;

/// Polygon Amoy 测试网 chain id（签名重放保护用）。
const int polygonAmoyChainId = 80002;

/// 按链名构造 [EthRpcClient]：选对 RPC 端点与 chainId
/// （主网/sepolia/polygon/polygon-amoy）。
///
/// 配了 Alchemy key 时直接用它（免费档 30M CU/月，见 [alchemyRpcUrl]）。
/// 注意：目前**没有**公共端点回落——端点挂了调用方就失败，回落待做。
/// 未知链回退主网（调用方应先拦掉未上线链）。转账签名必须带对的 chainId，
/// 否则主网签名广播到测试网（或反之）会被节点拒绝。
EthRpcClient rpcClientForChain(String chain) {
  switch (chain) {
    case 'sepolia':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('sepolia') ?? sepoliaRpcs.first,
        chainId: sepoliaChainId,
      );
    case 'polygon':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('polygon') ?? polygonRpcs.first,
        chainId: polygonChainId,
      );
    case 'polygon-amoy':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('polygon-amoy') ?? polygonAmoyRpcs.first,
        chainId: polygonAmoyChainId,
      );
    default:
      return EthRpcClient(rpcUrl: alchemyRpcUrl('mainnet')); // 主网默认
  }
}

/// ERC-20 最小 ABI（balanceOf / decimals / symbol / transfer）。
const String erc20AbiJson =
    '[{"constant":true,"inputs":[{"name":"account","type":"address"}],'
    '"name":"balanceOf","outputs":[{"name":"","type":"uint256"}],'
    '"payable":false,"stateMutability":"view","type":"function"},'
    '{"constant":true,"inputs":[],"name":"decimals","outputs":'
    '[{"name":"","type":"uint8"}],"payable":false,"stateMutability":"view",'
    '"type":"function"},{"constant":true,"inputs":[],"name":"symbol",'
    '"outputs":[{"name":"","type":"string"}],"payable":false,'
    '"stateMutability":"view","type":"function"},{"constant":false,'
    '"inputs":[{"name":"to","type":"address"},{"name":"amount","type":"uint256"}],'
    '"name":"transfer","outputs":[{"name":"","type":"bool"}],"payable":false,'
    '"stateMutability":"nonpayable","type":"function"}]';

class EthRpcClient {
  EthRpcClient({String? rpcUrl, this.chainId = ethereumMainnetChainId})
      : _client = eth.Web3Client(
          rpcUrl ?? defaultEthereumRpcs.first,
          Client(),
        );

  final eth.Web3Client _client;
  final int chainId;

  /// 余额。
  Future<EtherAmount> getBalance(String addressHex) {
    return _client.getBalance(EthereumAddress.fromHex(addressHex));
  }

  /// 交易计数（nonce = 该地址已发出的交易数，取 pending 含未上链交易）。
  Future<int> getTransactionCount(String addressHex) {
    return _client.getTransactionCount(
      EthereumAddress.fromHex(addressHex),
      atBlock: eth.BlockNum.pending(),
    );
  }

  /// 当前 gas 价格。
  Future<EtherAmount> getGasPrice() => _client.getGasPrice();

  /// 签名并发送 ETH 转账。返回 tx hash。
  ///
  /// [wallet] 出自 wallet_core.deriveEthereumCredentials；[toHex] 收款地址；
  /// [amountWei] 转账金额（wei，整数避免浮点误差）；[gasLimit] 留空按 21000
  /// （标准 ETH 转账；合约调用由调用方传实际估算值）。
  Future<String> sendTransfer({
    required EthWallet wallet,
    required String toHex, // with0x 形式
    required BigInt amountWei,
    BigInt? gasLimit,
  }) async {
    final nonce = await getTransactionCount(wallet.address.with0x);
    final gasPrice = await getGasPrice();
    final tx = eth.Transaction(
      to: EthereumAddress.fromHex(toHex),
      value: EtherAmount.inWei(amountWei),
      gasPrice: gasPrice,
      maxGas: gasLimit?.toInt() ?? 21000,
      nonce: nonce,
    );
    return _client.sendTransaction(wallet.privateKey, tx, chainId: chainId);
  }

  /// 等待交易回执；null = 节点尚未见该交易（轮询由调用方控制节奏）。
  Future<dynamic> waitForReceipt(String hash) {
    return _client.getTransactionReceipt(hash);
  }

  /// ERC-20 合约句柄（[contractHex] 合约地址，with0x 形式）。
  eth.DeployedContract _erc20Contract(String contractHex) {
    final address = EthereumAddress.fromHex(contractHex);
    return eth.DeployedContract(
        eth.ContractAbi.fromJson(erc20AbiJson, 'ERC20'), address);
  }

  /// 代币 symbol（合约读取）。
  Future<String> getTokenSymbol(String contractHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _client.call(
        contract: contract, function: contract.function('symbol'), params: []);
    return result.first as String;
  }

  /// 代币 name（合约读取）；部分老合约未实现 name()，失败返回 null。
  Future<String?> getTokenName(String contractHex) async {
    try {
      final contract = _erc20Contract(contractHex);
      final result = await _client.call(
          contract: contract, function: contract.function('name'), params: []);
      final name = result.first as String;
      return name.isEmpty ? null : name;
    } catch (_) {
      return null; // name() 缺失或 revert 不是错误，symbol 才是必需项
    }
  }

  /// 代币 decimals（合约读取）。
  Future<int> getTokenDecimals(String contractHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _client.call(
        contract: contract,
        function: contract.function('decimals'),
        params: []);
    return (result.first as BigInt).toInt();
  }

  /// 代币余额（最小单位，BigInt；展示时按 decimals 换算）。
  Future<BigInt> getTokenBalance(String contractHex, String addressHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _client.call(
        contract: contract,
        function: contract.function('balanceOf'),
        params: [EthereumAddress.fromHex(addressHex)]);
    return result.first as BigInt;
  }

  /// 签名并发送 ERC-20 转账（合约 transfer 调用）。返回 tx hash。
  ///
  /// [amount] 为代币最小单位（amountToken × 10^decimals）。
  Future<String> sendTokenTransfer({
    required EthWallet wallet,
    required String contractHex,
    required String toHex,
    required BigInt amount,
  }) async {
    final contract = _erc20Contract(contractHex);
    final nonce = await getTransactionCount(wallet.address.with0x);
    final gasPrice = await getGasPrice();
    final tx = eth.Transaction.callContract(
      contract: contract,
      function: contract.function('transfer'),
      parameters: [EthereumAddress.fromHex(toHex), amount],
      gasPrice: gasPrice,
      nonce: nonce,
    );
    return _client.sendTransaction(wallet.privateKey, tx, chainId: chainId);
  }

  void dispose() => _client.dispose();
}

/// wei ↔ ether 换算（1 ether = 10^18 wei）。
extension WeiFormatting on BigInt {
  /// 显示用小数字符串（ether），截断到 [fractionDigits] 位（不四舍五入，钱包惯例），
  /// 小数末尾的 0 省略不显示（老板 2026-12-09：1.100000 → 1.1；整数则不带小数点）。
  String toEtherString({int fractionDigits = 6}) {
    final weiPerEther = BigInt.from(10).pow(18);
    final whole = this ~/ weiPerEther;
    final frac =
        (this % weiPerEther) * BigInt.from(10).pow(fractionDigits) ~/
            weiPerEther;
    var fracStr = frac.toString().padLeft(fractionDigits, '0');
    fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
    return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
  }

  /// ether 字符串 → wei（输入错误抛 FormatException，UI 层捕获提示）。
  static BigInt fromEtherString(String ether) {
    final trimmed = ether.trim();
    if (trimmed.isEmpty) throw const FormatException('empty amount');
    final parts = trimmed.split('.');
    if (parts.length > 2) throw const FormatException('too many dots');
    final whole = parts[0].isEmpty ? '0' : parts[0];
    if (whole.startsWith('-') || int.tryParse(whole) == null && whole != '0') {
      // 负号/非数字交由 BigInt.parse 抛 FormatException
    }
    final frac = (parts.length == 2 ? parts[1] : '').padRight(18, '0');
    if (parts.length == 2 && parts[1].length > 18) {
      throw const FormatException('too many fraction digits');
    }
    return BigInt.parse('$whole$frac');
  }
}

// 保持 Random 引用（createRandom 场景将来用）
// ignore: unused_element
final Random _unusedRandom = Random.secure();

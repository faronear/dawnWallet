/// WalletConnect（EVM-only）归一化模型与纯函数（老板 2026-12-24 M1）。
///
/// 业务层只认本文件的链/账户/命名空间口径，不认识 Reown 的会话类型；
/// 与 `price_provider.dart` 同款归一层思路，将来换实现不动 UI。
library;

import 'package:reown_walletkit/reown_walletkit.dart'
    show Namespace, RequiredNamespace;

import '../wallet/wallet_coin_store.dart' show WalletCoin;
import '../wallet/wallet_core.dart' show deriveEthereumAddressMemo;
import '../wallet/wallet_store.dart' show WalletAccount;

/// Reown Dashboard 项目 ID（编译期注入，localConfig.*.json 的
/// WALLETCONNECT_PROJECTID）。它是客户端公开标识，不是私钥，但仍不进 git。
const String kWcProjectId = String.fromEnvironment('WALLETCONNECT_PROJECTID');

/// 本期只支持这 4 条 EVM 链（与 wallet_coin_store.dart 的 isEvmChain 对齐）。
class WcSupportedChain {
  const WcSupportedChain({
    required this.caip2,
    required this.chainId,
    required this.coinKey,
    required this.label,
  });

  final String caip2;
  final String chainId;
  final String coinKey;
  final String label;
}

const List<WcSupportedChain> kWcSupportedChains = [
  WcSupportedChain(
    caip2: 'eip155:1',
    chainId: '1',
    coinKey: 'ethereum',
    label: 'Ethereum',
  ),
  WcSupportedChain(
    caip2: 'eip155:137',
    chainId: '137',
    coinKey: 'polygon',
    label: 'Polygon',
  ),
  WcSupportedChain(
    caip2: 'eip155:11155111',
    chainId: '11155111',
    coinKey: 'sepolia',
    label: 'Sepolia',
  ),
  WcSupportedChain(
    caip2: 'eip155:80002',
    chainId: '80002',
    coinKey: 'polygon-amoy',
    label: 'Polygon Amoy',
  ),
];

/// M1 声明的方法/事件；M2/M3 在此扩展，未实现的方法一律不在白名单里。
const List<String> kWcEvmMethods = [
  'personal_sign',
  'eth_signTypedData_v4',
  'eth_sendTransaction',
  'eth_chainId',
];
const List<String> kWcEvmEvents = ['chainChanged', 'accountsChanged'];

WcSupportedChain? wcChainForCoin(WalletCoin coin) {
  for (final chain in kWcSupportedChains) {
    if (chain.coinKey == coin.chain) return chain;
  }
  return null;
}

/// 解析 `wc:` 配对 URI（v2 形如 `wc:<topic>@2?relay-protocol=irn&symKey=<hex>`）；
/// 非法 scheme / 缺 topic 或密钥一律返回 null。
Uri? parseWcUri(String raw) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith('wc:')) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.scheme != 'wc') return null;
  final target = uri.host.isNotEmpty ? uri.host : uri.path;
  if (target.isEmpty || !target.contains('@')) return null;
  final params = uri.queryParameters;
  if (!params.containsKey('symKey') && !params.containsKey('key')) return null;
  return uri;
}

/// 当前账户的 EVM 地址（与币种弹层同源：BIP39 index 0）。
String wcEvmAddress(WalletAccount account) =>
    deriveEthereumAddressMemo(account.mnemonic, index: 0);

/// CAIP-10 账户（`eip155:1:0x...`）。
String wcCaip10Account(WalletAccount account, WcSupportedChain chain) =>
    '${chain.caip2}:${wcEvmAddress(account)}';

/// 批准连接时构造 `eip155` 命名空间：链、方法、事件全部取「dApp 要求 ∩ 本钱包支持」。
/// 只支持 eip155；若 dApp 要求其它命名空间则由调用方直接拒绝。
Map<String, Namespace> buildWcApproveNamespaces({
  required Map<String, RequiredNamespace> requiredNamespaces,
  required WalletAccount account,
}) {
  final required = requiredNamespaces['eip155'];
  if (required == null) return const {};

  final requestedChains = required.chains ?? const <String>[];
  final supportedCaip2 = kWcSupportedChains.map((c) => c.caip2).toSet();
  final chains = requestedChains
      .where((c) => supportedCaip2.contains(c))
      .toList(growable: false);
  if (chains.isEmpty) return const {};

  final methods = required.methods
      .where(kWcEvmMethods.contains)
      .toList(growable: false);
  final events = required.events
      .where(kWcEvmEvents.contains)
      .toList(growable: false);
  final accounts = <String>[];
  for (final chain in kWcSupportedChains) {
    if (chains.contains(chain.caip2)) {
      accounts.add(wcCaip10Account(account, chain));
    }
  }
  return {
    'eip155': Namespace(
      chains: chains,
      accounts: accounts,
      methods: methods,
      events: events,
    ),
  };
}

/// dApp 提案的展示模型（归一化后交给 UI，不直接持有 ProposalData）。
class WcProposalInfo {
  const WcProposalInfo({
    required this.id,
    required this.name,
    required this.description,
    required this.url,
    required this.icons,
    required this.chains,
    required this.methods,
    required this.events,
    required this.verifyState,
    required this.verifyUrl,
  });

  final int id;
  final String name;
  final String description;
  final String url;
  final List<String> icons;

  /// 请求的 CAIP-2 链（原始值，UI 可用于提示不支持的链）。
  final List<String> chains;
  final List<String> methods;
  final List<String> events;

  /// Verify API 结果（VALID / INVALID / UNKNOWN），null = 未提供。
  final String? verifyState;
  final String? verifyUrl;

  bool get hasUnsupportedChain =>
      chains.any((c) => !kWcSupportedChains.any((s) => s.caip2 == c));

  bool get hasUnsupportedMethod =>
      methods.any((m) => !kWcEvmMethods.contains(m));
}

/// 活跃会话的展示模型。
class WcSessionInfo {
  const WcSessionInfo({
    required this.topic,
    required this.name,
    required this.url,
    required this.icons,
    required this.chains,
    required this.accounts,
    required this.expiry,
  });

  final String topic;
  final String name;
  final String url;
  final List<String> icons;
  final List<String> chains;
  final List<String> accounts;
  final int expiry;

  DateTime get expiryTime =>
      DateTime.fromMillisecondsSinceEpoch(expiry * 1000);
}

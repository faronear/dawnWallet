/// WalletConnect（EVM-only）归一化模型与纯函数（老板 2026-12-24 M1）。
///
/// 业务层只认本文件的链/账户/命名空间口径，不认识 Reown 的会话类型；
/// 与 `price_provider.dart` 同款归一层思路，将来换实现不动 UI。
library;

import 'package:reown_walletkit/reown_walletkit.dart'
    show Namespace, RequiredNamespace;

import '../wallet/wallet_coin_store.dart' show WalletCoin, WalletCoinStore;
import '../wallet/wallet_core.dart'
    show
        deriveEthereumAddressMemo,
        deriveEthereumAddressFromKeyHex,
        deriveEthereumCredentials,
        ethWalletFromKeyHex,
        EthWallet;
import '../wallet/wallet_store.dart'
    show WalletAccount, WalletStore, isPrivateKeyAccount, isWatchOnlyAccount;

/// Reown Dashboard 项目 ID（编译期注入，localConfig.*.json 的
/// WALLETCONNECT_PROJECTID）。它是客户端公开标识，不是私钥，但仍不进 git。
const String kWcProjectId = String.fromEnvironment('WALLETCONNECT_PROJECTID');

/// 本期只支持这 5 条 EVM 链（与 wallet_coin_store.dart 的 isEvmChain 对齐）。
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
    caip2: 'eip155:56',
    chainId: '56',
    coinKey: 'bsc',
    label: 'BNB Smart Chain',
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

/// 声明的方法/事件；未实现的方法一律不在白名单里（不向 dApp 虚假声明能力）。
/// `personal_sign` / `eth_sendTransaction` 需用户审批，`eth_chainId` 只读自动答复。
const List<String> kWcEvmMethods = [
  'personal_sign',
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

WcSupportedChain? wcChainForCaip2(String caip2) {
  for (final chain in kWcSupportedChains) {
    if (chain.caip2 == caip2) return chain;
  }
  return null;
}

/// 当前账户的 EVM 签名凭据（兼容 BIP39 与私钥导入账户）。
/// 观察账户无凭据，任何签名路径都必须先排除它（见 wcCurrentAccount）。
EthWallet wcEvmWallet(WalletAccount account) {
  if (isWatchOnlyAccount(account)) {
    throw StateError('Watch-only account cannot sign');
  }
  return isPrivateKeyAccount(account)
      ? ethWalletFromKeyHex(account.mnemonic)
      : deriveEthereumCredentials(account.mnemonic);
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

/// 当前账户的 EVM 地址（与币种弹层同源：BIP39 index 0 / 私钥导入）。
/// 观察账户无签名凭据，WalletConnect 全链路都必须先排除它——此处不再
/// 返回脏值（BTC/TON 地址会被拼成错误 CAIP-10），与 [wcEvmWallet] 同口径
/// 抛错兜底（评审 2026-12-26）。
String wcEvmAddress(WalletAccount account) {
  if (isWatchOnlyAccount(account)) {
    throw StateError('Watch-only account cannot sign');
  }
  return isPrivateKeyAccount(account)
      ? deriveEthereumAddressFromKeyHex(account.mnemonic)
      : deriveEthereumAddressMemo(account.mnemonic, index: 0);
}

/// CAIP-10 账户（`eip155:1:0x...`）。
String wcCaip10Account(WalletAccount account, WcSupportedChain chain) =>
    '${chain.caip2}:${wcEvmAddress(account)}';

/// 当前资产页使用的钱包账户：以持久化的「上次使用的钱包」为准，
/// 缺省或已删除时回退第一个账户。WalletConnect 的提案审批、会话请求审批
/// 与扫码入口统一走这里，避免切换钱包后仍绑定到列表第一个账户（2026-12-24）。
Future<WalletAccount?> wcCurrentAccount() async {
  final accounts = await WalletStore.loadAccounts();
  // 观察账户没有签名凭据：WalletConnect 绝不能绑定到它（2026-12-25）
  final signable = accounts.values
      .where((a) => !isWatchOnlyAccount(a))
      .toList();
  if (signable.isEmpty) return null;
  final lastId = await WalletCoinStore.loadLastAccountId();
  if (lastId != null) {
    for (final account in signable) {
      if (account.id == lastId) return account;
    }
  }
  return signable.first;
}

/// 按 EVM 地址反查本地钱包账户（兼容 BIP39 与私钥导入，大小写不敏感）。
/// 找不到返回 null——该地址可能属于已删除的钱包、观察地址或外部账户。
Future<WalletAccount?> wcAccountForAddress(String address) async {
  final accounts = await WalletStore.loadAccounts();
  final target = address.toLowerCase();
  for (final account in accounts.values) {
    if (isWatchOnlyAccount(account)) continue;
    if (wcEvmAddress(account).toLowerCase() == target) return account;
  }
  return null;
}

/// 从会话的 CAIP-10 账户列表提取去重后的 EVM 地址（保留原大小写与原顺序）。
/// 同一地址会随多条链重复出现，连接卡片只需展示唯一地址。
List<String> wcSessionEvmAddresses(Iterable<String> caip10Accounts) {
  final seen = <String>{};
  final result = <String>[];
  for (final entry in caip10Accounts) {
    final parts = entry.split(':');
    if (parts.length != 3 || !_isEvmNamespaceKey(parts[0])) continue;
    final address = parts[2];
    if (address.isEmpty || !seen.add(address.toLowerCase())) continue;
    result.add(address);
  }
  return result;
}

/// 提案中 eip155 的请求合集（required ∪ optional）与「必须满足」的 required 部分。
///
/// 现代 AppKit（如 demo.reown.com）常把 chains/methods/events 全部放在
/// `optionalNamespaces`，`requiredNamespaces` 为空；只看 required 会把提案
/// 显示成空，并在批准时构造出空命名空间而被静默拒绝。
class WcEvmProposalNamespaces {
  const WcEvmProposalNamespaces({
    required this.chains,
    required this.methods,
    required this.events,
    required this.requiredChains,
    required this.requiredMethods,
    required this.requiredEvents,
    required this.hasNonEvmRequired,
  });

  final List<String> chains;
  final List<String> methods;
  final List<String> events;
  final List<String> requiredChains;
  final List<String> requiredMethods;
  final List<String> requiredEvents;

  /// requiredNamespaces 里有非 eip155 命名空间 → 本钱包无法连接。
  final bool hasNonEvmRequired;
}

List<String> _uniqueStrings(Iterable<String> values) {
  final seen = <String>{};
  final result = <String>[];
  for (final value in values) {
    if (seen.add(value)) result.add(value);
  }
  return result;
}

bool _isEvmNamespaceKey(String key) =>
    key == 'eip155' || key.startsWith('eip155:');

/// 从提案的 required / optional 命名空间提取 eip155 请求合集。
/// 兼容 CAIP-25 链级 key（如 `eip155:1`）与 `chains` 字段两种写法。
WcEvmProposalNamespaces wcParseProposalNamespaces({
  required Map<String, RequiredNamespace> requiredNamespaces,
  Map<String, RequiredNamespace> optionalNamespaces = const {},
}) {
  final chains = <String>[];
  final methods = <String>[];
  final events = <String>[];
  final requiredChains = <String>[];
  final requiredMethods = <String>[];
  final requiredEvents = <String>[];
  var hasNonEvmRequired = false;

  void collect(Map<String, RequiredNamespace> namespaces, bool required) {
    namespaces.forEach((key, ns) {
      if (!_isEvmNamespaceKey(key)) {
        if (required) hasNonEvmRequired = true;
        return;
      }
      final entryChains = <String>[
        if (key != 'eip155') key,
        ...?ns.chains,
      ];
      chains.addAll(entryChains);
      methods.addAll(ns.methods);
      events.addAll(ns.events);
      if (required) {
        requiredChains.addAll(entryChains);
        requiredMethods.addAll(ns.methods);
        requiredEvents.addAll(ns.events);
      }
    });
  }

  collect(requiredNamespaces, true);
  collect(optionalNamespaces, false);

  return WcEvmProposalNamespaces(
    chains: _uniqueStrings(chains),
    methods: _uniqueStrings(methods),
    events: _uniqueStrings(events),
    requiredChains: _uniqueStrings(requiredChains),
    requiredMethods: _uniqueStrings(requiredMethods),
    requiredEvents: _uniqueStrings(requiredEvents),
    hasNonEvmRequired: hasNonEvmRequired,
  );
}

/// 批准连接时构造 `eip155` 命名空间：链、方法、事件取「required ∪ optional
/// ∩ 本钱包支持」，且必须完整满足 required（CAIP-25 一致性要求）。
/// 只支持 eip155；若 required 含其它命名空间或不支持的链/方法/事件则返回空。
Map<String, Namespace> buildWcApproveNamespaces({
  required Map<String, RequiredNamespace> requiredNamespaces,
  Map<String, RequiredNamespace> optionalNamespaces = const {},
  required WalletAccount account,
}) {
  final parsed = wcParseProposalNamespaces(
    requiredNamespaces: requiredNamespaces,
    optionalNamespaces: optionalNamespaces,
  );
  final supportedCaip2 = kWcSupportedChains.map((c) => c.caip2).toSet();

  if (parsed.hasNonEvmRequired ||
      parsed.requiredChains.any((c) => !supportedCaip2.contains(c)) ||
      parsed.requiredMethods.any((m) => !kWcEvmMethods.contains(m)) ||
      parsed.requiredEvents.any((e) => !kWcEvmEvents.contains(e))) {
    return const {};
  }

  final chains = parsed.chains
      .where((c) => supportedCaip2.contains(c))
      .toList(growable: false);
  if (chains.isEmpty) return const {};

  final methods = parsed.methods
      .where(kWcEvmMethods.contains)
      .toList(growable: false);
  final events = parsed.events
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
    required this.requiredChains,
    required this.requiredMethods,
    required this.requiredEvents,
    required this.hasNonEvmRequired,
    required this.verifyState,
    required this.verifyUrl,
  });

  final int id;
  final String name;
  final String description;
  final String url;
  final List<String> icons;

  /// 请求的 CAIP-2 链 / 方法 / 事件（required ∪ optional 的 eip155 部分，原始值）。
  final List<String> chains;
  final List<String> methods;
  final List<String> events;

  /// 必须满足的部分；只有这些不满足时才拒绝连接。
  final List<String> requiredChains;
  final List<String> requiredMethods;
  final List<String> requiredEvents;
  final bool hasNonEvmRequired;

  /// Verify API 结果（VALID / INVALID / UNKNOWN），null = 未提供。
  final String? verifyState;
  final String? verifyUrl;

  bool get hasUnsupportedChain =>
      hasNonEvmRequired ||
      requiredChains.any((c) => !kWcSupportedChains.any((s) => s.caip2 == c));

  bool get hasUnsupportedMethod =>
      requiredMethods.any((m) => !kWcEvmMethods.contains(m)) ||
      requiredEvents.any((e) => !kWcEvmEvents.contains(e));
}

/// 提案无法授予任何受支持命名空间时抛出，UI 据此提示而不是静默失败。
class WcUnsupportedProposalException implements Exception {
  const WcUnsupportedProposalException();

  @override
  String toString() => 'WalletConnect proposal has no supported eip155 namespace';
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

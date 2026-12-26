/// 全局共享的币种列表（老板 2026-12-05：所有账户共用同一个币种列表）。
///
/// 结构：默认币种（ETH 可用 / BTC 未上线）+ 用户添加的合约代币（ERC-20）。
/// 持久化在 LocalDatabase 的 AppState（key = `wallet.coins`，JSON 数组），
/// 与 LocaleSettings 同款读写模式。锁包/密钥无关——纯元数据。
library;

import 'dart:convert';

import '../data/local_database.dart';
import '../data/secure_store.dart';
import 'wallet_store.dart';

/// 链所属网络。**唯一真相**（2026-12-13）：所有「这条链是不是测试网」的判断
/// 都从这里取（UI 徽标、客户端端点，以及 key 选择的前置），别在各处再抄一遍
/// `chain == 'xxx-testnet'`——抄散的后果是新增一条测试链时漏改一处，出现
/// 「端点走测试网、余额写进主网卡」这类 bug。
enum ChainNetwork { mainnet, testnet }

const Map<String, ChainNetwork> _chainNetworks = {
  'ethereum': ChainNetwork.mainnet,
  'bitcoin': ChainNetwork.mainnet,
  'polygon': ChainNetwork.mainnet,
  'bsc': ChainNetwork.mainnet,
  'ton': ChainNetwork.mainnet,
  'solana': ChainNetwork.mainnet,
  'sepolia': ChainNetwork.testnet,
  'polygon-amoy': ChainNetwork.testnet,
  'bitcoin-testnet': ChainNetwork.testnet,
  'ton-testnet': ChainNetwork.testnet,
  'solana-devnet': ChainNetwork.testnet,
};

/// 该链在表里的网络；未登记返回 null（用来测「新增币种没漏登记」）。
ChainNetwork? chainNetworkOrNull(String chain) => _chainNetworks[chain];

/// 链 → 网络。未登记的链按主网（与 rpcClientForChain 的 default 一致）。
ChainNetwork chainNetwork(String chain) =>
    _chainNetworks[chain] ?? ChainNetwork.mainnet;

/// 该链是否测试网。
bool isTestnetChain(String chain) =>
    chainNetwork(chain) == ChainNetwork.testnet;

/// 该链是否是 EVM 系（私钥导入账户只显示这些链 + BTC，不显示 TON）。
/// 与 [isTestnetChain] 同款「唯一真相」，新增 EVM 链时只改这里。
bool isEvmChain(String chain) => const {
      'ethereum',
      'sepolia',
      'polygon',
      'polygon-amoy',
      'bsc',
    }.contains(chain);

/// 一个币种（原生币或合约代币）。
class WalletCoin {
  const WalletCoin({
    required this.chain,
    required this.symbol,
    required this.name,
    required this.custom,
    this.contractAddress,
    this.decimals = 18,
    this.sortOrder = 0,
    this.iconAsset,
  });

  /// 宿主链：`ethereum` / `bitcoin` / `sepolia`（测试网）。
  final String chain;

  /// 是否测试链（UI 用「测试」徽标 + 琥珀色区分，防测试币与真钱混淆）。
  bool get isTestnet => isTestnetChain(chain);

  /// 币种符号（ETH/BTC/USDT…）。
  final String symbol;

  /// 币种全名（Ethereum/Bitcoin/…）。
  final String name;

  /// 合约地址；null = 原生币（无合约）。
  final String? contractAddress;

  /// 小数位（合约代币从 decimals() 读取；原生币默认 18/8）。
  final int decimals;

  /// 用户添加的合约代币。
  final bool custom;

  /// 官方图标资源路径（`assets/coins/*.png`）；null = 无图标（UI 回退币种
  /// 名称首字母头像）。预置币带官方图标，用户自添代币一律 null。
  final String? iconAsset;

  /// 排序（设置模式拖拽后持久化；越小越靠前）。
  final int sortOrder;

  /// 币种稳定身份（隐藏集合/去重/余额缓存用）：`chain:合约地址`，
  /// 原生币为 `chain`。不含 symbol——symbol 是显示名会随官方更名变化
  /// （TON→GRAM 曾导致 key 变化产生重复条目，老板 2026-12-08）。
  String get key => contractAddress != null ? '$chain:$contractAddress' : chain;

  Map<String, dynamic> toJson() => {
    'chain': chain,
    'symbol': symbol,
    'name': name,
    'custom': custom,
    'contract_address': contractAddress,
    'decimals': decimals,
    'sort_order': sortOrder,
    'icon_asset': iconAsset,
  };

  static WalletCoin fromJson(Map<String, dynamic> json) => WalletCoin(
    chain: json['chain'] as String,
    symbol: json['symbol'] as String,
    name: json['name'] as String,
    custom: json['custom'] as bool? ?? false,
    contractAddress: json['contract_address'] as String?,
    decimals: (json['decimals'] as num?)?.toInt() ?? 18,
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    iconAsset: json['icon_asset'] as String?,
  );
}

class WalletCoinStore {
  WalletCoinStore._();

  static const _key = 'wallet.coins';
  static const _hiddenKey = 'wallet.hiddenCoins';
  static const _lastAccountKey = 'wallet.lastAccountId';
  static List<WalletCoin>? _cache;

  /// 上次使用的钱包 id（老板 2026-12-12）：启动时恢复到退出前的钱包，
  /// 与钱包排序无关。纯 UI 元数据存 AppState（id 非敏感，不进 Keychain）。
  static Future<String?> loadLastAccountId() async {
    final row = await (_db.select(
      _db.appState,
    )..where((s) => s.key.equals(_lastAccountKey))).getSingleOrNull();
    final value = row?.value ?? '';
    return value.isEmpty ? null : value;
  }

  static Future<void> saveLastAccountId(String id) async {
    await _db
        .into(_db.appState)
        .insertOnConflictUpdate(
          AppStateCompanion.insert(key: _lastAccountKey, value: id),
        );
  }

  /// 全局隐藏币种 key 集合（老板 2026-12-11：可见性从按账户独立改为全钱包
  /// 公用——币种列表与顺序本就全局一份，可见性跟着列表走不再分裂）。
  /// 迁移：首次读取时把各账户旧数据里的 hidden_coins 合并（并集）进全局，
  /// 避免丢失任一账户此前的隐藏设置；之后账户结构不再持有该字段。
  static Future<Set<String>> loadHiddenKeys() async {
    final row = await (_db.select(
      _db.appState,
    )..where((s) => s.key.equals(_hiddenKey))).getSingleOrNull();
    if (row?.value != null && row!.value.isNotEmpty) {
      return (jsonDecode(row.value) as List).cast<String>().toSet();
    }
    // 迁移：直接解析 Keychain 里账户 JSON 的 hidden_coins（旧字段已从
    // WalletAccount 结构移除，不能走 WalletStore.loadAccounts）。
    final merged = <String>{};
    final raw = await SecureStore.read(WalletStore.accountsKey);
    if (raw != null && raw.isNotEmpty) {
      for (final e in jsonDecode(raw) as List) {
        final old = (e as Map<String, dynamic>)['hidden_coins'] as List?;
        if (old != null) merged.addAll(old.cast<String>());
      }
    }
    await saveHiddenKeys(merged);
    return merged;
  }

  static Future<void> saveHiddenKeys(Set<String> keys) async {
    await _db
        .into(_db.appState)
        .insertOnConflictUpdate(
          AppStateCompanion.insert(
            key: _hiddenKey,
            value: jsonEncode(keys.toList()),
          ),
        );
  }

  /// 默认币种（恒在列表最前，不持久化——代码内建）。
  /// 预置代币（如 USDT）带合约地址与 decimals，与用户自添代币同路径查余额。
  /// 预置币带官方图标（assets/coins/，cryptologos.cc 源，128px）；用户自添代币
  /// 一律无图标（UI 回退首字母头像）。
  static const List<WalletCoin> builtinCoins = [
    WalletCoin(
      chain: 'ethereum',
      symbol: 'ETH',
      name: 'Ethereum',
      custom: false,
      iconAsset: 'assets/coins/eth.png',
    ),
    WalletCoin(
      chain: 'ethereum',
      symbol: 'USDT',
      name: 'USD Tether',
      custom: false,
      // Tether USD（Ethereum 主网）官方合约；decimals=6（USDT 特例，非 18）
      contractAddress: '0xdAC17F958D2ee523a2206206994597C13D831ec7',
      decimals: 6,
      iconAsset: 'assets/coins/usdt.png',
    ),
    WalletCoin(
      chain: 'bitcoin',
      symbol: 'BTC',
      name: 'Bitcoin',
      custom: false,
      // BTC 最小单位 satoshi 是 1e-8 BTC（不是默认 18）。金额/手续费校验
      // 用 coin.decimals 解析余额和输入，若按 18 会把 sat 手续费当 1e-10
      // 倍，余额校验里的手续费等于没算（老板 2026-12-20 全币种审计）。
      decimals: 8,
      iconAsset: 'assets/coins/btc.png',
    ),
    WalletCoin(
      chain: 'bitcoin-testnet',
      symbol: 'BTC',
      name: 'Bitcoin Testnet',
      custom: false,
      decimals: 8,
      iconAsset: 'assets/coins/btc.png',
    ),
    WalletCoin(
      chain: 'sepolia',
      symbol: 'ETH',
      name: 'Ethereum Sepolia',
      custom: false,
      iconAsset: 'assets/coins/eth.png',
    ),
    WalletCoin(
      chain: 'polygon',
      symbol: 'POL',
      name: 'Polygon',
      custom: false,
      iconAsset: 'assets/coins/polygon.png',
    ),
    WalletCoin(
      chain: 'polygon-amoy',
      symbol: 'POL',
      name: 'Polygon Amoy',
      custom: false,
      iconAsset: 'assets/coins/polygon.png',
    ),
    WalletCoin(
      chain: 'bsc',
      symbol: 'BNB',
      name: 'BNB Smart Chain',
      custom: false,
      iconAsset: 'assets/coins/bnb.png',
    ),
    WalletCoin(
      chain: 'ton',
      symbol: 'GRAM',
      name: 'Gram',
      custom: false,
      // TON 原生精度是 9（nanoton），不是 WalletCoin 默认的 18——金额解析
      // 和余额校验都按它走（审查 P1，老板 2026-12-16）。
      decimals: 9,
      iconAsset: 'assets/coins/ton.png',
    ),
    WalletCoin(
      chain: 'ton-testnet',
      symbol: 'GRAM',
      name: 'Gram Testnet',
      custom: false,
      decimals: 9,
      iconAsset: 'assets/coins/ton.png',
    ),
    WalletCoin(
      chain: 'solana',
      symbol: 'SOL',
      name: 'Solana',
      custom: false,
      // SOL 最小单位 lamports = 1e-9 SOL
      decimals: 9,
      iconAsset: 'assets/coins/sol.png',
    ),
    WalletCoin(
      chain: 'solana-devnet',
      symbol: 'SOL',
      name: 'Solana Devnet',
      custom: false,
      decimals: 9,
      iconAsset: 'assets/coins/sol.png',
    ),
  ];

  static LocalDatabase get _db => LocalDatabase.shared;

  /// 读全部币种：有持久化记录按其顺序返回（含拖拽排序），并合并内建新币种；
  /// 无记录返回默认币种。
  static Future<List<WalletCoin>> loadCoins() async {
    if (_cache != null) return _cache!;
    final row = await (_db.select(
      _db.appState,
    )..where((s) => s.key.equals(_key))).getSingleOrNull();
    final raw = row?.value;
    // 新安装（无持久化记录）：预置币按字母顺序作为初始排序（老板
    // 2026-12-14）；同 symbol（主网/测试网成对）按全名次级排序。
    // 用户此后拖拽排序经 saveOrder 持久化，覆盖此初始序。
    if (raw == null || raw.isEmpty) {
      return _cache = [...builtinCoins]
        ..sort((a, b) {
          final bySymbol = a.symbol.toLowerCase().compareTo(
            b.symbol.toLowerCase(),
          );
          if (bySymbol != 0) return bySymbol;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
    final persisted = (jsonDecode(raw) as List)
        .map((e) => WalletCoin.fromJson(e as Map<String, dynamic>))
        .toList();
    // 合并：内建新币种（应用升级后新增）追加到末尾。key 不含 symbol（稳定
    // 身份），官方更名（TON→GRAM）不会导致误判重复（老板 2026-12-08）。
    for (final b in builtinCoins) {
      if (!persisted.any((c) => c.key == b.key)) persisted.add(b);
    }
    // 内建币种字段回填：老持久化条目没有 icon_asset（图标是后加的字段）——
    // 按 builtin 同步，否则升级后官方图标不显示（老板 2026-12-06 实测）。
    // symbol/name 同步：TON 改名 GRAM 等官方更名也要跟（老板 2026-12-08）。
    // 用户自添代币（custom=true）不在 builtin 里，不受影响。
    for (final c in persisted) {
      if (c.custom) continue;
      final builtin = builtinCoins.where((b) => b.key == c.key).firstOrNull;
      if (builtin == null) continue;
      // decimals 也必须回填（老板 2026-12-20 实测）：老持久化条目在没有
      // decimals 字段时按默认 18 反序列化，TON/GRAM 原生精度是 9——若只在
      // 图标/名字变化时同步，旧 GRAM 会一直用 18，输 2.67 被编码成
      // 2.67e9 GRAM，链上因余额不足跳过转账却报确认。原生币精度固定，
      // 一律以 builtin 为准。
      if (c.iconAsset != builtin.iconAsset ||
          c.symbol != builtin.symbol ||
          c.name != builtin.name ||
          c.decimals != builtin.decimals) {
        persisted[persisted.indexOf(c)] = WalletCoin(
          chain: c.chain,
          symbol: builtin.symbol,
          name: builtin.name,
          custom: c.custom,
          contractAddress: c.contractAddress,
          decimals: builtin.decimals,
          sortOrder: c.sortOrder,
          iconAsset: builtin.iconAsset,
        );
      }
    }
    // 去重：改名期间可能残留同 key 的多条内建记录（老板机器上曾同时写入
    // 旧 TON 条目与新 GRAM 条目）——保留第一条，其余剔除。
    final seen = <String>{};
    persisted.retainWhere((c) => c.custom || seen.add(c.key));
    return _cache = persisted;
  }

  /// 添加合约代币（去重：同链同合约地址不重复添加）。
  /// 返回是否真正添加——已存在同链同合约地址时返回 false（调用方据此
  /// 提示用户，而不是静默关闭弹窗，老板 2026-12-09）。
  static Future<bool> addToken(WalletCoin coin) async {
    final coins = await loadCoins();
    final exists = coins.any(
      (c) =>
          c.chain == coin.chain &&
          c.contractAddress?.toLowerCase() ==
              coin.contractAddress?.toLowerCase(),
    );
    if (exists) return false;
    // 新增币追加到列表末尾（老板 2026-12-09：最新加的排最下方，与资产页
    // 「添加新币种」卡——可见长卡和隐藏币圆卡之间——的位置呼应）。
    await saveOrder([...coins, coin]);
    return true;
  }

  /// 持久化币种顺序（设置模式拖拽排序后调用；全部币种含内建一起存，
  /// 否则内建币种的顺序无法保留）。
  static Future<void> saveOrder(List<WalletCoin> ordered) async {
    _cache = ordered;
    await _db
        .into(_db.appState)
        .insertOnConflictUpdate(
          AppStateCompanion.insert(
            key: _key,
            value: jsonEncode(ordered.map((c) => c.toJson()).toList()),
          ),
        );
  }
}

/// 最小单位金额 → 显示串（截断到 [fractionDigits] 位小数，不四舍五入），
/// 小数末尾的 0 省略不显示（老板 2026-12-09：与 toEtherString 同策略，
/// 整数则不带小数点）。币种卡与币种弹层共用同一格式。
String formatTokenAmount(BigInt raw, int decimals, {int fractionDigits = 6}) {
  final unit = BigInt.from(10).pow(decimals);
  final whole = raw ~/ unit;
  final frac = (raw % unit) * BigInt.from(10).pow(fractionDigits) ~/ unit;
  var fracStr = frac.toString().padLeft(fractionDigits, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
  return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
}

/// 宿主链 id → 显示名（卡片副标题用）。
String chainDisplayName(String chain) {
  switch (chain) {
    case 'ethereum':
      return 'Ethereum';
    case 'bitcoin':
      return 'Bitcoin';
    case 'bitcoin-testnet':
      return 'Bitcoin Testnet';
    case 'sepolia':
      return 'Ethereum Sepolia';
    case 'polygon':
      return 'Polygon';
    case 'polygon-amoy':
      return 'Polygon Amoy';
    case 'bsc':
      return 'BNB Smart Chain';
    case 'ton':
      return 'TON';
    case 'ton-testnet':
      return 'TON Testnet';
    case 'solana':
      return 'Solana';
    case 'solana-devnet':
      return 'Solana Devnet';
    default:
      return chain;
  }
}

/// 链 → 手续费币种符号（手续费付的是链原生币，与转账的代币可能不同）。
/// 从 [builtinCoins] 的原生币派生，避免另建一套映射。
/// TON 链的原生币官方新名是 GRAM（2026-06 更名，TON 是旧名），直接取
/// builtinCoins 的 symbol 即可，与资产页/余额显示保持一致。
String nativeFeeSymbolForChain(String chain) {
  final coin = WalletCoinStore.builtinCoins
      .where((c) => c.chain == chain && c.contractAddress == null)
      .toList();
  return coin.isEmpty ? '' : coin.first.symbol;
}

/// 全局共享的币种列表（老板 2026-12-05：所有账户共用同一个币种列表）。
///
/// 结构：默认币种（ETH 可用 / BTC 未上线）+ 用户添加的合约代币（ERC-20）。
/// 持久化在 LocalDatabase 的 AppState（key = `wallet.coins`，JSON 数组），
/// 与 LocaleSettings 同款读写模式。锁包/密钥无关——纯元数据。
library;

import 'dart:convert';

import '../data/local_database.dart';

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
  bool get isTestnet =>
      chain == 'sepolia' || chain == 'polygon-amoy' || chain == 'ton-testnet';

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
  static List<WalletCoin>? _cache;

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
      chain: 'ton',
      symbol: 'GRAM',
      name: 'Gram',
      custom: false,
      iconAsset: 'assets/coins/ton.png',
    ),
    WalletCoin(
      chain: 'ton-testnet',
      symbol: 'GRAM',
      name: 'Gram Testnet',
      custom: false,
      iconAsset: 'assets/coins/ton.png',
    ),
  ];

  static LocalDatabase get _db => LocalDatabase.shared;

  /// 读全部币种：有持久化记录按其顺序返回（含拖拽排序），并合并内建新币种；
  /// 无记录返回默认币种。
  static Future<List<WalletCoin>> loadCoins() async {
    if (_cache != null) return _cache!;
    final row = await (_db.select(_db.appState)
          ..where((s) => s.key.equals(_key)))
        .getSingleOrNull();
    final raw = row?.value;
    if (raw == null || raw.isEmpty) return _cache = [...builtinCoins];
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
      if (c.iconAsset != builtin.iconAsset ||
          c.symbol != builtin.symbol ||
          c.name != builtin.name) {
        persisted[persisted.indexOf(c)] = WalletCoin(
          chain: c.chain,
          symbol: builtin.symbol,
          name: builtin.name,
          custom: c.custom,
          contractAddress: c.contractAddress,
          decimals: c.decimals,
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
  static Future<void> addToken(WalletCoin coin) async {
    final coins = await loadCoins();
    final exists = coins.any((c) =>
        c.chain == coin.chain &&
        c.contractAddress?.toLowerCase() == coin.contractAddress?.toLowerCase());
    if (exists) return;
    // 新加的币插到最前（老板 2026-12-08：最新添加的默认排最上方），
    // 但仍在默认币种（custom=false，恒在列表最前的内建币）之后。
    final firstCustomIndex =
        coins.indexWhere((c) => c.custom);
    final insertAt = firstCustomIndex == -1 ? coins.length : firstCustomIndex;
    await saveOrder([...coins..insert(insertAt, coin)]);
  }

  /// 持久化币种顺序（设置模式拖拽排序后调用；全部币种含内建一起存，
  /// 否则内建币种的顺序无法保留）。
  static Future<void> saveOrder(List<WalletCoin> ordered) async {
    _cache = ordered;
    await _db.into(_db.appState).insertOnConflictUpdate(AppStateCompanion.insert(
          key: _key,
          value: jsonEncode(ordered.map((c) => c.toJson()).toList()),
        ));
  }
}

/// 最小单位金额 → 显示串（截断到 [fractionDigits] 位小数，不四舍五入）。
/// 币种卡与币种弹层共用同一格式（einz WeiFormatting.toEtherString 同策略）。
String formatTokenAmount(BigInt raw, int decimals, {int fractionDigits = 6}) {
  final unit = BigInt.from(10).pow(decimals);
  final whole = raw ~/ unit;
  final frac =
      (raw % unit) * BigInt.from(10).pow(fractionDigits) ~/ unit;
  final fracStr = frac.toString().padLeft(fractionDigits, '0');
  return '$whole.${fracStr.isEmpty ? '0' : fracStr}';
}

/// 宿主链 id → 显示名（卡片副标题用）。
String chainDisplayName(String chain) {
  switch (chain) {
    case 'ethereum':
      return 'Ethereum';
    case 'bitcoin':
      return 'Bitcoin';
    case 'sepolia':
      return 'Ethereum Sepolia';
    case 'polygon':
      return 'Polygon';
    case 'polygon-amoy':
      return 'Polygon Amoy';
    case 'ton':
      return 'TON';
    case 'ton-testnet':
      return 'TON Testnet';
    default:
      return chain;
  }
}

/// 币种标题（老板 2026-12-08）：`SYMBOL @ 链名`，弹层标题/通知等处共用。
String coinTitle(WalletCoin coin) =>
    '${coin.symbol} @ ${chainDisplayName(coin.chain)}';

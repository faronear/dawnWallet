/// CoinGecko 币价供应商（老板 2026-12-22 接入 Demo 免费层，替代 CMC 先用它）。
///
/// 只负责「把 WalletCoin 列表换成 CoinPrice 映射」，不碰 UI、不碰缓存。
/// 换源时另写一个 PriceProvider 实现即可，见 price_provider.dart。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'price_provider.dart'
    show CoinPrice, PriceFetchException, PriceProvider;
import 'wallet_coin_store.dart' show WalletCoin;

/// CoinGecko Demo（免费）API key，编译期烘入（localConfig.*.json 的
/// APIKEY_COINGECKO，2026-12-22 老板定稿键名；github secrets 同名）。key 属机密，
/// 不硬编码、不入 git（localConfig.*.json 已 gitignore）。Demo 走 api.coingecko.com
/// 域、x-cg-demo-api-key 请求头（付费 pro 域/头不同，别混用）。
const String kCoinGeckoApiKey = String.fromEnvironment('APIKEY_COINGECKO');

/// CoinGecko 币种 id（单一真相）——用 id 不用 symbol：symbol 会重名/改名
/// （TON→GRAM 2026-06，id 仍是 the-open-network），id 稳定。
/// 已用 /simple/price 实测（2026-12-22）确认这 6 个 id 都有 usd 报价；
/// bsc → binancecoin 于 2026-12-26 接入。
const Map<String, String> _nativeCoinGeckoIds = {
  'bitcoin': 'bitcoin',
  'ethereum': 'ethereum',
  'polygon': 'polygon-ecosystem-token',
  'bsc': 'binancecoin',
  // TON 原生币现名 GRAM，CoinGecko id 仍是 the-open-network。
  'ton': 'the-open-network',
  'solana': 'solana',
};

/// 合约代币按 (chain, 合约地址小写) 映射；陌生代币不在表里 → 不取价。
const Map<String, String> _contractCoinGeckoIds = {
  'ethereum:0xdac17f958d2ee523a2206206994597c13d831ec7': 'tether', // USDT
};

/// 该币是否有 CoinGecko 报价映射。测试网币无真实市价，一律不映射（与
/// 「测试币≠真钱」的既定口径一致）。返回 null 表示不取价。
String? coinGeckoIdFor(WalletCoin coin) {
  if (coin.isTestnet) return null;
  final contract = coin.contractAddress;
  if (contract != null) {
    return _contractCoinGeckoIds['${coin.chain}:${contract.toLowerCase()}'];
  }
  return _nativeCoinGeckoIds[coin.chain];
}

class CoinGeckoPriceProvider implements PriceProvider {
  /// [client] 可注入以便测试；[apiKey] 覆盖编译期 key（测试用）。
  CoinGeckoPriceProvider({http.Client? client, String? apiKey})
      : _client = client ?? http.Client(),
        _apiKey = apiKey ?? kCoinGeckoApiKey;

  final http.Client _client;
  final String _apiKey;

  @override
  String get sourceName => 'CoinGecko';

  @override
  bool supports(WalletCoin coin) => coinGeckoIdFor(coin) != null;

  @override
  Future<Map<String, CoinPrice>> fetchPrices(List<WalletCoin> coins) async {
    if (_apiKey.isEmpty) {
      throw const PriceFetchException('CoinGecko API key not configured (APIKEY_COINGECKO)');
    }
    // id → 本地 coinKey 列表（多条链可能映射到同一 id，结构上支持）。
    final idToKeys = <String, List<String>>{};
    for (final coin in coins) {
      final id = coinGeckoIdFor(coin);
      if (id == null) continue;
      idToKeys.putIfAbsent(id, () => <String>[]).add(coin.key);
    }
    if (idToKeys.isEmpty) return const <String, CoinPrice>{};

    final uri = Uri.https('api.coingecko.com', '/api/v3/simple/price', {
      'ids': idToKeys.keys.join(','),
      'vs_currencies': 'usd',
      'include_last_updated_at': 'true',
    });
    final http.Response response;
    try {
      response = await _client.get(uri, headers: {
        'x-cg-demo-api-key': _apiKey,
        'Accept': 'application/json',
      });
    } on Object catch (e) {
      throw PriceFetchException('CoinGecko network request failed: $e');
    }
    if (response.statusCode != 200) {
      throw PriceFetchException(
        'CoinGecko HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    return parseCoinGeckoQuotes(response.body, idToKeys, sourceName);
  }
}

/// 把 CoinGecko /simple/price 响应解析成归一化价格（纯函数，便于测试）。
///
/// 响应形如 `{ "bitcoin": { "usd": 76975, "last_updated_at": 1779092258 } }`。
/// [idToKeys]：CoinGecko id → 本地 coinKey 列表。[source]：来源名。
Map<String, CoinPrice> parseCoinGeckoQuotes(
  String body,
  Map<String, List<String>> idToKeys,
  String source,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object catch (e) {
    throw PriceFetchException('CoinGecko response is not valid JSON: $e');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const PriceFetchException('CoinGecko response root is not an object');
  }
  final root = decoded; // 闭包内保留 Map 提升（decoded 在 forEach 闭包中不被提升）

  final result = <String, CoinPrice>{};
  idToKeys.forEach((id, keys) {
    final asset = root[id];
    if (asset is! Map<String, dynamic>) return;
    final price = asset['usd'];
    if (price is! num) return;
    final rawTime = asset['last_updated_at'];
    final updatedAt = rawTime is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (rawTime * 1000).round(),
            isUtc: true,
          )
        : DateTime.now().toUtc();
    for (final key in keys) {
      result[key] = CoinPrice(
        coinKey: key,
        symbol: id,
        usd: price.toDouble(),
        updatedAt: updatedAt,
        source: source,
      );
    }
  });
  return result;
}

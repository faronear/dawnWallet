/// CoinMarketCap 币价供应商（老板 2026-12-22 接入 Basic 免费层）。
///
/// 只负责「把 WalletCoin 列表换成 CoinPrice 映射」，不碰 UI、不碰缓存。
/// 换源时另写一个 PriceProvider 实现即可，见 price_provider.dart。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'price_provider.dart'
    show CoinPrice, PriceFetchException, PriceProvider;
import 'wallet_coin_store.dart' show WalletCoin;

/// CMC API key（编译期烘入，来自 --dart-define-from-file=localConfig.*.json
/// 的 APIKEY_CMC）。key 属机密，不硬编码、不入 git（localConfig.*.json 已
/// gitignore）；正式版上架前建议挪到自建服务器转发。
const String kCmcApiKey = String.fromEnvironment('APIKEY_CMC');

/// CMC 稳定数字 ID（UCID）——单一真相，新增币只在此登记。
/// 用 ID 不用 symbol：symbol 会重名/改名（TON→GRAM 2026-06，symbol 变了但
/// UCID 仍是 11419），ID 永久不变。
const Map<String, int> _nativeCmcIds = {
  'bitcoin': 1,
  'ethereum': 1027,
  // POL（原 MATIC）：UCID 28321 是升级后的 Polygon Ecosystem Token；
  // 3890 是旧 MATIC 页，别用。老板 2026-12-22 核过 CMC 页面。
  'polygon': 28321,
  'bsc': 1839, // BNB（UCID 1839）
  // TON 原生币现名 GRAM，UCID 仍是 11419。
  'ton': 11419,
  'solana': 5426, // SOL（UCID 5426）
};

/// 合约代币按 (chain, 合约地址小写) 映射；用户自添的陌生代币不在表里 → 不取价。
const Map<String, int> _contractCmcIds = {
  'ethereum:0xdac17f958d2ee523a2206206994597c13d831ec7': 825, // USDT
};

/// 该币是否有 CMC 报价映射。测试网币无真实市价，一律不映射（与「测试币≠真钱」
/// 的既定口径一致）。返回 null 表示不取价，调用方保留旧值/不显示。
int? cmcIdFor(WalletCoin coin) {
  if (coin.isTestnet) return null;
  final contract = coin.contractAddress;
  if (contract != null) {
    return _contractCmcIds['${coin.chain}:${contract.toLowerCase()}'];
  }
  return _nativeCmcIds[coin.chain];
}

class CmcPriceProvider implements PriceProvider {
  /// [client] 可注入以便测试；[apiKey] 覆盖编译期 key（测试用）。
  CmcPriceProvider({http.Client? client, String? apiKey})
      : _client = client ?? http.Client(),
        _apiKey = apiKey ?? kCmcApiKey;

  final http.Client _client;
  final String _apiKey;

  @override
  String get sourceName => 'CoinMarketCap';

  @override
  bool supports(WalletCoin coin) => cmcIdFor(coin) != null;

  @override
  Future<Map<String, CoinPrice>> fetchPrices(List<WalletCoin> coins) async {
    if (_apiKey.isEmpty) {
      throw const PriceFetchException('CMC API key not configured (APIKEY_CMC)');
    }
    // 去重：多条链可能映射到同一 UCID（如 ETH 主网与 USDT 不同，但 BTC 主网
    // 只有一个）。value 是该 UCID 对应的本地 coinKey 列表（同 id 多币少见，
    // 但结构上支持）。
    final idToKeys = <int, List<String>>{};
    for (final coin in coins) {
      final id = cmcIdFor(coin);
      if (id == null) continue;
      idToKeys.putIfAbsent(id, () => <String>[]).add(coin.key);
    }
    if (idToKeys.isEmpty) return const <String, CoinPrice>{};

    final uri = Uri.https(
      'pro-api.coinmarketcap.com',
      '/v1/cryptocurrency/quotes/latest',
      {
        'id': idToKeys.keys.join(','),
        'convert': 'USD',
      },
    );
    final http.Response response;
    try {
      response = await _client.get(uri, headers: _authHeaders);
    } on Object catch (e) {
      throw PriceFetchException('CMC network request failed: $e');
    }
    if (response.statusCode != 200) {
      throw PriceFetchException(
        'CMC HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    return parseCmcQuotes(response.body, idToKeys, sourceName);
  }

  Map<String, String> get _authHeaders => {
        'X-CMC_PRO_API_KEY': _apiKey,
        'Accept': 'application/json',
      };
}

/// 把 CMC 响应解析成归一化价格（纯函数，便于测试）。
///
/// [idToKeys]：UCID → 本地 coinKey 列表。[source]：来源名，写进 CoinPrice。
/// 兼容 v1（data 为以 id 为键的 Map、quote 为含 'USD' 键的 Map）与 v3
/// （data 为 List、quote 为含 symbol='USD' 元素的 List）两种响应形态。
/// 契约：响应中缺失的 id / 无 USD 报价的资产会被静默跳过——返回的 Map
/// 不含该 key，调用方须把「key 不在结果里」当「无报价」而非错误。
Map<String, CoinPrice> parseCmcQuotes(
  String body,
  Map<int, List<String>> idToKeys,
  String source,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object catch (e) {
    throw PriceFetchException('CMC response is not valid JSON: $e');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const PriceFetchException('CMC response root is not an object');
  }

  // status.error_code：v1/v2 是数字 0，v3 是字符串 "0"。
  final status = decoded['status'];
  if (status is Map<String, dynamic>) {
    final rawCode = status['error_code'];
    final code = rawCode is int
        ? rawCode
        : int.tryParse(rawCode?.toString() ?? '') ?? 0;
    if (code != 0) {
      throw PriceFetchException(
        'CMC business error $code: ${status['error_message'] ?? ''}',
      );
    }
  }

  // 把 data（Map 或 List）统一成 id → 资产对象。
  final byId = <int, Map<String, dynamic>>{};
  final data = decoded['data'];
  if (data is Map<String, dynamic>) {
    data.forEach((key, value) {
      final id = int.tryParse(key);
      if (id != null && value is Map<String, dynamic>) byId[id] = value;
    });
  } else if (data is List<dynamic>) {
    for (final item in data) {
      if (item is Map<String, dynamic> && item['id'] is int) {
        byId[item['id'] as int] = item;
      }
    }
  } else {
    throw const PriceFetchException('CMC response missing data');
  }

  final result = <String, CoinPrice>{};
  idToKeys.forEach((id, keys) {
    final asset = byId[id];
    if (asset == null) return;
    final quote = asset['quote'];
    Map<String, dynamic>? usd;
    if (quote is Map<String, dynamic>) {
      final candidate = quote['USD'];
      if (candidate is Map<String, dynamic>) usd = candidate;
    } else if (quote is List<dynamic>) {
      for (final item in quote) {
        if (item is Map<String, dynamic> && item['symbol'] == 'USD') {
          usd = item;
          break;
        }
      }
    }
    if (usd == null) return;
    final price = usd['price'];
    if (price is! num) return;
    final rawTime = usd['last_updated'] ?? asset['last_updated'];
    final updatedAt = rawTime is String
        ? (DateTime.tryParse(rawTime)?.toUtc() ?? DateTime.now().toUtc())
        : DateTime.now().toUtc();
    final symbol = asset['symbol'] is String ? asset['symbol'] as String : '';
    for (final key in keys) {
      result[key] = CoinPrice(
        coinKey: key,
        symbol: symbol,
        usd: price.toDouble(),
        updatedAt: updatedAt,
        source: source,
      );
    }
  });
  return result;
}

// 币价归一层与 CMC 供应商的单测（老板 2026-12-22）：不触网，只验证
// ① symbol/chain→UCID 映射（含 GRAM→11419、POL→28321、USDT 合约）
// ② 响应解析（v1 Map 形态 + v3 List 形态 + 业务 error_code 非零）
// ③ 取价在解析/HTTP 失败时抛 PriceFetchException，不静默造假数据。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/cmc_price_provider.dart';
import 'package:dawn_wallet/wallet/coingecko_price_provider.dart';
import 'package:dawn_wallet/wallet/price_provider.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';

WalletCoin _coin(String chain, {String? contract, String symbol = 'X'}) =>
    WalletCoin(
      chain: chain,
      symbol: symbol,
      name: symbol,
      custom: contract != null,
      contractAddress: contract,
    );

void main() {
  group('cmcIdFor 映射（单一真相）', () {
    test('原生币：BTC=1 / ETH=1027 / POL=28321 / GRAM(TON)=11419', () {
      expect(cmcIdFor(_coin('bitcoin', symbol: 'BTC')), 1);
      expect(cmcIdFor(_coin('ethereum', symbol: 'ETH')), 1027);
      expect(cmcIdFor(_coin('polygon', symbol: 'POL')), 28321);
      expect(cmcIdFor(_coin('bsc', symbol: 'BNB')), 1839);
      expect(cmcIdFor(_coin('ton', symbol: 'GRAM')), 11419);
      expect(cmcIdFor(_coin('solana', symbol: 'SOL')), 5426);
    });

    test('CoinGecko id：SOL = solana，测试网不取价', () {
      expect(coinGeckoIdFor(_coin('solana', symbol: 'SOL')), 'solana');
      expect(coinGeckoIdFor(_coin('solana-devnet', symbol: 'SOL')), isNull);
    });

    test('合约代币按合约地址映射（USDT=825，大小写不敏感）', () {
      expect(
        cmcIdFor(_coin(
          'ethereum',
          symbol: 'USDT',
          contract: '0xdac17f958d2ee523a2206206994597c13d831ec7',
        )),
        825,
      );
    });

    test('测试网币与陌生代币不取价', () {
      expect(cmcIdFor(_coin('bitcoin-testnet', symbol: 'BTC')), isNull);
      expect(cmcIdFor(_coin('sepolia', symbol: 'ETH')), isNull);
      expect(
        cmcIdFor(_coin('ethereum', symbol: 'FOO', contract: '0xdeadbeef')),
        isNull,
      );
    });
  });

  group('parseCmcQuotes 解析', () {
    final targets = <int, List<String>>{1: ['bitcoin'], 1027: ['ethereum']};

    test('v1 形态：data 为 id→资产 Map，quote.USD.price', () {
      final body = jsonEncode({
        'status': {'error_code': 0, 'error_message': null},
        'data': {
          '1': {
            'id': 1,
            'symbol': 'BTC',
            'quote': {'USD': {'price': 61000.5, 'last_updated': '2026-12-22T08:00:00.000Z'}},
          },
          '1027': {
            'id': 1027,
            'symbol': 'ETH',
            'quote': {'USD': {'price': 3000.25, 'last_updated': '2026-12-22T08:00:00.000Z'}},
          },
        },
      });
      final prices = parseCmcQuotes(body, targets, 'CoinMarketCap');
      expect(prices['bitcoin']!.usd, 61000.5);
      expect(prices['ethereum']!.usd, 3000.25);
      expect(prices['bitcoin']!.symbol, 'BTC');
      expect(prices['bitcoin']!.source, 'CoinMarketCap');
      expect(prices['bitcoin']!.updatedAt.isUtc, isTrue);
    });

    test('v3 形态：data 为 List，quote 为含 symbol=USD 的 List', () {
      final body = jsonEncode({
        'status': {'error_code': '0', 'error_message': ''},
        'data': [
          {
            'id': 1,
            'symbol': 'BTC',
            'quote': [
              {'symbol': 'USD', 'price': 62000, 'last_updated': '2026-12-22T09:00:00.000Z'},
            ],
          },
        ],
      });
      final prices = parseCmcQuotes(body, targets, 'CoinMarketCap');
      expect(prices['bitcoin']!.usd, 62000);
      expect(prices.containsKey('ethereum'), isFalse, reason: '未返回的币不造假');
    });

    test('业务 error_code 非零抛异常', () {
      final body = jsonEncode({
        'status': {'error_code': 1002, 'error_message': 'API key invalid'},
        'data': {},
      });
      expect(
        () => parseCmcQuotes(body, targets, 'CoinMarketCap'),
        throwsA(isA<PriceFetchException>().having(
          (e) => e.message,
          'message',
          contains('API key invalid'),
        )),
      );
    });

    test('非 JSON 响应抛异常', () {
      expect(
        () => parseCmcQuotes('not json', targets, 'CoinMarketCap'),
        throwsA(isA<PriceFetchException>()),
      );
    });
  });

  group('fetchPrices', () {
    test('无 key 直接抛异常，不发请求', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });
      final provider = CmcPriceProvider(client: client, apiKey: '');
      expect(
        () => provider.fetchPrices([_coin('bitcoin', symbol: 'BTC')]),
        throwsA(isA<PriceFetchException>()),
      );
      // 等异常路径走完再断言（async 抛错在 microtask）。
      await Future<void>.delayed(Duration.zero);
      expect(called, isFalse);
    });

    test('带 key 时走真实请求路径，注入 client 返回报价', () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'status': {'error_code': 0},
            'data': {
              '1': {
                'id': 1,
                'symbol': 'BTC',
                'quote': {'USD': {'price': 63000, 'last_updated': '2026-12-22T10:00:00.000Z'}},
              },
            },
          }),
          200,
        );
      });
      final provider = CmcPriceProvider(client: client, apiKey: 'test-key');
      final prices = await provider.fetchPrices([
        _coin('bitcoin', symbol: 'BTC'),
        _coin('ton', symbol: 'GRAM'), // 会一起进 id 列表，响应未返回则不出现
      ]);
      expect(prices['bitcoin']!.usd, 63000);
      expect(capturedUri!.queryParameters['id'], '1,11419');
      expect(capturedUri!.queryParameters['convert'], 'USD');
      expect(capturedHeaders!['X-CMC_PRO_API_KEY'], 'test-key');
    });

    test('HTTP 非 200 抛异常并带 statusCode', () async {
      final client = MockClient((_) async => http.Response('oops', 429));
      final provider = CmcPriceProvider(client: client, apiKey: 'test-key');
      expect(
        () => provider.fetchPrices([_coin('bitcoin', symbol: 'BTC')]),
        throwsA(isA<PriceFetchException>().having(
          (e) => e.statusCode,
          'statusCode',
          429,
        )),
      );
    });
  });

  group('CoinGecko 供应商', () {
    test('coinGeckoIdFor 映射（含 GRAM→the-open-network、USDT→tether）', () {
      expect(coinGeckoIdFor(_coin('bitcoin', symbol: 'BTC')), 'bitcoin');
      expect(coinGeckoIdFor(_coin('ethereum', symbol: 'ETH')), 'ethereum');
      expect(coinGeckoIdFor(_coin('polygon', symbol: 'POL')),
          'polygon-ecosystem-token');
      expect(coinGeckoIdFor(_coin('bsc', symbol: 'BNB')), 'binancecoin');
      expect(coinGeckoIdFor(_coin('ton', symbol: 'GRAM')), 'the-open-network');
      expect(
        coinGeckoIdFor(_coin('ethereum', symbol: 'USDT',
            contract: '0xdAC17F958D2ee523a2206206994597C13D831ec7')),
        'tether',
      );
      expect(coinGeckoIdFor(_coin('ton-testnet', symbol: 'GRAM')), isNull);
      expect(
        coinGeckoIdFor(_coin('ethereum', symbol: 'FOO', contract: '0xdeadbeef')),
        isNull,
      );
    });

    test('parseCoinGeckoQuotes 解析 usd + last_updated_at', () {
      final body = jsonEncode({
        'bitcoin': {'usd': 76975, 'last_updated_at': 1779092258},
        'the-open-network': {'usd': 0.712644, 'last_updated_at': 1779092258},
      });
      final prices = parseCoinGeckoQuotes(
        body,
        {'bitcoin': ['bitcoin'], 'the-open-network': ['ton']},
        'CoinGecko',
      );
      expect(prices['bitcoin']!.usd, 76975);
      expect(prices['ton']!.usd, 0.712644);
      expect(prices['bitcoin']!.updatedAt.isUtc, isTrue);
      expect(prices['bitcoin']!.source, 'CoinGecko');
    });

    test('fetchPrices 走 demo 头与正确的 ids 参数，返回归一化价', () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'bitcoin': {'usd': 44899, 'last_updated_at': 1779092258},
          }),
          200,
        );
      });
      final provider =
          CoinGeckoPriceProvider(client: client, apiKey: 'CG-test-key');
      final prices = await provider.fetchPrices([
        _coin('bitcoin', symbol: 'BTC'),
        _coin('ton', symbol: 'GRAM'),
      ]);
      expect(prices['bitcoin']!.usd, 44899);
      expect(capturedUri!.host, 'api.coingecko.com');
      expect(capturedUri!.path, '/api/v3/simple/price');
      expect(capturedUri!.queryParameters['ids'], 'bitcoin,the-open-network');
      expect(capturedUri!.queryParameters['vs_currencies'], 'usd');
      expect(capturedHeaders!['x-cg-demo-api-key'], 'CG-test-key');
    });

    test('无 key 不发请求、HTTP 非 200 抛异常', () async {
      var called = false;
      final noKey = CoinGeckoPriceProvider(
        client: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
        apiKey: '',
      );
      expect(
        () => noKey.fetchPrices([_coin('bitcoin', symbol: 'BTC')]),
        throwsA(isA<PriceFetchException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(called, isFalse);

      final bad = CoinGeckoPriceProvider(
        client: MockClient((_) async => http.Response('rate limited', 429)),
        apiKey: 'CG-test-key',
      );
      expect(
        () => bad.fetchPrices([_coin('bitcoin', symbol: 'BTC')]),
        throwsA(isA<PriceFetchException>().having(
          (e) => e.statusCode,
          'statusCode',
          429,
        )),
      );
    });

    test('supports：无映射/测试网币种返回 false（UI 不渲染估值行）', () {
      final gecko = CoinGeckoPriceProvider(apiKey: 'CG-test-key');
      final cmc = CmcPriceProvider(apiKey: 'test-key');
      for (final provider in <PriceProvider>[gecko, cmc]) {
        expect(provider.supports(_coin('bitcoin', symbol: 'BTC')), isTrue);
        expect(provider.supports(_coin('ethereum', symbol: 'ETH')), isTrue);
        expect(provider.supports(_coin('ton', symbol: 'GRAM')), isTrue);
        expect(
          provider.supports(
            _coin('ethereum', contract: '0xdeadbeef', symbol: 'UNKNOWN'),
          ),
          isFalse,
        );
        expect(provider.supports(_coin('sepolia', symbol: 'ETH')), isFalse);
      }
    });
  });
}

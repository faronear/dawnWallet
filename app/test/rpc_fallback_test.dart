// EVM RPC 端点回落回归（2026-12-13 评审 P0 后补）：首选端点挂掉/报错时
// 自动换下一个端点，且换成功的端点会被记住，后续请求不再先去撞死端点。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/rpc_client.dart';
import 'package:dawn_wallet/wallet/wallet_error.dart';

const _dead = 'https://dead.example';
const _alive = 'https://alive.example';
const _alive2 = 'https://alive2.example';

http.Response _balanceResponse(String hexWei) => http.Response(
      '{"jsonrpc":"2.0","id":1,"result":"$hexWei"}',
      200,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test('首选端点 503：自动回落下一个端点并拿到余额', () async {
    final hits = <String>[];
    final client = EthRpcClient(
      rpcUrl: _dead,
      urls: const [_alive],
      httpClient: MockClient((request) async {
        hits.add(request.url.host);
        if (request.url.host == 'dead.example') {
          return http.Response('service unavailable', 503);
        }
        return _balanceResponse('0xde0b6b3a7640000');
      }),
    );

    final balance = await client.getBalance(
      '0x0000000000000000000000000000000000000001',
    );
    expect(balance.getInWei, BigInt.parse('1000000000000000000'));
    expect(hits, ['dead.example', 'alive.example']);

    // 回落成功的端点被提到首位：第二次请求直接命中，不再先撞死端点
    hits.clear();
    await client.getBalance('0x0000000000000000000000000000000000000001');
    expect(hits, ['alive.example']);
  });

  test('所有端点都挂：抛出最后一个错误，不静默返回空值', () async {
    final client = EthRpcClient(
      rpcUrl: _dead,
      urls: const [_alive2],
      httpClient: MockClient((request) async => http.Response('down', 500)),
    );

    await expectLater(
      client.getBalance('0x0000000000000000000000000000000000000001'),
      throwsA(isA<Exception>()),
    );
  });

  test('端点列表去重：首选与列表重复时只请求一次', () async {
    final hits = <String>[];
    final client = EthRpcClient(
      rpcUrl: _alive,
      urls: const [_alive],
      httpClient: MockClient((request) async {
        hits.add(request.url.host);
        return _balanceResponse('0x1');
      }),
    );

    await client.getBalance('0x0000000000000000000000000000000000000001');
    expect(hits, ['alive.example']);
  });

  // Alchemy key 无效（2026-12-14）：实测它回 HTTP 401 + JSON-RPC error
  // -32600 `Must be authenticated!`，web3dart 把 body 里的 error 包成
  // RPCError、丢掉状态码——所以「找字符串 401」的判定永远不命中。
  group('Alchemy key 无效', () {
    const alchemy = 'https://eth-mainnet.g.alchemy.com/v2/bogus';
    const address = '0x0000000000000000000000000000000000000001';

    test('401 + Must be authenticated：本会话剔除该端点，不再每轮白撞', () async {
      var alchemyHits = 0;
      final mock = MockClient((request) async {
        if (request.url.host.contains('g.alchemy.com')) {
          alchemyHits++;
          // 真机返回体（2026-12-14 实测）
          return http.Response(
            '{"jsonrpc":"2.0","id":1,"error":{"code":-32600,"message":"Must be authenticated!"}}',
            401,
            headers: {'content-type': 'application/json'},
          );
        }
        // 公共端点也故意失败，保证每轮都会把两个端点都试一遍
        return http.Response('down', 503);
      });
      final client = EthRpcClient(
        rpcUrl: alchemy,
        urls: const [_alive],
        httpClient: mock,
      );

      for (var i = 0; i < 2; i++) {
        try {
          await client.getBalance(address);
        } catch (_) {
          // 两个端点都挂，本轮必然失败；这里只关心端点有没有被剔除
        }
      }
      expect(alchemyHits, 1, reason: '第二轮不该再去撞已剔除的 alchemy 端点');
    });

    test('普通 revert（不是认证失败）不剔除端点', () async {
      var alchemyHits = 0;
      final mock = MockClient((request) async {
        if (request.url.host.contains('g.alchemy.com')) {
          alchemyHits++;
          return http.Response(
            '{"jsonrpc":"2.0","id":1,"error":{"code":3,"message":"execution reverted: Unauthorized"}}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('down', 503);
      });
      final client = EthRpcClient(
        rpcUrl: alchemy,
        urls: const [_alive],
        httpClient: mock,
      );

      for (var i = 0; i < 2; i++) {
        try {
          await client.getBalance(address);
        } catch (_) {}
      }
      expect(alchemyHits, 2, reason: '合约 revert 不是 key 问题，端点要留着');
    });

    test('-32600 但 message 与认证无关：不剔除（防普通 Invalid Request 误杀）', () async {
      var alchemyHits = 0;
      final mock = MockClient((request) async {
        if (request.url.host.contains('g.alchemy.com')) {
          alchemyHits++;
          // 同样的 -32600，但语义是「请求畸形」而非认证失败
          return http.Response(
            '{"jsonrpc":"2.0","id":1,"error":{"code":-32600,"message":"Invalid request"}}',
            400,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('down', 503);
      });
      final client = EthRpcClient(
        rpcUrl: alchemy,
        urls: const [_alive],
        httpClient: mock,
      );

      for (var i = 0; i < 2; i++) {
        try {
          await client.getBalance(address);
        } catch (_) {}
      }
      expect(alchemyHits, 2, reason: '-32600 非认证语义不该剔除端点');
    });
  });

  // 错误详情会一路传到 UI / 日志（WalletError.detail），Alchemy 的 key 在
  // URL 里：任何一处出口都不能把 /v2/<key> 原样带出去（2026-12-14）。
  test('WalletError.detail 里的 /v2/<key> 被掩码', () async {
    const secret = 'https://eth-mainnet.g.alchemy.com/v2/supersecret';
    final client = EthRpcClient(
      rpcUrl: _dead,
      urls: const [secret],
      httpClient: MockClient((request) async {
        if (request.url.host == 'dead.example') {
          return http.Response('down', 503);
        }
        // http.ClientException 的 toString 会带上完整 URI（含 key）
        throw http.ClientException(
          'Connection closed before full header',
          request.url,
        );
      }),
    );

    try {
      await client.getBalance('0x0000000000000000000000000000000000000001');
      fail('两个端点都失败，应该抛 WalletError');
    } on WalletError catch (error) {
      expect(error.detail, isNotNull);
      expect(error.detail, isNot(contains('supersecret')));
      expect(error.detail, contains('/v2/***'));
    }
  });
}

// EVM RPC 端点回落回归（2026-12-13 评审 P0 后补）：首选端点挂掉/报错时
// 自动换下一个端点，且换成功的端点会被记住，后续请求不再先去撞死端点。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/rpc_client.dart';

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
}

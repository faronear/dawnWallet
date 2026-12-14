// toncenter 节流闸（2026-12-13）：免费档同一 IP 连发第 3 个请求即 429
// "Ratelimit exceed"，实测导致「列表里 TON 及其代币老是失败、点进弹层却成功」
// （弹层只发一个请求）。这里锁行为：同 host 串行 + 有间隔 + 429 退避重试一次。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:dawn_wallet/wallet/ton_api_gate.dart';

void main() {
  test('未配置 API key：节流间隔按 1 req/s 档位，且不带鉴权头', () {
    // 免费档无 key 1 req/s；配了 key 会变成 120ms + X-API-Key
    expect(kToncenterApiKey, isEmpty, reason: '测试环境不该有真实 key');
    expect(kToncenterTestnetApiKey, isEmpty);
    expect(TonApiGate.minGapFor('toncenter.com'),
        const Duration(milliseconds: 1200));
    expect(TonApiGate.minGapFor('testnet.toncenter.com'),
        const Duration(milliseconds: 1200));
    expect(TonApiGate.headersFor('toncenter.com'), isEmpty);
    expect(TonApiGate.headersFor('testnet.toncenter.com'), isEmpty);
  });

  test('主网/测试网 key 按 host 取，不会串用', () {
    // 两个网络各一把 key（官方：Each network requires its own key）。
    // 这里只验证选择逻辑本身：测试网 host 走测试网 key 分支。
    expect(TonApiGate.apiKeyFor('toncenter.com'), kToncenterApiKey);
    expect(TonApiGate.apiKeyFor('testnet.toncenter.com'),
        kToncenterTestnetApiKey);
  });

  test('同一 host 串行执行，且相邻请求留出最小间隔', () async {
    final order = <String>[];
    var running = 0;
    var maxRunning = 0;

    Future<void> job(String name) => TonApiGate.instance.run('host-a', () async {
          running++;
          maxRunning = maxRunning > running ? maxRunning : running;
          order.add(name);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          running--;
        });

    final startedAt = DateTime.now();
    await Future.wait([job('1'), job('2'), job('3')]);
    final elapsed = DateTime.now().difference(startedAt);

    expect(maxRunning, 1, reason: '不能并发打同一个 toncenter 额度');
    expect(order, ['1', '2', '3'], reason: '按调用顺序排队');
    // 3 个请求 = 2 个间隔；留些抖动余量
    expect(
      elapsed,
      greaterThanOrEqualTo(
        TonApiGate.minGapFor('host-a') * 2 - const Duration(milliseconds: 100),
      ),
    );
  });

  test('不同 host 各自排队，互不阻塞', () async {
    final order = <String>[];
    await Future.wait([
      TonApiGate.instance.run('host-b', () async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        order.add('b');
      }),
      TonApiGate.instance.run('host-c', () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        order.add('c');
      }),
    ]);
    expect(order, ['c', 'b'], reason: '主网/测试网是不同 host，各自独立排队');
  });

  test('429 退避后重试一次', () async {
    var calls = 0;
    final result = await TonApiGate.instance.run<String>(
      'host-d',
      () async {
        calls++;
        return calls == 1 ? 'rate-limited' : 'ok';
      },
      rateLimited: (response) => response == 'rate-limited',
    );
    expect(result, 'ok');
    expect(calls, 2);
  });

  test('重试仍 429 时原样返回，由调用方决定怎么报错', () async {
    var calls = 0;
    final result = await TonApiGate.instance.run<String>(
      'host-e',
      () async {
        calls++;
        return 'rate-limited';
      },
      rateLimited: (response) => response == 'rate-limited',
    );
    expect(result, 'rate-limited');
    expect(calls, 2, reason: '只重试一次，不无限循环');
  });

  group('key 无效自愈（2026-12-14）', () {
    setUp(TonApiGate.instance.resetForTest);
    tearDown(TonApiGate.instance.resetForTest);

    test('401：标记 host、免 key 重试一次、间隔落回 1 req/s', () async {
      TonApiGate.keyOverridesForTest['auth.example'] = 'bogus';
      expect(TonApiGate.headersFor('auth.example'),
          {'X-API-Key': 'bogus'});
      expect(TonApiGate.minGapFor('auth.example'),
          const Duration(milliseconds: 120));

      var calls = 0;
      final headersPerCall = <Map<String, String>>[];
      final result = await TonApiGate.instance.run<http.Response>(
        'auth.example',
        () async {
          calls++;
          headersPerCall.add(TonApiGate.headersFor('auth.example'));
          return calls == 1
              ? http.Response(
                  '{"ok":false,"error":"API key does not exist","code":401}',
                  401,
                )
              : http.Response('{"ok":true}', 200);
        },
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
      );

      expect(result.statusCode, 200);
      expect(calls, 2);
      expect(headersPerCall.first, {'X-API-Key': 'bogus'});
      expect(headersPerCall.last, isEmpty, reason: '重试必须已经不带 key');
      expect(TonApiGate.headersFor('auth.example'), isEmpty);
      expect(TonApiGate.minGapFor('auth.example'),
          const Duration(milliseconds: 1200));
    });

    test('markBadKeyOn 认可的 401：同样拉黑 + 免 key 重试（生产主路径）', () async {
      // 生产侧（ton_client/jetton_client）都传 markBadKeyOn 只认 401——
      // 这条「认可 → 拉黑 + 免 key 重试」的核心分支必须有回归防护
      TonApiGate.keyOverridesForTest['auth2.example'] = 'bogus';

      var calls = 0;
      final headersPerCall = <Map<String, String>>[];
      final result = await TonApiGate.instance.run<http.Response>(
        'auth2.example',
        () async {
          calls++;
          headersPerCall.add(TonApiGate.headersFor('auth2.example'));
          return calls == 1
              ? http.Response(
                  '{"ok":false,"error":"API key does not exist","code":401}',
                  401,
                )
              : http.Response('{"ok":true}', 200);
        },
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );

      expect(result.statusCode, 200);
      expect(calls, 2);
      expect(headersPerCall.first, {'X-API-Key': 'bogus'});
      expect(headersPerCall.last, isEmpty, reason: '重试必须已经不带 key');
      expect(TonApiGate.headersFor('auth2.example'), isEmpty);
    });

    test('403 不认定为坏 key：不重试、不拉黑、请求头不变', () async {
      // 403 可能是 CDN/WAF 封禁而非 key 无效。不拉黑时不重试——没标记时
      // headersFor 还是同一把 key，重试只是原样再打一次（2026-12-14 评审）。
      TonApiGate.keyOverridesForTest['waf.example'] = 'bogus';
      var calls = 0;
      final keys = <String?>[];
      final result = await TonApiGate.instance.run<http.Response>(
        'waf.example',
        () async {
          calls++;
          keys.add(TonApiGate.headersFor('waf.example')['X-API-Key']);
          return http.Response('forbidden', 403);
        },
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );
      expect(result.statusCode, 403);
      expect(calls, 1, reason: '不拉黑就别重试，重试是同一个请求');
      expect(keys, ['bogus']);
      expect(TonApiGate.headersFor('waf.example'), {'X-API-Key': 'bogus'});
      expect(TonApiGate.minGapFor('waf.example'),
          const Duration(milliseconds: 120));
    });

    test('未传 markBadKeyOn 时 401/403 都拉黑；重试仍 401 就原样返回', () async {
      TonApiGate.keyOverridesForTest['blocked.example'] = 'bogus';
      var calls = 0;
      final result = await TonApiGate.instance.run<http.Response>(
        'blocked.example',
        () async {
          calls++;
          return http.Response('forbidden', 403);
        },
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
      );
      expect(result.statusCode, 403);
      expect(calls, 2, reason: '只免 key 重试一次，不无限重试');
      expect(TonApiGate.headersFor('blocked.example'), isEmpty);
    });
  });
}

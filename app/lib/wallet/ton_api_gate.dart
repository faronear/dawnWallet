/// toncenter 的请求节流闸（2026-12-13）。
///
/// 限额（docs.ton.org/api/rate-limit）：**无 key 1 req/s**；免费 key 10 req/s
/// （@toncenter 机器人领，1 token/网络）；Plus 25、Advanced 100。没有 key 时
/// 实测连发第 3 个请求立刻 429 "Ratelimit exceed"——而资产页一轮刷新要打
/// 1 个 TON 余额 + N 个 jetton，全部命中同一额度 → TON 及其代币「列表里
/// 老是失败、点进弹层却能成功」（弹层只发一个请求）。
///
/// 这里做两件事：
/// 1. 同一 host 串行 + 相邻请求间隔 [minGap]（免费档约 1 req/s；
///    主网/测试网是不同 host，各自独立排队）；
/// 2. 命中 429 时退避一次重试（[retryBackoff]），把偶发限流吃掉。
library;

import 'dart:async';

/// toncenter API key：**主网/测试网是两把不同的 key**（官方原文
/// "Each network requires its own key"；Free 档每个网络各 1 把）。
/// 编译期注入：--dart-define-from-file=localConfig.*.json 的
/// APIKEY_TONCENTER（主网）/ APIKEY_TONCENTER_TESTNET（测试网）。
/// 空 = 该网络匿名 1 req/s；填了 = 10 req/s。
/// key 属机密：不硬编码、不入 git（localConfig.*.json 已 gitignore）。
const String kToncenterApiKey = String.fromEnvironment('APIKEY_TONCENTER');
const String kToncenterTestnetApiKey =
    String.fromEnvironment('APIKEY_TONCENTER_TESTNET');

class TonApiGate {
  TonApiGate._();

  /// 全局单例：资产页自动刷新、弹层 31s 刷新、jetton 查询共用同一道闸。
  static final TonApiGate instance = TonApiGate._();

  /// 某个 host 对应的 key：测试网 host 用测试网的 key，其余用主网的。
  /// 拿错了 key 官方会当「没有有效 key」→ 掉回 1 req/s 甚至 401。
  static String apiKeyFor(String host) =>
      host.startsWith('testnet.') ? kToncenterTestnetApiKey : kToncenterApiKey;

  /// 同一 host 两次请求之间的最小间隔。
  /// 该网络无 key：1 req/s（留 200ms 余量）；有 key：10 req/s（留 20ms 余量）。
  /// 串行仍然保留——额度按「所有请求之和」算，并发没好处，只会更容易撞限流。
  static Duration minGapFor(String host) =>
      apiKeyFor(host).isEmpty
          ? const Duration(milliseconds: 1200)
          : const Duration(milliseconds: 120);

  /// 公共请求头：该 host 有 key 就带 `X-API-Key`。
  static Map<String, String> headersFor(String host) {
    final key = apiKeyFor(host);
    return {if (key.isNotEmpty) 'X-API-Key': key};
  }

  /// 撞上 429 后的退避时长。
  static const Duration retryBackoff = Duration(milliseconds: 1500);

  /// host → 排队尾部（保证串行）。
  final Map<String, Future<void>> _queues = {};

  /// host → 上一次请求结束的时刻（用于算间隔）。
  final Map<String, DateTime> _lastFinished = {};

  /// 排队执行一次请求。[rateLimited] 判定返回值是否为限流响应，
  /// 命中则退避后重试一次（重试仍失败就原样返回，由调用方处理）。
  Future<T> run<T>(
    String host,
    Future<T> Function() action, {
    bool Function(T result)? rateLimited,
  }) async {
    final previous = _queues[host] ?? Future<void>.value();
    final slot = Completer<void>();
    _queues[host] = slot.future;
    try {
      await previous;
      final last = _lastFinished[host];
      if (last != null) {
        final gap = minGapFor(host);
        final elapsed = DateTime.now().difference(last);
        if (elapsed < gap) {
          await Future<void>.delayed(gap - elapsed);
        }
      }
      var result = await action();
      if (rateLimited != null && rateLimited(result)) {
        await Future<void>.delayed(retryBackoff);
        result = await action();
      }
      return result;
    } finally {
      _lastFinished[host] = DateTime.now();
      if (!slot.isCompleted) slot.complete();
    }
  }

  /// 仅测试用：清空队列与时间戳（2026-12-13）。widget 测试的 FakeAsync
  /// zone 在用例结束时销毁，队列里挂着的 Future.delayed 永远不会完成；
  /// 下一个用例链到这个死 future 会永久挂起（TON 查询卡死 → 刷新钮停在
  /// 转圈态）。每个用例开始前重置。
  void resetForTest() {
    _queues.clear();
    _lastFinished.clear();
  }
}

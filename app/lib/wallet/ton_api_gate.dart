/// toncenter 免费档的请求节流闸（2026-12-13）。
///
/// 实测（同一 IP、无 API key）：连发三个请求，第 3 个立刻 429
/// "Ratelimit exceed"。资产页一轮刷新要打 2 个 TON 原生余额 + N 个 jetton，
/// 全部命中同一个额度 → TON 及其代币「列表里老是失败、点进弹层却能成功」
/// （弹层只发一个请求，不撞限流）。
///
/// 这里做两件事：
/// 1. 同一 host 串行 + 相邻请求间隔 [minGap]（免费档约 1 req/s；
///    主网/测试网是不同 host，各自独立排队）；
/// 2. 命中 429 时退避一次重试（[retryBackoff]），把偶发限流吃掉。
library;

import 'dart:async';

class TonApiGate {
  TonApiGate._();

  /// 全局单例：资产页自动刷新、弹层 31s 刷新、jetton 查询共用同一道闸。
  static final TonApiGate instance = TonApiGate._();

  /// 同一 host 两次请求之间的最小间隔。
  static const Duration minGap = Duration(milliseconds: 1200);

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
        final elapsed = DateTime.now().difference(last);
        if (elapsed < minGap) {
          await Future<void>.delayed(minGap - elapsed);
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
}

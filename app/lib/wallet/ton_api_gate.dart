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

import 'package:flutter/foundation.dart';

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
  /// key 无效（401/403）的 host：本会话内降级为免 key 请求（2026-12-14，
  /// 老板把 testnet key 错配给主网实测出来的场景）。应用重启后重新尝 key。
  static final Set<String> _badKeyHosts = {};

  /// 测试用：给某个 host 指定 key（正式运行只看编译期常量）。401 自愈
  /// 路径必须「本来有 key」才测得出来（2026-12-14）。
  @visibleForTesting
  static final Map<String, String> keyOverridesForTest = {};

  /// 某个 host 该用哪把 key：测试可覆盖，正式运行只看编译期常量。
  /// kReleaseMode 短路：release 包编译期把测试钩子读取消掉，正式包里
  /// 物理上不可能被注入（2026-12-14 评审 #7）。
  static String apiKeyFor(String host) {
    final override =
        kReleaseMode ? null : keyOverridesForTest[host];
    if (override != null) return override;
    return host.startsWith('testnet.')
        ? kToncenterTestnetApiKey
        : kToncenterApiKey;
  }

  /// 同一 host 两次请求之间的最小间隔。
  /// 该网络无 key：1 req/s（留 200ms 余量）；有 key：10 req/s（留 20ms 余量）。
  /// 串行仍然保留——额度按「所有请求之和」算，并发没好处，只会更容易撞限流。
  /// key 已被认定无效的 host 同样落免 key 档。
  static Duration minGapFor(String host) =>
      apiKeyFor(host).isEmpty || _badKeyHosts.contains(host)
          ? const Duration(milliseconds: 1200)
          : const Duration(milliseconds: 120);

  /// 公共请求头：该 host 有 key 就带 `X-API-Key`；key 已被认定无效则不带
  /// （toncenter 对无效 key 回 401，带错 key 比不带还糟）。
  static Map<String, String> headersFor(String host) {
    if (_badKeyHosts.contains(host)) return const {};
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
  /// [authRejected] 判定是否 key 无效（401/403）：命中且被 [markBadKeyOn]
  /// 认可时，把 host 记入坏 key 名单并立即免 key 重试一次（2026-12-14
  /// 老板实测 key 错配场景——配错 key 比不带 key 还糟）。
  /// [markBadKeyOn]：进一步筛「哪些响应算 key 无效要拉黑」——403 可能是
  /// CDN/WAF 封禁而非 key 无效，拉黑会让本会话 TON 查询全降到 1 req/s。
  /// 不认可时**不重试**（未标记时请求头不变，重复请求没有意义）。
  Future<T> run<T>(
    String host,
    Future<T> Function() action, {
    bool Function(T result)? rateLimited,
    bool Function(T result)? authRejected,
    bool Function(T result)? markBadKeyOn,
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
      if (authRejected != null && authRejected(result)) {
        // 标记后重试：action 闭包内 headersFor/minGapFor 查坏名单，
        // 自动落到免 key 方式。
        // [markBadKeyOn] 为假 = 这次不认定为坏 key（例如 403 可能是
        // CDN/WAF 封禁）：那就**不重试**——没标记时 headersFor 还是返回
        // 同一把 key，重试等于原样再打一次同样的请求（2026-12-14 评审）。
        if (markBadKeyOn == null || markBadKeyOn(result)) {
          _badKeyHosts.add(host);
          result = await action();
        }
      } else if (rateLimited != null && rateLimited(result)) {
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
    // 静态状态（坏 key 名单 / 测试 key）一并清掉，用例之间互不污染
    _badKeyHosts.clear();
    keyOverridesForTest.clear();
  }
}

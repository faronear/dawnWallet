/// TON 余额查询客户端（2026-12-06）。
///
/// 职责：按地址查 balance（nanoton，TON 最小单位）。只做只读查询——转账
/// 不在这里（首版范围同 BTC 先例：地址派生 + 余额 + 收款）。
///
/// 端点：toncenter v2（主网 toncenter.com / 测试网 testnet.toncenter.com，
/// 2026-12-06 实测免 key 可用，返回 raw.fullAccountState.balance 字符串
/// 单位 nanoton）。toncenter 限流较严（无 key 约 1 次/秒）——资产页单账户
/// 单次查询频率够用；连续刷新失败显示 '--' 即可。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ton_api_gate.dart';
import 'wallet_error.dart';

/// TON 公共 API 端点（顺序即优先级；主网/测试网各自独立）。
const List<String> tonMainnetApis = ['https://toncenter.com/api/v2'];

const List<String> tonTestnetApis = ['https://testnet.toncenter.com/api/v2'];

/// 单次请求超时：节点无响应时不能让转账/余额查询无限转圈。
const Duration _tonHttpTimeout = Duration(seconds: 15);

/// 1 TON = 10^9 nanoton。
const int tonNanotonPerUnit = 1000000000;

/// 查一个 TON 地址的余额（nanoton）。[testnet] 选测试网端点。
///
/// toncenter v2 `getAddressInformation` 返回 `{ok, result: {balance: "<nanoton>"}}`；
/// 未上链地址（从未收款）返回 ok:true + balance "0"（不会 404）。
Future<int> fetchTonBalanceNanoton(
  String address, {
  bool testnet = false,
  http.Client? client,
  void Function(String source)? onSource,
}) async {
  final http.Client c = client ?? http.Client();
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    final uri = Uri.parse('$base/getAddressInformation?address=$address');
    try {
      // 走 toncenter 节流闸：与 sendBoc/runGetMethod 共用同一 host 串行
      // 队列，余额查询不再插队击穿 1 req/s 限额（2026-12-13 评审）
      final res = await TonApiGate.instance.run(
        uri.host,
        () => c
            .get(uri, headers: TonApiGate.headersFor(uri.host))
            .timeout(_tonHttpTimeout),
        rateLimited: (response) => response.statusCode == 429,
        // 只认 401 为坏 key：403 可能是 CDN/WAF 封禁，拉黑会让本会话
        // 所有 TON 查询降到 1 req/s；且与 jetton 的判定保持一致
        // （2026-12-14 评审：同一个 host 不能两套规则）
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final result = json['result'] as Map<String, dynamic>;
      onSource?.call(base);
      return int.parse(result['balance'] as String);
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'TON balance: $lastError');
}

/// nanoton → TON 显示串（截断 9 位小数，不四舍五入——钱包惯例），
/// 小数末尾的 0 省略不显示（老板 2026-12-09：与 toEtherString 同策略，
/// 整数则不带小数点）。
String nanotonToTonString(int nanoton, {int fractionDigits = 9}) {
  final whole = nanoton ~/ tonNanotonPerUnit;
  // 全程 BigInt 运算（int 与 BigInt 不能直接混算）
  final frac =
      (BigInt.from(nanoton % tonNanotonPerUnit) *
          BigInt.from(10).pow(fractionDigits)) ~/
      BigInt.from(tonNanotonPerUnit);
  var fracStr = frac.toString().padLeft(fractionDigits, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
  return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
}

/// 广播签名后的外部消息 BOC（base64）到 toncenter v2 `sendBoc`。
/// 返回 true 表示端点接受；链上执行结果（交易哈希/失败原因）需另行查账
/// ——toncenter v2 sendBoc 只回 `{@type: sendBocResult}` 不带哈希。
Future<bool> sendTonBoc(String bocBase64, {bool testnet = false}) async {
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final uri = Uri.parse('$base/sendBoc');
      // 走 toncenter 节流闸：免费档同一 IP 约 1 req/s，连发必 429（见 ton_api_gate）
      final res = await TonApiGate.instance.run(
        uri.host,
        () => http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                ...TonApiGate.headersFor(uri.host),
              },
              body: jsonEncode({'boc': bocBase64}),
            )
            .timeout(_tonHttpTimeout),
        rateLimited: (response) => response.statusCode == 429,
        // 只认 401 为坏 key：403 可能是 CDN/WAF 封禁，拉黑会让本会话
        // 所有 TON 查询降到 1 req/s；且与 jetton 的判定保持一致
        // （2026-12-14 评审：同一个 host 不能两套规则）
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );
      if (res.statusCode != 200) {
        // 带上响应正文：toncenter 500 的正文里有 liteserver 真实拒绝原因
        // （timeout / can't apply external message 等），只报状态码没法定位。
        // 正文可能是 HTML/超长，截断到 200 字符——它最终会显示在转账进度行上。
        final bodyRunes = res.body.runes;
        final detail = bodyRunes.length > 200
            ? '${String.fromCharCodes(bodyRunes.take(200))}…'
            : res.body;
        throw Exception('HTTP ${res.statusCode} $detail');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      return true;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw WalletError(WalletErrorCode.broadcastFailed, 'TON sendBoc: $lastError');
}

/// 查钱包合约当前 seqno（toncenter v2 runGetMethod "seqno"）。
/// 未部署地址（无 code）返回 0——首笔交易带 StateInit 部署钱包。
Future<int> fetchTonSeqno(String address, {bool testnet = false}) async {
  // 用顶层 http.post（每次自动关连接）——原先自建 http.Client 从不 close，
  // 每次转账查 seqno 泄漏一个客户端（老板 2026-12-12 审查发现）。
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    try {
      final uri = Uri.parse('$base/runGetMethod');
      final res = await TonApiGate.instance.run(
        uri.host,
        () => http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                ...TonApiGate.headersFor(uri.host),
              },
              body: jsonEncode({
                'address': address,
                'method': 'seqno',
                'stack': [],
              }),
            )
            .timeout(_tonHttpTimeout),
        rateLimited: (response) => response.statusCode == 429,
        // 只认 401 为坏 key：403 可能是 CDN/WAF 封禁，拉黑会让本会话
        // 所有 TON 查询降到 1 req/s；且与 jetton 的判定保持一致
        // （2026-12-14 评审：同一个 host 不能两套规则）
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final result = json['result'] as Map<String, dynamic>;
      // 未部署合约：exit_code -1 或 stack 空
      if (result['exit_code'] != 0) return 0;
      final stack = (result['stack'] as List).cast<List>();
      if (stack.isEmpty) return 0;
      // seqno 是 uint257：['num', '0x...']
      final cell = (stack.first.last as String?) ?? '0x0';
      return BigInt.parse(
        cell.startsWith('0x') ? cell.substring(2) : cell,
        radix: 16,
      ).toInt();
    } catch (e) {
      lastError = e;
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'TON seqno: $lastError');
}

/// 交易哈希归一成 hex（64 字符小写）。toncenter 给的是 base64；已经是 hex
/// （或解不出 32 字节）就原样返回，避免过度转换。公开给测试用（纯函数）。
String tonTxHashToHex(String hash) {
  try {
    final bytes = base64Decode(hash);
    if (bytes.length == 32) {
      return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
  } on FormatException {
    // 不是合法 base64：多半已经是 hex，原样用
  }
  return hash;
}

/// 查钱包地址最新一笔交易的哈希（toncenter v2 `getTransactions`，limit=1）。
///
/// 用途：转账确认后拼交易详情链接——sendBoc 不回哈希，确认轮询发现 seqno
/// 前进后调本函数，最新一笔即触发 seqno 变化的那笔（本次转账）。同一钱包
/// 数秒内并发再发一笔才可能错位，弹层轮询场景可忽略。
Future<String> fetchTonLastTxHash(
  String address, {
  bool testnet = false,
}) async {
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    final uri = Uri.parse('$base/getTransactions?address=$address&limit=1');
    try {
      // 走 toncenter 节流闸：与余额/seqno 同一 host 串行队列（1 req/s）
      final res = await TonApiGate.instance.run(
        uri.host,
        () => http
            .get(uri, headers: TonApiGate.headersFor(uri.host))
            .timeout(_tonHttpTimeout),
        rateLimited: (response) => response.statusCode == 429,
        authRejected: (response) =>
            response.statusCode == 401 || response.statusCode == 403,
        markBadKeyOn: (response) => response.statusCode == 401,
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) {
        throw Exception('toncenter: ${json['error']}');
      }
      final list = json['result'] as List;
      if (list.isEmpty) {
        throw Exception('toncenter: no transactions');
      }
      final tx = list.first as Map<String, dynamic>;
      final txHash = (tx['transaction_id'] as Map<String, dynamic>)['hash'];
      if (txHash is! String || txHash.isEmpty) {
        throw Exception('toncenter: tx hash missing');
      }
      // toncenter v2 的 transaction_id.hash 是 **base64**（含 `/`、`+`、`=`）：
      // 直接拼进 URL 路径会被折叠/截断——实测 74% 的哈希含 `/`，
      // tonviewer 会 308 跳到丢掉首字符的路径然后 404（2026-12-14 实测）。
      // 统一转成 hex 再返回；tonviewer/tonapi 都以 hex 为准。
      return tonTxHashToHex(txHash);
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw WalletError(
    WalletErrorCode.queryFailed,
    'TON last tx hash: $lastError',
  );
}

/// 解析 toncenter v3 `traces` 响应：检查整条消息链是否有交易 aborted /
/// compute exit_code != 0 / **action 失败**（余额不足时 compute 成功但发消息
/// 的 action 阶段失败）/ 入站消息 bounced。
///
/// [verified] = 是否真的解析到了交易；取不到时不该当成「成功」，由调用方
/// 降级为「已上链、结果待核实」（老板 2026-12-16）。
({bool failed, bool verified}) parseTonTraceOutcome(Map<String, dynamic> json) {
  // toncenter v3 实测返回 traces，官方文档示例写 result——两种都接，避免
  // 键名差异让所有转账永远停在「未验证」（审查 P2，老板 2026-12-16）。
  final traces = (json['traces'] ?? json['result']) as List?;
  if (traces == null || traces.isEmpty) {
    return (failed: false, verified: false);
  }
  final trace = traces.first as Map<String, dynamic>;
  // v3 的 trace 可能只包含已被 indexer 收录的上游交易（下游 jetton wallet
  // 执行 / bounce 还没落进索引）。这时只看外层钱包 exit 0 就报「已确认」，
  // 而 709 等失败恰好在下游，tonviewer 等 trace 完整后才显示 Failed。
  // 所以未完整的 trace 一律不算核实成功，交给调用方延时补查（老板 2026-12-24）。
  final traceInfo = trace['trace_info'] as Map<String, dynamic>?;
  final traceState = traceInfo?['trace_state'] as String?;
  final incomplete = trace['is_incomplete'] == true ||
      (traceState != null && traceState != 'complete') ||
      (traceInfo?['pending_messages'] as num? ?? 0) > 0;
  final transactions = trace['transactions'] as Map<String, dynamic>?;
  if (transactions == null || transactions.isEmpty) {
    return (failed: false, verified: false);
  }

  var verified = false;
  var failed = false;
  for (final value in transactions.values) {
    final tx = value as Map<String, dynamic>;
    final description = tx['description'] as Map<String, dynamic>? ?? {};
    // v3 主网/测试网字段名可能是 compute_ph 或 computePhase，两种都认
    final compute =
        (description['compute_ph'] ?? description['computePhase'])
            as Map<String, dynamic>? ??
        const <String, dynamic>{};
    // 只有拿到 compute phase 才算「验证过」：仅有 description（storage /
    // tick-tock 等）的交易没有执行结果，不能据此报确认成功（审查 P2）。
    if (compute.isEmpty) continue;
    verified = true;
    if (description['aborted'] == true) failed = true;
    if (compute['success'] == false || compute['skipped'] == true) {
      failed = true;
    }
    final exitCode = compute['exit_code'] ?? compute['exitCode'];
    if (exitCode is num && exitCode != 0) failed = true;
    if (exitCode is String && exitCode.isNotEmpty && exitCode != '0') {
      failed = true;
    }
    // action 阶段：余额不足时 compute exit_code 仍是 0，但 action.success=false /
    // no_funds=true / result_code != 0——TON 原生转账余额不足正是这种（老板
    // 2026-12-16 实测：探浏览器 failed，我们却报 Confirmed）。
    final action =
        (description['action'] ?? description['action_phase'])
            as Map<String, dynamic>? ??
        const <String, dynamic>{};
    if (action['success'] == false ||
        action['no_funds'] == true ||
        action['valid'] == false) {
      failed = true;
    }
    // 实测（老板 2026-12-20 testnet GRAM 2.67）：金额被按 18 位小数编码成
    // 2.67e9 GRAM，余额不够——但 action.success=true、no_funds=false、
    // result_code=0，只有 skipped_actions=1 / msgs_created=0 表明转账根本
    // 没发出去，浏览器判 Failed。不能只看 success/no_funds（审查 P2 遗漏）。
    final skipped = action['skipped_actions'] ?? action['skippedActions'];
    final msgsCreated = action['msgs_created'] ?? action['msgsCreated'];
    final totActions = action['tot_actions'] ?? action['totActions'];
    if (skipped is num && skipped > 0) failed = true;
    if (skipped is String && skipped.isNotEmpty && skipped != '0') {
      failed = true;
    }
    if (totActions is num &&
        totActions > 0 &&
        msgsCreated is num &&
        msgsCreated == 0) {
      failed = true;
    }
    final resultCode = action['result_code'];
    if (resultCode is num && resultCode != 0) failed = true;
    if (resultCode is String && resultCode.isNotEmpty && resultCode != '0') {
      failed = true;
    }

    final inMsg = tx['in_msg'] as Map<String, dynamic>? ?? {};
    if (inMsg['bounced'] == true) failed = true;
  }
  // 已经发现失败时即便 trace 不完整也足以判失败；未发现失败但 trace 不完整
  // 不能冒充成功，返回未核实让调用方补查。
  return (failed: failed, verified: verified && !incomplete);
}

/// 用本次交易哈希查 toncenter v3 traces，判定整条消息链的执行结果。
/// 网络/端点失败返回 null（不代表成功），由调用方降级处理。
Future<({bool failed, bool verified})?> fetchTonTraceOutcome(
  String txHashHex, {
  bool testnet = false,
}) async {
  final uri = Uri.https(
    testnet ? 'testnet.toncenter.com' : 'toncenter.com',
    '/api/v3/traces',
    {'tx_hash': txHashHex, 'limit': '1'},
  );
  try {
    final res = await TonApiGate.instance.run<http.Response>(
      uri.host,
      () => http
          .get(uri, headers: TonApiGate.headersFor(uri.host))
          .timeout(_tonHttpTimeout),
      rateLimited: (response) => response.statusCode == 429,
      authRejected: (response) =>
          response.statusCode == 401 || response.statusCode == 403,
      markBadKeyOn: (response) => response.statusCode == 401,
    );
    if (res.statusCode != 200) return null;
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return parseTonTraceOutcome(json);
  } catch (_) {
    return null;
  }
}

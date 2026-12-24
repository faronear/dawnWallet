/// TON 测试网水龙头客户端（2026-12-13）。
///
/// 渠道：Acton faucet（https://faucet.ton.org/，ton-blockchain/acton 仓库的
/// faucet 服务）。无验证码、无 API key、无需已部署钱包——客户端取 PoW
/// challenge、本地解算后提交 claim，官方限制约每 IP 24h 两次、每次 2 tGRAM。
///
/// 协议（2026-12-13 读 acton 源码 + 实测通过）：
/// 1. `POST /challenge`，body `{"address": "<测试网 friendly 地址>", "type": 1}`。
///    中间件校验严格：User-Agent 必须是纯 semver `acton/x.y.z`（带括号后缀
///    会被拒），`x-device-uid` 必须是 32/36 位 hex 或 `default`，否则空 400。
///    返回 `{version, challenge, difficulty, max_solve_ttl_seconds,
///    max_nonce_attempts}`。
/// 2. 本地解 PoW：找最小 nonce（u64 大端）使
///    `SHA256(challenge 字节 || nonce_be 字节)` 前导零位数 ≥ difficulty
///    （实测 difficulty 24 解算 14~41 秒——放 isolate 里跑，不卡 UI）。
/// 3. `POST /claim`，body `{"address", "version", "challenge", "nonce",
///    "type": 1}` → `{"message": "Your claim has been queued..."}`，
///    429 = 限流。入队后数秒到账。
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'faucet_feedback_store.dart' show FaucetStep, FaucetStepCallback;
import 'wallet_error.dart';

/// 注意不带尾斜杠：`'$tonFaucetBase/challenge'` 拼出 `//challenge` 会被
/// 服务端 302 到 actonscan 网页（2026-12-13 实测）。
const String tonFaucetBase = 'https://faucet.ton.org';

/// 服务端按 `acton/` 前缀 + 纯 semver 校验 UA；`acton/1.2.1` 是当前最新版式。
const String _userAgent = 'acton/1.2.1';

/// 设备标识（服务端拿它 + IP 做限额维度，要求 32/36 位 hex）。
///
/// 持久化是调用方的事：本模块只负责「没有持久化时进程内保持一致」（见
/// [_fallbackDeviceUid]）。2026-12-13 评审 P2：原来的随机 uid 挂在一个
/// 顶层 final 上，注释写着「每次安装稳定」，实际每次冷启动都换——服务端
/// 按 device 的 24h 限额等于摆设。
typedef FaucetDeviceIdProvider = Future<String> Function();


/// 随机生成一个 32 位 hex 设备标识。
String generateFaucetDeviceUid() {
  final rng = Random.secure();
  return List.generate(32, (_) => rng.nextInt(16).toRadixString(16)).join();
}

/// 进程内缓存的兜底 uid：存储不可用时至少保证同一次运行内身份不变。
String? _fallbackUid;
String _fallbackDeviceUid() =>
    _fallbackUid ??= generateFaucetDeviceUid();

/// 领一次测试币。[address] 必须是 TON 测试网 friendly 地址（`kQ`/`0Q` 开头，
/// 弹层展示与查余额用的同款写法）。返回服务端 message（已入队提示）。
/// 解算超时/限流/被拒均抛异常，message 里带原因。
Future<String> requestTonTestnetFaucet(
  String address, {
  FaucetDeviceIdProvider? deviceId,
  FaucetStepCallback? onStep,
}) async {
  onStep?.call(FaucetStep.challenge);
  final uid = deviceId == null ? _fallbackDeviceUid() : await deviceId();
  final headers = {
    'Content-Type': 'application/json',
    'User-Agent': _userAgent,
    'x-device-uid': uid,
    'Accept': 'application/json',
  };
  final client = http.Client();
  try {
    // 1. 取 challenge
    final challengeRes = await client
        .post(
          Uri.parse('$tonFaucetBase/challenge'),
          headers: headers,
          body: jsonEncode({'address': address, 'type': 1}),
        )
        .timeout(const Duration(seconds: 15));
    final challengeJson = _decode(challengeRes, FaucetStep.challenge);
    final version = challengeJson['version'] as int;
    final challenge = challengeJson['challenge'] as String;
    final difficulty = challengeJson['difficulty'] as int;

    // 2. 解 PoW（isolate：24 bits 约需几十秒纯循环，主线程跑会卡 UI）
    onStep?.call(FaucetStep.pow);
    final nonce = await Isolate.run(() => _solvePow(challenge, difficulty));

    // 3. 提交 claim
    onStep?.call(FaucetStep.claim);
    final claimRes = await client
        .post(
          Uri.parse('$tonFaucetBase/claim'),
          headers: headers,
          body: jsonEncode({
            'address': address,
            'version': version,
            'challenge': challenge,
            'nonce': nonce,
            'type': 1,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final claimJson = _decode(claimRes, FaucetStep.claim);
    return claimJson['message'] as String? ?? 'queued';
  } finally {
    client.close();
  }
}

/// 解析 faucet 响应；非 2xx 把服务端 error/message 带进异常（429 限流等）。
/// 只拼语言无关的阶段标识（[FaucetStep.name]）与技术细节，面向用户的文案
/// 由 UI 层按 WalletErrorCode 取 l10n（见 wallet_error.dart 约定）。
Map<String, dynamic> _decode(http.Response res, FaucetStep step) {
  final body = res.body;
  if (res.statusCode < 200 || res.statusCode >= 300) {
    String detail = 'HTTP ${res.statusCode}';
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      detail = '${json['error'] ?? json['message'] ?? detail}';
    } catch (_) {}
    throw WalletError(
      WalletErrorCode.requestFailed,
      '${step.name}: $detail',
    );
  }
  return jsonDecode(body) as Map<String, dynamic>;
}

/// PoW 解算（CPU 密集，调用方放 isolate）：最小 nonce 使
/// SHA256(challenge || nonce_be_u64) 前导零位数 ≥ [difficulty]。
int _solvePow(String challenge, int difficulty) {
  final challengeBytes = utf8.encode(challenge);
  // nonce 字节缓冲复用（int → 8 字节大端，与 acton 的 nonce.to_be_bytes 对齐）
  final nonceBytes = List<int>.filled(8, 0);
  for (var nonce = 0; nonce < 1000000000; nonce++) {
    var value = nonce;
    for (var i = 7; i >= 0; i--) {
      nonceBytes[i] = value & 0xff;
      value >>= 8;
    }
    final digest =
        sha256.convert([...challengeBytes, ...nonceBytes]).bytes;
    var zeros = 0;
    for (final byte in digest) {
      if (byte == 0) {
        zeros += 8;
      } else {
        zeros += 8 - byte.bitLength;
        break;
      }
    }
    if (zeros >= difficulty) return nonce;
  }
  throw WalletError(WalletErrorCode.requestFailed, 'pow: nonce limit');
}

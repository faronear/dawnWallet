/// Bitcoin testnet3 水龙头客户端（2026-12-14）。
///
/// 渠道：Satloot faucet（https://faucet.satloot.com，开源、免 key、免登录，
/// 实测池子余额充足且 API 可用）。只发 testnet3 的 tBTC——与本项目
/// `bitcoin-testnet` 的地址体系（tb1/m/n/2）一致；注意别用 testnet4 的水龙头，
/// 那是另一条链。
///
/// 协议（2026-12-14 读官方 API 文档 + 实测）：
/// 1. `GET /api/challenge` → `{token, sig, bits}`，token 单次有效、10 分钟过期；
/// 2. 本地解 PoW：最小 nonce 使 `SHA256(token + ':' + nonce)` 前导零位数 ≥ bits
///    （默认 17 位，约 1~3 秒；放 isolate 里跑，不卡 UI）；
/// 3. `POST /api/claim`，form 表单：`address / amount_sat / token / sig / nonce /
///    lang` → `{ok:true, txid, amount_sat, explorer}`。
///    限额：每地址/IP 24h 一次、池子每日总量上限；接收地址已有 >0.02 tBTC 会被拒。
library;

import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'faucet_feedback_store.dart' show FaucetStep, FaucetStepCallback;
import 'wallet_error.dart';

const String btcFaucetBase = 'https://faucet.satloot.com';

/// 每次领取固定 10000 sat（服务端默认额度，范围 10000~50000）。
const int btcFaucetPayoutSat = 10000;

/// 领一次 Bitcoin testnet3 测试币。[address] 用弹层当前展示的收款地址
/// （SegWit `tb1…` 或 Legacy `m/n/2…` 都可以）。返回交易哈希。
///
/// [client] 可注入以便测试；不传时自己创建并关闭。
Future<String> requestBtcTestnetFaucet(
  String address, {
  http.Client? client,
  FaucetStepCallback? onStep,
  String lang = 'zh',
}) async {
  final httpClient = client ?? http.Client();
  try {
    onStep?.call(FaucetStep.challenge);
    final challengeRes = await httpClient
        .get(Uri.parse('$btcFaucetBase/api/challenge'))
        .timeout(const Duration(seconds: 15));
    final challenge = _decode(challengeRes, FaucetStep.challenge);
    final token = challenge['token'] as String;
    final sig = challenge['sig'] as String;
    final bits = challenge['bits'] as int;

    // 17 位 PoW 约 1~3 秒纯循环，放 isolate，别占 UI 线程（与 TON 同策略）
    onStep?.call(FaucetStep.pow);
    final nonce = await Isolate.run(() => _solveBtcFaucetPow(token, bits));

    onStep?.call(FaucetStep.claim);
    final claimRes = await httpClient
        .post(
          Uri.parse('$btcFaucetBase/api/claim'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'address': address,
            'amount_sat': '$btcFaucetPayoutSat',
            'token': token,
            'sig': sig,
            'nonce': '$nonce',
            'lang': lang,
          },
        )
        .timeout(const Duration(seconds: 20));
    final claim = _decode(claimRes, FaucetStep.claim);
    if (claim['ok'] != true) {
      // 只给语言无关的阶段标识 + 服务端原因，文案由 UI 层取 l10n
      throw WalletError(
        WalletErrorCode.requestFailed,
        '${FaucetStep.claim.name}: ${claim['error'] ?? 'unknown'}',
      );
    }
    return claim['txid'] as String? ?? '';
  } finally {
    if (client == null) httpClient.close();
  }
}

/// 解析 faucet 响应：非 2xx 或 `ok:false` 都带服务端原因进异常（429 限流等）。
/// 只拼语言无关的阶段标识（[FaucetStep.name]）与技术细节，面向用户的文案
/// 由 UI 层按 WalletErrorCode 取 l10n（见 wallet_error.dart 约定）。
Map<String, dynamic> _decode(http.Response res, FaucetStep step) {
  Map<String, dynamic>? json;
  try {
    json = jsonDecode(res.body) as Map<String, dynamic>;
  } catch (_) {
    // 网关/代理可能回非 JSON，保留正文片段
  }
  final reason = json?['error'] as String? ?? res.body;
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw WalletError(
      WalletErrorCode.requestFailed,
      '${step.name}: HTTP ${res.statusCode} $reason',
    );
  }
  if (json == null) {
    throw WalletError(
      WalletErrorCode.requestFailed,
      '${step.name}: invalid JSON',
    );
  }
  return json;
}

/// 解 PoW：最小 nonce，使 `SHA256('$token:$nonce')` 的前导零位数 ≥ [bits]。
/// 顶层函数（[Isolate.run] 要求可跨 isolate 调用）。
int _solveBtcFaucetPow(String token, int bits) {
  final prefix = utf8.encode('$token:');
  for (var nonce = 0; nonce < 1000000000; nonce++) {
    final digest = sha256.convert([...prefix, ...utf8.encode('$nonce')]).bytes;
    var zeros = 0;
    for (final byte in digest) {
      if (byte == 0) {
        zeros += 8;
      } else {
        zeros += 8 - byte.bitLength;
        break;
      }
    }
    if (zeros >= bits) return nonce;
  }
  throw WalletError(WalletErrorCode.requestFailed, 'pow: nonce limit');
}

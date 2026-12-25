/// 比特币余额查询客户端（2026-12-06）。
///
/// 职责：按地址查 confirmed 余额（satoshi）。只做只读查询——转账/签名
/// 不在这里（首版范围：地址派生 + 余额 + 收款，老板 2026-12-06 定）。
///
/// 端点：blockstream.info 主、mempool.space 备（顺序即优先级）。两个都是
/// 公共匿名 API；mempool.space 在部分代理环境（fake-ip 分流）连不上，故
/// blockstream 打头。任一失败抛异常由调用方兜底显示 '--'。
///
/// 余额语义：confirmed 余额 = chain_stats.funded_txo_sum - spent_txo_sum
/// （mempool 未确认不计——首版不显示 pending，简单可靠）。
library;

import 'dart:convert';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:http/http.dart' as http;

import 'fee_tier.dart';
import 'wallet_error.dart';

/// BTC 公共 API 端点（顺序即优先级）。
const List<String> btcApiBases = [
  'https://blockstream.info/api',
  'https://mempool.space/api',
];

/// BTC 测试网端点（Testnet3，blockstream/mempool 均有测试网部署）。
const List<String> btcTestnetApiBases = [
  'https://blockstream.info/testnet/api',
  'https://mempool.space/testnet/api',
];

/// 1 BTC = 10^8 satoshi。
const int btcSatoshiPerUnit = 100000000;

/// 单次 HTTP 请求超时：公共 API 半死不活时不能让转账界面一直转圈。
const Duration _btcHttpTimeout = Duration(seconds: 12);

/// Esplora 确认历史的分页页长（/address/{a}/txs/chain/{last_seen_txid}
/// 每页 25 条，是端点的固定口径，不是我们能调的参数）。
const int kBtcTxsChainPageSize = 25;

/// 查一个 BTC 地址的 confirmed 余额（satoshi）。
///
/// legacy（`1...`）与 native SegWit（`bc1...`）地址同一 API 通吃。
/// 两种端点都失败抛最后一个异常。
Future<int> fetchBtcBalanceSats(
  String address, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
  void Function(String source)? onSource,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final http.Client c = client ?? http.Client();
  Object? lastError;
  for (final base in effective) {
    try {
      final res = await c
          .get(Uri.parse('$base/address/$address'))
          .timeout(_btcHttpTimeout);
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final chain = json['chain_stats'] as Map<String, dynamic>? ?? {};
      final funded = (chain['funded_txo_sum'] as num?)?.toInt() ?? 0;
      final spent = (chain['spent_txo_sum'] as num?)?.toInt() ?? 0;
      onSource?.call(base);
      return funded - spent;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'BTC balance: $lastError');
}

/// satoshi → BTC 显示串（截断 8 位小数，不四舍五入——钱包惯例），
/// 小数末尾的 0 省略不显示（老板 2026-12-09：与 toEtherString 同策略，
/// 整数则不带小数点）。
String satoshiToBtcString(int sats, {int fractionDigits = 8}) {
  final whole = sats ~/ btcSatoshiPerUnit;
  // 全程 BigInt 运算（int 与 BigInt 不能直接混算）
  final frac = (BigInt.from(sats % btcSatoshiPerUnit) *
          BigInt.from(10).pow(fractionDigits)) ~/
      BigInt.from(btcSatoshiPerUnit);
  var fracStr = frac.toString().padLeft(fractionDigits, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
  return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
}

/// 一条地址交易（Esplora 历史接口的最小投影，老板 2026-12-15
/// 交易历史 tab 用）。方向与金额按「本地址是否出现在输入里」判定：
/// 在输入里 = 支出（金额 = 输入合计 - 找零回自己），否则 = 收入。
class BtcAddressTx {
  const BtcAddressTx({
    required this.txid,
    required this.confirmed,
    this.blockTime,
    required this.sentSats,
    required this.receivedSats,
    required this.peerAddress,
    this.feeSats,
    this.isCoinbase = false,
  });

  final String txid;
  final bool confirmed;

  /// 区块打包时间（Unix 秒）；未确认（mempool 中）为 null。
  final int? blockTime;

  /// 从本地址花费的输入合计（satoshi，含找零回自己的部分）。
  final int sentSats;

  /// 进入本地址的输出合计（satoshi，含支出交易的找零）。
  final int receivedSats;

  /// 对方地址：支出取第一笔非本地址的输出，收入取第一笔非本地址的输入；
  /// 找不到（纯自转）为空串。
  final String peerAddress;

  /// 手续费（satoshi）。接口对本地址参与的历史交易都有返回；拿不到为 null。
  final int? feeSats;

  /// 是否 coinbase 交易（挖矿奖励）：无真实对方地址，UI 不能把它当自转。
  final bool isCoinbase;

  bool get isSent => sentSats > 0;

  /// 净变动金额（satoshi）：支出扣掉找零，收入即到账。
  int get amountSats => isSent ? sentSats - receivedSats : receivedSats;
}

/// 一页地址交易 + 下一页游标。
///
/// Esplora 的历史接口有两段（2026-12-15 审查补的分页）：
/// - `/address/{a}/txs`：mempool 全部（最多 50 条）+ **最前面 25 条确认**；
/// - `/address/{a}/txs/chain/{last_seen_txid}`：接在某个 txid 之后的 25 条确认。
/// 只用前者的话，确认历史超过 25 条就永远看不到（且「加载更多」无从取数）；
/// 所以这里把「首页 + 游标」一起返回，调用方按游标续页。
class BtcAddressTxsPage {
  const BtcAddressTxsPage({required this.txs, this.nextCursor});

  /// 本页交易，接口返回序（新→旧）。
  final List<BtcAddressTx> txs;

  /// 下一页游标（本页最旧的**确认**交易 txid）；null = 没有更多确认历史。
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}

/// 周期刷新的历史合并（老板 2026-12-17）：新拉的首页在前，已有列表里已
/// 翻页加载、但首页没覆盖到的旧交易保留在后，按 txid 去重。这样周期刷新
/// 不会把用户翻的页打回第一页，新交易还能出现在顶部。
///
/// [previous] 为 null（首次拉取或换了地址）或空时直接返回 [fresh]，语义
/// 等同整体替换。调用方负责游标：合并分支刻意不碰既有游标（保持翻到的
/// 最深处，含全部翻完后的 null），只有替换分支才用首页游标覆盖。
List<BtcAddressTx> mergeBtcAddressTxs(
  List<BtcAddressTx> fresh,
  List<BtcAddressTx>? previous,
) {
  if (previous == null || previous.isEmpty) return fresh;
  final freshIds = fresh.map((tx) => tx.txid).toSet();
  return [
    ...fresh,
    ...previous.where((tx) => !freshIds.contains(tx.txid)),
  ];
}

/// 拉取地址的交易历史（双 base 兜底），按接口返回序（新→旧）。
///
/// [afterTxid] 为 null 取首页（mempool + 前 25 条确认）；非 null 取该 txid
/// 之后的 25 条确认（游标来自上一页的 [BtcAddressTxsPage.nextCursor]）。
/// 错挂/网络失败抛 [WalletError]，由调用方显示重试。
Future<BtcAddressTxsPage> fetchBtcAddressTxs(
  String address, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
  String? afterTxid,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final bool ownClient = client == null;
  final http.Client c = client ?? http.Client();
  // 首页 = 全量历史入口；续页 = 确认历史位点之后（只返回确认交易）
  final path = afterTxid == null
      ? '/address/$address/txs'
      : '/address/$address/txs/chain/$afterTxid';
  Object? lastError;
  try {
    for (final base in effective) {
      try {
        final res = await c.get(Uri.parse('$base$path')).timeout(_btcHttpTimeout);
        // 续页的游标被节点判为无效（历史被重扫/节点不同步）：当作已到底，
        // 别让整块历史变成错误态
        if (afterTxid != null && res.statusCode == 404) {
          return const BtcAddressTxsPage(txs: []);
        }
        if (res.statusCode != 200) {
          throw Exception('HTTP ${res.statusCode}');
        }
        final list = jsonDecode(res.body) as List;
        return _parseBtcAddressTxsPage(list, address);
      } catch (err) {
        lastError = err; // 换下一个端点
      }
    }
  } finally {
    // 自己建的 client 自己关（每页刷新都新建一个，不关就攒 socket）
    if (ownClient) c.close();
  }
  throw WalletError(WalletErrorCode.queryFailed, 'BTC txs: $lastError');
}

/// 解析一页 `/txs` 或 `/txs/chain/...` 的返回，算出下一页游标。
///
/// 游标规则（与 Esplora 的 25 条/页对齐）：本页确认交易满 25 条时才证明
/// 后面可能还有，取本页最旧那条确认交易的 txid 作游标；不满 25 条即已到底。
BtcAddressTxsPage _parseBtcAddressTxsPage(List raw, String address) {
  final txs = <BtcAddressTx>[];
  for (final e in raw) {
    final tx = e as Map<String, dynamic>;
    final status = tx['status'] as Map<String, dynamic>? ?? {};
    int sent = 0;
    int received = 0;
    String? inputPeer;
    String? outputPeer;
    var isCoinbase = false;
    for (final v in (tx['vin'] as List? ?? [])) {
      final input = v as Map<String, dynamic>;
      // coinbase 输入：Esplora 给 is_coinbase/coinbase 标记，无 prevout
      if (input['is_coinbase'] == true || input['coinbase'] != null) {
        isCoinbase = true;
        continue;
      }
      final prev = input['prevout'] as Map<String, dynamic>?;
      if (prev == null) continue;
      final addr = prev['scriptpubkey_address'] as String?;
      if (addr == address) {
        sent += (prev['value'] as num? ?? 0).toInt();
      } else {
        inputPeer ??= addr;
      }
    }
    for (final v in (tx['vout'] as List? ?? [])) {
      final out = v as Map<String, dynamic>;
      final addr = out['scriptpubkey_address'] as String?;
      if (addr == address) {
        received += (out['value'] as num? ?? 0).toInt();
      } else {
        outputPeer ??= addr;
      }
    }
    final isSent = sent > 0;
    txs.add(BtcAddressTx(
      txid: tx['txid'] as String,
      confirmed: status['confirmed'] as bool? ?? false,
      blockTime: (status['block_time'] as num?)?.toInt(),
      sentSats: sent,
      receivedSats: received,
      peerAddress: (isSent ? outputPeer : inputPeer) ?? '',
      feeSats: (tx['fee'] as num?)?.toInt(),
      isCoinbase: isCoinbase,
    ));
  }
  // 首页按「mempool 在前、确认在后」排序，续页则全是确认交易；两种取法都
  // 以「最后一条确认交易」为翻页位点
  final confirmed = txs.where((t) => t.confirmed).toList();
  final nextCursor = confirmed.length >= kBtcTxsChainPageSize
      ? confirmed.last.txid
      : null;
  return BtcAddressTxsPage(txs: txs, nextCursor: nextCursor);
}

/// 一个可花费的 UTXO（Esplora 格式的最小投影）。
class BtcUtxo {
  const BtcUtxo({
    required this.txHash,
    required this.vout,
    required this.value,
    required this.address,
  });

  final String txHash;
  final int vout;
  final int value;
  final String address;

  /// 该 UTXO 锁在 native SegWit（P2WPKH）地址上：决定输入大小与签名脚本。
  /// Taproot 同样以 bc1/tb1 开头但不是 P2WPKH，用 [isTaproot] 排掉——
  /// 两者输入体积不同（68 vs 58 vB），混在一起会错估手续费（2026-12-14）。
  bool get isSegwit =>
      !isTaproot && (address.startsWith('bc1') || address.startsWith('tb1'));

  /// 该 UTXO 锁在 P2SH-P2WPKH 地址上（主网 `3...` / 测试网 `2...`，BIP49）：
  /// 输入体积与外层 P2PKH 不同（见 [estimateBtcVsize]）。
  bool get isP2sh => address.startsWith('3') || address.startsWith('2');

  /// 该 UTXO 锁在 Taproot（P2TR key-path）地址上（主网 `bc1p...` / 测试网
  /// `tb1p...`）：输入用 BIP340 Schnorr 签名，体积 58 vB。
  bool get isTaproot =>
      address.startsWith('bc1p') || address.startsWith('tb1p');
}

/// 拉取地址的可花费 UTXO 列表（Esplora `/address/{a}/utxo`，双 base 兜底）。
Future<List<BtcUtxo>> fetchBtcUtxos(
  String address, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final http.Client c = client ?? http.Client();
  Object? lastError;
  for (final base in effective) {
    try {
      final res = await c
          .get(Uri.parse('$base/address/$address/utxo'))
          .timeout(_btcHttpTimeout);
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final list = jsonDecode(res.body) as List;
      return list
          .map((e) {
            final json = e as Map<String, dynamic>;
            return BtcUtxo(
              txHash: json['txid'] as String,
              vout: json['vout'] as int,
              value: (json['value'] as num).toInt(),
              address: address,
            );
          })
          .toList();
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'BTC utxo: $lastError');
}

/// BTC 最低可选费率（sat/vB）：当前 Bitcoin Core / mempool.space / Blockstream
/// 的默认最低中继费，也是费率轴的左端点（老板 2026-12-15 拍板）。
const double btcMinFeeRate = 0.1;

/// BTC 三档费率（sat/vB，可为小数）。对应 mempool.space 的
/// hour / halfHour / fastest（取自 /v1/fees/precise）。
class BtcFeeRates {
  const BtcFeeRates({
    required this.slow,
    required this.normal,
    required this.fast,
  });

  final double slow;
  final double normal;
  final double fast;

  double rateFor(FeeTier tier) => switch (tier) {
        FeeTier.slow => slow,
        FeeTier.normal => normal,
        FeeTier.fast => fast,
        // 自定义档的费率由调用方单独传（customFeeRate），不走行情快照
        FeeTier.custom => normal,
      };

  /// 取不到推荐费率时的兜底：主网按保守值，测试网按最低可行值。
  factory BtcFeeRates.fallback({required bool testnet}) => testnet
      ? const BtcFeeRates(slow: 1, normal: 2, fast: 3)
      : const BtcFeeRates(slow: 2, normal: 5, fast: 10);
}

/// 一次成功的费率行情及其来源 URL（UI 底部展示所用 API 路径）。
typedef BtcFeeQuote = ({BtcFeeRates rates, String source});

String _mempoolFeeUrl({required bool testnet}) =>
    'https://mempool.space/${testnet ? 'testnet/' : ''}api/v1/fees/precise';

/// 社区公共 mempool 实例（emzy，长期在线；只有主网实例）。
String _mempoolCommunityFeeUrl() =>
    'https://mempool.emzy.de/api/v1/fees/precise';

String _blockstreamFeeUrl({required bool testnet}) =>
    'https://blockstream.info/${testnet ? 'testnet/' : ''}api/fee-estimates';

/// 三档推荐费率（sat/vB）。按优先级依次尝试：
/// 1. mempool.space 官方 `/v1/fees/precise`（小数档位）
/// 2. 社区公共 mempool 实例（仅主网有实例）
/// 3. Blockstream Esplora `/fee-estimates`（按确认目标 144/6/1 映射三档）
/// 返回实际成功的来源 URL，便于 UI 明示数据来源。测试网不做上限封顶：
/// 测试网不花真钱，且数值随源实时展示，硬编码的封顶未必长期有效。
Future<BtcFeeQuote?> fetchBtcFeeRates({
  http.Client? client,
  bool testnet = false,
}) async {
  final http.Client c = client ?? http.Client();
  final urls = <String>[
    _mempoolFeeUrl(testnet: testnet),
    if (!testnet) _mempoolCommunityFeeUrl(),
    _blockstreamFeeUrl(testnet: testnet),
  ];
  for (final url in urls) {
    try {
      final res =
          await c.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) continue;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final rates = url.contains('/v1/fees/precise')
          ? _parseMempoolPreciseFees(json)
          : _parseEsploraFees(json);
      if (rates != null) return (rates: rates, source: url);
    } catch (_) {
      // 这个源不可用，继续下一个
    }
  }
  return null;
}

BtcFeeRates? _parseMempoolPreciseFees(Map<String, dynamic> json) {
  double? read(String key) {
    final value = (json[key] as num?)?.toDouble();
    if (value == null) return null;
    // 按 0.1 量化：费率轴的展示值与实付费率是同一组数字
    return (value * 10).round() / 10;
  }

  final fastest = read('fastestFee');
  final halfHour = read('halfHourFee');
  final hour = read('hourFee');
  if (fastest == null && halfHour == null && hour == null) return null;
  // 缺档时用相邻档补（异常响应也还能用）；下限 btcMinFeeRate，无上限封顶
  double floor(double? value, double fallback) {
    final result = value ?? fallback;
    return result < btcMinFeeRate ? btcMinFeeRate : result;
  }

  final fast = floor(fastest, halfHour ?? 10);
  final normal = floor(halfHour, fastest ?? 5);
  final slow = floor(hour, normal);
  return BtcFeeRates(slow: slow, normal: normal, fast: fast);
}

/// Esplora `/fee-estimates` 是「确认目标(块数) → sat/vB」的曲线，取
/// 144/6/1 分别作慢/标准/快档（缺目标时用相邻目标补）。
BtcFeeRates? _parseEsploraFees(Map<String, dynamic> json) {
  double? read(String key) {
    final value = (json[key] as num?)?.toDouble();
    if (value == null) return null;
    return (value * 10).round() / 10;
  }

  final fast = read('1') ?? read('2') ?? read('3');
  final normal = read('6') ?? read('10') ?? read('12');
  final slow = read('144') ?? read('1008') ?? read('25');
  if (fast == null && normal == null && slow == null) return null;
  double floor(double? value, double fallback) {
    final result = value ?? fallback;
    return result < btcMinFeeRate ? btcMinFeeRate : result;
  }

  return BtcFeeRates(
    slow: floor(slow, normal ?? 5),
    normal: floor(normal, fast ?? 3),
    fast: floor(fast, normal ?? 10),
  );
}

/// 广播裸交易 hex（Esplora `/tx`，成功返回 txid）。
///
/// 两种「看起来失败、其实成功」的情况要认出来（2026-12-13 评审）：
/// 1) 第一个端点已收到但响应丢了 → 换端点再发，第二个端点回「已有这笔」；
/// 2) 用户重复点发送。
/// 这两种都返回 [expectedTxId]（本地按原始交易算出的 txid），不当失败报。
/// 其它 4xx 把节点返回的正文带进异常——`min relay fee not met` 这类原因
/// 以前被吞成一句 `HTTP 400`，等于让用户瞎猜。
///
/// 判定「已有这笔」**不看文案白名单**（2026-12-13 二次评审）：各节点措辞不同
/// 且会变——实测 blockstream 对已确认交易回 `-27: Transaction outputs already
/// in utxo set`，既不是 `txn-already-known` 也不是 `already in block chain`，
/// 白名单会把真实成功判成失败。改为 4xx 里出现 already / -27 时，去
/// `GET /tx/{expectedTxId}` 复核：查得到 = 这笔确实在（mempool 或链上）→ 成功；
/// 查不到 = 真被拒（例如双花）→ 按失败抛。
Future<String> sendBtcRawTx(
  String txHex, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
  String? expectedTxId,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final http.Client c = client ?? http.Client();
  Object? lastError;
  // 是否收到过任何 HTTP 应答：false = 纯网络故障（节点根本没应答）
  var gotHttpResponse = false;
  for (final base in effective) {
    try {
      final res = await c
          .post(
            Uri.parse('$base/tx'),
            headers: {'Content-Type': 'text/plain'},
            body: txHex,
          )
          .timeout(_btcHttpTimeout);
      gotHttpResponse = true;
      final body = res.body.trim();
      if (res.statusCode == 200) {
        if (body.isEmpty || body.length < 64) {
          throw Exception('Unexpected broadcast response: $body');
        }
        return body;
      }
      // 4xx 里出现 already / -27：可能是「同一笔已收到」，也可能是双花拒绝。
      // 文案不可靠（各节点写法不同），直接查这笔交易存不存在来定性。
      final lower = body.toLowerCase();
      final maybeKnown = lower.contains('already') || lower.contains('-27');
      if (maybeKnown && expectedTxId != null) {
        if (await _btcTxExists(
          expectedTxId,
          client: c,
          bases: effective,
        )) {
          return expectedTxId;
        }
      }
      throw Exception('HTTP ${res.statusCode} $body');
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  // 区分两种失败（2026-12-13 评审 #6）：节点有应答（HTTP 4xx/5xx）才是
  // 真正的拒绝；全程无应答是纯网络故障，映射到 networkError 而非误导用户
  throw WalletError(
    gotHttpResponse
        ? WalletErrorCode.broadcastFailed
        : WalletErrorCode.network,
    'BTC tx: $lastError',
  );
}

/// 这笔交易是否已经存在（mempool 里或已上块）。用于把「重复广播」和
/// 「真被拒绝」区分开：Esplora 的 `GET /tx/{txid}` 对存在的交易回 200，
/// 不存在回 404/400。任一端点查到即算存在；全部查不到返回 false。
/// 查询本身失败（网络）也返回 false——那说明复核不了，按广播失败处理更安全。
Future<bool> _btcTxExists(
  String txid, {
  required http.Client client,
  required List<String> bases,
}) async {
  for (final base in bases) {
    try {
      final res = await client
          .get(Uri.parse('$base/tx/$txid'))
          .timeout(_btcHttpTimeout);
      if (res.statusCode == 200) return true;
    } catch (_) {
      // 换下一个端点；全查不到按「没法确认」处理
    }
  }
  return false;
}

/// 本地算 txid（txid = 剥离 witness 后序列化字节的 double-SHA256，字节序反转）。
/// 用途：广播器认不出「已在 mempool」时仍能给出正确的 txid；也用于核对
/// 节点返回的 txid 与我们签的是同一笔。
///
/// SegWit 交易的完整序列化含 witness 数据，直接哈希得到的是 wtxid 而非
/// txid——必须剥掉再哈希（2026-12-13 评审）。legacy 交易无 witness，
/// 剥离前后字节相同。
String btcTxIdFromHex(String txHex) {
  final raw = <int>[];
  for (var i = 0; i + 1 < txHex.length; i += 2) {
    raw.add(int.parse(txHex.substring(i, i + 2), radix: 16));
  }
  final tx = BtcTransaction.deserialize(raw);
  final bytes = tx.toBytes(allowWitness: false);
  final digest = sha256.convert(sha256.convert(bytes).bytes).bytes;
  return digest.reversed
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

/// 查交易所在区块高度（Esplora `/tx/{txid}`）。
///
/// 返回 null = 还没入链（Esplora 对未知交易回 400/404）。原来这函数叫
/// `fetchBtcConfirmations` 却返回区块高度，语义差了一个「当前高度 - 该高度 + 1」；
/// 现按真实语义改名，调用方只关心「上没上链」。（要算确认数得再查一次 tip
/// 高度，为一个进度行多花一次往返不值。）
Future<int?> fetchBtcIncludedHeight(
  String txid, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final http.Client c = client ?? http.Client();
  Object? lastError;
  for (final base in effective) {
    try {
      final res = await c
          .get(Uri.parse('$base/tx/$txid'))
          .timeout(_btcHttpTimeout);
      if (res.statusCode == 400 || res.statusCode == 404) {
        return null; // 未入链
      }
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final status = json['status'] as Map<String, dynamic>? ?? {};
      if (status['confirmed'] != true) return null;
      return (status['block_height'] as num?)?.toInt();
    } catch (e) {
      lastError = e;
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'BTC tx query: $lastError');
}

/// BTC 转账失败原因。UI 按 [code] 取本地化文案，[detail] 只进日志/排查。
enum BtcTransferErrorCode {
  invalidAmount,
  invalidRecipient,
  wrongNetwork,
  insufficientFunds,
  broadcastRejected,
  networkError,
}

class BtcTransferError implements Exception {
  const BtcTransferError(this.code, [this.detail]);

  final BtcTransferErrorCode code;
  final String? detail;

  @override
  String toString() => detail == null ? code.name : '${code.name}: $detail';
}

/// P2WPKH 找零的 dust 阈值（Bitcoin Core 默认值，1 sat/vB 下 ~294 sats）。
const int btcDustThresholdP2wpkh = 294;

/// 交易 vsize 估算（vB）。常量取 Bitcoin Core 的标准大小：
/// 头部（版本 + locktime + 数量 varint + segwit 标记）≈ 11；
/// P2WPKH 输入 68 / P2SH-P2WPKH 输入 91 / P2TR 输入 58 / P2PKH 输入 148；
/// P2WPKH 输出 31 / P2PKH 输出 34。
///
/// 旧实现按「180 vB/输入 + 31 vB/输出」拍脑袋估，P2WPKH 实付手续费是真实
/// 需要的 2.6 倍（2026-12-13 评审）。1 输入 2 输出的标准 P2WPKH 交易 = 141 vB。
///
/// P2SH-P2WPKH 输入单列一档（2026-12-14 评审）：它既不是 native segwit
/// （68）也不是 P2PKH（148）——scriptSig 要推 22 字节 redeem script（+23 vB
/// 基础字节），witness 只有 [签名, 公钥]（约 108 WU）→ 约 91 vB。此前把它
/// 算进 legacy 档，每个 P2SH 输入多估 ~57 vB（多付手续费，余额紧时误报不足）。
///
/// P2TR 输入（Taproot key-path，2026-12-14 三期）：scriptSig 空、witness 只有
/// 64 字节 Schnorr 签名 → 基础 41 字节 + 66 WU ≈ 57.75 → 按 58 vB 计。
int estimateBtcVsize({
  required int segwitInputs,
  required int legacyInputs,
  int p2shInputs = 0,
  int taprootInputs = 0,
  required int segwitOutputs,
  required int legacyOutputs,
}) =>
    11 +
    68 * segwitInputs +
    91 * p2shInputs +
    58 * taprootInputs +
    148 * legacyInputs +
    31 * segwitOutputs +
    34 * legacyOutputs;

/// 手续费展示用估算：永远走 [estimateBtcTxFee] → [selectBtcUtxos] 这套
/// 「模拟真实转账选币 + 按输入脚本类型算体积」的模型，不写死 vB。
///
/// 表单填齐时用真实 UTXO、收款地址、金额，结果就是实际会付的手续费；
/// 没填完（或 UTXO 缓存失败）时用一笔典型的 P2WPKH 模拟输入 + 自己的
/// SegWit 地址 + 代表性金额继续跑同一模型，保证费率轴的金额仍在展示，
/// 且随费率/输入类型变化（老板 2026-12-16）。
({int vsize, int fee})? estimateBtcDisplayFee({
  required List<BtcUtxo>? utxos,
  required String fallbackAddress,
  required String toAddress,
  required int? amountSats,
  required double feeRate,
  required bool testnet,
}) {
  final List<BtcUtxo> effective;
  if (utxos != null && utxos.isNotEmpty) {
    effective = utxos;
  } else {
    effective = [
      BtcUtxo(
        txHash: '00' * 32,
        vout: 0,
        value: 1000000,
        address: fallbackAddress,
      ),
    ];
  }

  var largest = 0;
  for (final utxo in effective) {
    if (utxo.value > largest) largest = utxo.value;
  }
  final representative = largest ~/ 2;
  if (representative <= 0) return null;
  final amount = (amountSats == null || amountSats <= 0)
      ? representative
      : amountSats;

  final recipient = toAddress.trim().isEmpty ? fallbackAddress : toAddress.trim();
  ({int vsize, int fee})? feeFor(String address, int sats) =>
      estimateBtcFeeDetail(
        utxos: effective,
        toAddress: address,
        amountSats: sats,
        feeRate: feeRate,
        testnet: testnet,
      );

  // 依次尝试：用户填的真实数据 → 自己的地址（半截地址）→ 代表性金额
  // （金额还没填或地址合法但余额不足）。任何一步成功都走同一套体积模型。
  final candidates = <({String address, int sats})>[
    (address: recipient, sats: amount),
    if (recipient != fallbackAddress)
      (address: fallbackAddress, sats: amount),
    if (amount != representative)
      (address: recipient, sats: representative),
    if (amount != representative && recipient != fallbackAddress)
      (address: fallbackAddress, sats: representative),
  ];
  for (final candidate in candidates) {
    final detail = feeFor(candidate.address, candidate.sats);
    if (detail != null) return detail;
  }
  return null;
}

/// 选币结果：`inputs 之和 - amountSats - fee == change`，不多不少。
/// [fee] 是真实差额（含 dust 找零被并入的部分），可直接交给 builder。
/// [vsize] 是本次交易所用体积模型算出的虚拟字节数，供 UI 展示
/// `费率 × vsize = 手续费`（dust 并入时手续费会大于这个乘积）。
class BtcCoinSelection {
  const BtcCoinSelection({
    required this.inputs,
    required this.fee,
    required this.change,
    required this.vsize,
  });

  final List<BtcUtxo> inputs;
  final int fee;
  final int change;
  final int vsize;

  int get totalSats => inputs.fold(0, (sum, utxo) => sum + utxo.value);
}

/// 估算「当前转账按 [feeRate] 花费的手续费」（satoshi，老板 2026-12-15：
/// 档位下直接显示具体金额）。内部与 [sendBtcTransfer] 同一套选币与体积
/// 模型，估算值就是实际会支付的手续费。任一步失败（地址非法/金额非法/
/// 余额不足/UTXO 缺失）返回 null，由 UI 决定降级显示。
({int vsize, int fee})? estimateBtcFeeDetail({
  required List<BtcUtxo> utxos,
  required String toAddress,
  required int amountSats,
  required double feeRate,
  required bool testnet,
}) {
  try {
    final network = testnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
    final recipient = _parseBtcRecipient(toAddress, network, testnet: testnet);
    final selection = selectBtcUtxos(
      utxos: utxos,
      amountSats: amountSats,
      feeRate: feeRate,
      recipientIsSegwit: recipient.isSegwit,
      recipientOutputVsize: recipient.outputVsize,
    );
    return (vsize: selection.vsize, fee: selection.fee);
  } catch (_) {
    return null;
  }
}

/// 只取手续费（sat）的便捷包装；UI 要展示 `费率 × vsize` 时用
/// [estimateBtcFeeDetail]。
int? estimateBtcTxFee({
  required List<BtcUtxo> utxos,
  required String toAddress,
  required int amountSats,
  required double feeRate,
  required bool testnet,
}) =>
    estimateBtcFeeDetail(
      utxos: utxos,
      toAddress: toAddress,
      amountSats: amountSats,
      feeRate: feeRate,
      testnet: testnet,
    )?.fee;

/// 贪心选币：面额大到小（输入越少越省手续费），凑够「金额 + 手续费」。
///
/// 先按「有找零（2 个输出）」估费选币；若找零低于 dust 就取消找零输出、把
/// 零头并入手续费（此时实际费 < 2 输出估算费，一定够付）。
BtcCoinSelection selectBtcUtxos({
  required List<BtcUtxo> utxos,
  required int amountSats,
  required double feeRate,
  required bool recipientIsSegwit,
  int? recipientOutputVsize,
}) {
  if (amountSats <= 0) {
    throw const BtcTransferError(BtcTransferErrorCode.invalidAmount);
  }
  if (feeRate <= 0) {
    throw ArgumentError.value(feeRate, 'feeRate');
  }

  // 收款输出的真实脚本大小（vB）：P2WPKH 31 / P2TR、P2WSH 43 / P2PKH、
  // P2SH 34。未传时按旧口径退化（P2WPKH 31 / 其他 34）。
  final recipientVsize =
      recipientOutputVsize ?? (recipientIsSegwit ? 31 : 34);

  final sorted = [...utxos]..sort((a, b) => b.value.compareTo(a.value));
  final picked = <BtcUtxo>[];
  var total = 0;
  var index = 0;

  // 收款输出与基础模型（31/34）的差额：P2TR/P2WSH 多 12，P2PKH/P2SH 相抵
  final modelledRecipient = recipientIsSegwit ? 31 : 34;

  int baseVsize({required bool withChange}) => estimateBtcVsize(
        segwitInputs: picked.where((u) => u.isSegwit).length,
        p2shInputs: picked.where((u) => u.isP2sh).length,
        taprootInputs: picked.where((u) => u.isTaproot).length,
        legacyInputs: picked
            .where((u) => !u.isSegwit && !u.isP2sh && !u.isTaproot)
            .length,
        // 有找零：SegWit 收款 2 输出 / 非 SegWit 收款 + SegWit 找零各 1；
        // 无找零：只留收款输出。
        segwitOutputs: withChange
            ? (recipientIsSegwit ? 2 : 1)
            : (recipientIsSegwit ? 1 : 0),
        legacyOutputs: recipientIsSegwit ? 0 : 1,
      );

  int vsizeWithChange() =>
      baseVsize(withChange: true) + recipientVsize - modelledRecipient;
  int vsizeNoChange() =>
      baseVsize(withChange: false) + recipientVsize - modelledRecipient;

  // 费率是小数 sat/vB（低至 0.1，老板 2026-12-15），但手续费必须付整数
  // sat：向上取整，保证实际费率不低于用户看到的那一档。
  int feeWithChange() => (vsizeWithChange() * feeRate).ceil();

  while (total < amountSats + feeWithChange()) {
    if (index >= sorted.length) {
      throw BtcTransferError(
        BtcTransferErrorCode.insufficientFunds,
        'available=$total required=${amountSats + feeWithChange()}',
      );
    }
    final utxo = sorted[index++];
    picked.add(utxo);
    total += utxo.value;
  }

  var fee = feeWithChange();
  var change = total - amountSats - fee;
  var vsize = vsizeWithChange();
  if (change < btcDustThresholdP2wpkh) {
    // 找零不够 dust：不产生找零输出，零头全部给矿工
    change = 0;
    fee = total - amountSats;
    vsize = vsizeNoChange();
  }
  return BtcCoinSelection(
    inputs: picked,
    fee: fee,
    change: change,
    vsize: vsize,
  );
}

/// 构造、签名并广播一笔 BTC 转账（老板 2026-12-13 开工）。
///
/// 流程：校验收款地址（网络/格式）→ 按 [feeTier] 取费率（三档，测试网查
/// 测试网端点，取不到用 [BtcFeeRates.fallback]）→ [selectBtcUtxos] 选币 →
/// bitcoin_base 构造+签名（P2WPKH / P2PKH / P2SH-P2WPKH 走 ECDSA，P2TR
/// key-path 走 BIP341 摘要 + BIP340 Schnorr；找零回 [fromSegwit]）→
/// Esplora 广播。返回 txid。
///
/// [utxos] 应包含该卡号**四种地址格式**的 UTXO（legacy + segwit + P2SH +
/// Taproot，各自独立；各格式按自己的输入体积计费、按自己的脚本类型签名——
/// Taproot 走 BIP341 摘要 + BIP340 Schnorr）；
/// [fromLegacy]/[fromSegwit]：同一卡号在当前网络上的两种地址（找零回
/// [fromSegwit]）；
/// [privateKeyHex]：该卡号的 32 字节私钥 hex（签名共用）。
///
/// 失败统一抛 [BtcTransferError]（UI 映射本地化文案）。
Future<String> sendBtcTransfer({
  required List<BtcUtxo> utxos,
  required String toAddress,
  required int amountSats,
  required String fromLegacy,
  required String fromSegwit,
  required String privateKeyHex,
  required bool testnet,
  FeeTier feeTier = FeeTier.normal,
  BtcFeeRates? rates,
  double? customFeeRate,
}) async {
  final network = testnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
  final recipient = _parseBtcRecipient(toAddress, network, testnet: testnet);
  // 费率：调用方给了就用手上那份（UI 展示与实付是同一组数字），否则现查；
  // 都拿不到再用兜底档。自定义档直接用调用方传的 sat/vB，行情快照不参与。
  final quote = rates == null ? await fetchBtcFeeRates(testnet: testnet) : null;
  final fees = rates ??
      quote?.rates ??
      BtcFeeRates.fallback(testnet: testnet);
  final double feeRate = feeTier == FeeTier.custom
      ? (customFeeRate ?? fees.normal)
      : fees.rateFor(feeTier);
  final selection = selectBtcUtxos(
    utxos: utxos,
    amountSats: amountSats,
    feeRate: feeRate,
    recipientIsSegwit: recipient.isSegwit,
    // taproot/P2WSH 收款输出 43 vB（按 31 估会低于最低中继费被拒）
    recipientOutputVsize: recipient.outputVsize,
  );
  final selected = selection.inputs;
  final fee = selection.fee;
  final change = selection.change;

  // 签名密钥与公钥 hex（压缩式）：UtxoAddressDetails 必填，参与 sighash
  // 计算校验
  final signerKey = ECPrivate.fromHex(privateKeyHex);
  final ownerPubHex = signerKey.getPublic().toHex();

  // 组装 bitcoin_base 的 UTXO 列表：按地址格式定 scriptType
  List<UtxoWithAddress> buildUtxos() {
    final list = <UtxoWithAddress>[];
    for (final u in selected) {
      final BitcoinBaseAddress addr;
      final BitcoinAddressType type;
      if (u.address.startsWith('bc1p') || u.address.startsWith('tb1p')) {
        // Taproot（BIP86 key-path，2026-12-14 三期）：BIP340 Schnorr 签名，
        // 见下方签名回调（bc1p/tb1p 也以 bc1/tb1 开头，必须先于 P2WPKH 判）
        addr = P2trAddress.fromAddress(address: u.address, network: network);
        type = SegwitAddressType.p2tr;
      } else if (u.address.startsWith('bc1') || u.address.startsWith('tb1')) {
        addr = P2wpkhAddress.fromAddress(address: u.address, network: network);
        type = SegwitAddressType.p2wpkh;
      } else if (u.address.startsWith('3') || u.address.startsWith('2')) {
        // P2SH-P2WPKH（BIP49，`3`/`2` 前缀）：构建器会从公钥重建 redeem
        // script，witness = [签名, 公钥]（2026-12-14 加抽屉）
        addr = P2shAddress.fromAddress(address: u.address, network: network);
        type = P2shAddressType.p2wpkhInP2sh;
      } else {
        addr = P2pkhAddress.fromAddress(address: u.address, network: network);
        type = P2pkhAddressType.p2pkh;
      }
      list.add(
        UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: u.txHash,
            value: BigInt.from(u.value),
            vout: u.vout,
            scriptType: type,
            blockHeight: 0,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: ownerPubHex,
            address: addr,
          ),
        ),
      );
    }
    return list;
  }

  // 收款输出用校验收好的地址对象；找零回我们自己的 SegWit 地址
  final outputs = <BitcoinBaseOutput>[
    BitcoinOutput(
      address: recipient.address,
      value: BigInt.from(amountSats),
    ),
    if (change > 0)
      BitcoinOutput(
        address: P2wpkhAddress.fromAddress(
          address: fromSegwit,
          network: network,
        ),
        value: BigInt.from(change),
      ),
  ];

  final builder = BitcoinTransactionBuilder(
    utxos: buildUtxos(),
    outPuts: outputs,
    fee: BigInt.from(fee),
    network: network,
  );

  final signed = builder.buildTransaction(
    (digest, utxo, multiSig, sighash) {
      if (utxo.utxo.isP2tr) {
        // P2TR key-path：digest 是 BIP341 TapSighash，签名用 BIP340 Schnorr。
        // tweak: true 让库按 internal key 自行算 BIP341 tweak（与
        // toTaprootAddress() 用的是同一套），签名私钥无需在外部先 tweak；
        // sighashDefault(0x00) 时不追加尾字节（64 字节裸签名）。
        return signerKey.signBip340(digest, sighash: sighash, tweak: true);
      }
      return signerKey.signECDSA(digest);
    },
  );

  final txHex = signed.toHex();
  final txid = btcTxIdFromHex(txHex);
  try {
    return await sendBtcRawTx(
      txHex,
      testnet: testnet,
      expectedTxId: txid, // 端点回「already in mempool」时用它，不误报失败
    );
  } catch (e) {
    // 端点全挂（无任何节点应答）是网络故障，不应误报「被节点拒绝」
    // （2026-12-13 评审 #6）
    if (e is WalletError && e.code == WalletErrorCode.network) {
      throw BtcTransferError(BtcTransferErrorCode.networkError, '$e');
    }
    throw BtcTransferError(BtcTransferErrorCode.broadcastRejected, '$e');
  }
}

/// 解析并校验收款地址：网络必须与当前链一致，格式限 P2WPKH/P2WSH/P2TR/P2PKH/P2SH。
///
/// 先按目标网络解析；失败再按「另一条网络」试一次——能解析说明是网络不匹配
/// （用户把主网地址填进测试网），否则就是非法地址。这条区分让 UI 能给出
/// 准确提示，而不是笼统的「地址无效」。
({BitcoinBaseAddress address, bool isSegwit, int outputVsize})
    _parseBtcRecipient(
  String rawAddress,
  BitcoinNetwork network, {
  required bool testnet,
}) {
  final address = rawAddress.trim();
  if (address.isEmpty) {
    throw const BtcTransferError(BtcTransferErrorCode.invalidRecipient);
  }
  final parsed = _parseBtcAddressForNetwork(address, network);
  if (parsed != null) return parsed;
  final other = testnet ? BitcoinNetwork.mainnet : BitcoinNetwork.testnet;
  if (_parseBtcAddressForNetwork(address, other) != null) {
    throw BtcTransferError(
      BtcTransferErrorCode.wrongNetwork,
      'address=$address expected=${testnet ? 'testnet' : 'mainnet'}',
    );
  }
  throw BtcTransferError(
    BtcTransferErrorCode.invalidRecipient,
    'address=$address',
  );
}

/// 只判断收款地址是否合法（与 [sendBtcTransfer] 同一套解析，含主网/测试网
/// 匹配）；供转账表单实时校验（老板 2026-12-25）。
bool isValidBtcRecipient(String raw, {required bool testnet}) {
  final network = testnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;
  try {
    _parseBtcRecipient(raw, network, testnet: testnet);
    return true;
  } on BtcTransferError {
    return false;
  }
}

/// 按指定网络解析地址；不合法返回 null（bech32 走 witness 版本判断，
/// 因此 taproot `bc1p...` 也能收；花费侧的 P2TR 输入见 sendBtcTransfer 的
/// Taproot 分支）。
/// 返回的 [ParseBtcAddress.outputVsize]：该输出的真实序列化大小（vB），
/// 供手续费估算用（P2WPKH 31 / P2TR、P2WSH 43 / P2PKH 34 / P2SH 32）。
({BitcoinBaseAddress address, bool isSegwit, int outputVsize})?
    _parseBtcAddressForNetwork(
  String address,
  BitcoinNetwork network,
) {
  final segwit = BitcoinAddressUtils.toSegwitAddress(address, network);
  if (segwit != null) {
    // 程序 40 hex（20 字节）= P2WPKH（31 vB）；64 hex（32 字节）或
    // version 1 = P2TR/P2WSH（43 vB）
    final programLen = segwit.addressProgram.length;
    return (
      address: segwit,
      isSegwit: true,
      outputVsize: programLen > 40 ? 43 : 31,
    );
  }
  try {
    return (
      address: P2pkhAddress.fromAddress(address: address, network: network),
      isSegwit: false,
      outputVsize: 34,
    );
  } catch (_) {
    // 不是 P2PKH：再试 P2SH（交易所充值地址常见 3.../2...）
  }
  try {
    return (
      address: P2shAddress.fromAddress(address: address, network: network),
      isSegwit: false,
      outputVsize: 32,
    );
  } catch (_) {
    return null;
  }
}

/// BTC 金额输入（小数字符串，单位 BTC）→ satoshi（BigInt→int，8 位小数）。
/// 纯整数运算避免 double 精度问题（同 parseTonAmountToNanoton 口径）。
int parseBtcAmountToSats(String input) {
  final parts = input.trim().split('.');
  if (parts.length > 2) {
    throw const FormatException('too many dots');
  }
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = (parts.length == 2 ? parts[1] : '').padRight(8, '0');
  if (parts.length == 2 && parts[1].length > 8) {
    throw const FormatException('too many fraction digits');
  }
  return (BigInt.parse(whole) * BigInt.from(btcSatoshiPerUnit) +
          BigInt.parse(frac.isEmpty ? '0' : frac))
      .toInt();
}


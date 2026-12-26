/// 交易历史的统一模型与 EVM 数据层（2026-12-17）。
///
/// EVM 侧：Alchemy 的 `alchemy_getAssetTransfers` 按地址拉历史转账（原生币
/// external/internal + ERC-20），是 BTC Esplora `/address/{a}/txs` 的等价物。
/// 用编译期烘入的 APIKEY_ALCHEMY（见 rpc_client.dart），CI 各平台已注入该
/// define。key 未配置时端点不可用，UI 会显示加载失败态（不静默造假数据）。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart' show Cell;

import 'btc_client.dart';
import 'jetton_client.dart' show TonJettonClient;
import 'rpc_client.dart';
import 'solana_client.dart' show SolanaRpcClient, solanaRpcUrls;
import 'solana_core.dart' show lamportsToSolString;
import 'ton_api_gate.dart';
import 'ton_client.dart'
    show nanotonToTonString, tonMainnetApis, tonTestnetApis, tonTxHashToHex;
import 'wallet_coin_store.dart' show formatTokenAmount, nativeFeeSymbolForChain;
import 'wallet_error.dart';

/// 一条地址交易（BTC / EVM 共用）。金额/手续费为**已格式化的显示文本**
/// （不含正负号与单位，正负号由 UI 按 isSent 加，单位由 symbol 给）。
class AddressTx {
  const AddressTx({
    required this.txid,
    required this.confirmed,
    this.blockTime,
    required this.isSent,
    required this.peerAddress,
    required this.amountText,
    required this.symbol,
    this.feeText,
    this.feeTextExternal,
    this.feeSymbol,
    this.note,
    this.isCoinbase = false,
    this.failed = false,
  });

  final String txid;
  final bool confirmed;

  /// 区块时间（Unix 秒）；未上块为 null。
  final int? blockTime;

  /// 是否支出（从本地址转出）。
  final bool isSent;

  /// 对方地址：支出取 to、收入取 from；自转/无对方为空串。
  final String peerAddress;

  /// 净变动（格式化文本，绝对值，如 "0.0234"）。符号由 UI 加。
  final String amountText;

  /// 单位符号（BTC / ETH / 代币 symbol）。
  final String symbol;

  /// 手续费（格式化文本，绝对值）；拿不到为 null（UI 不显示）。
  /// jetton 发款时这是内部 gas（wallet 合约执行转发那笔）。
  final String? feeText;

  /// 外部 gas（主地址签名转账那笔，用户 TON 余额真正扣的）；
  /// 仅 jetton 发款且关联到主地址交易时有值，其余为 null。
  final String? feeTextExternal;

  /// 手续费币种符号（链原生币，如 BTC/ETH/POL/TON），与实际转账代币可能不同。
  /// 用于 UI 标签写明币种，避免把手续费误认为转账代币。
  final String? feeSymbol;

  /// 执行失败（EVM 回执 status=0）。广播成功不代表执行成功：gas 不足等
  /// 原因会 revert，金额原封退回但手续费照扣（老板 2026-12-19）。
  final bool failed;

  /// 交易备注（TON comment / jetton forward_payload）；无备注为 null。
  final String? note;

  /// 是否挖矿奖励（BTC coinbase）；EVM 恒 false。
  final bool isCoinbase;
}

/// BTC 交易 → 统一模型。金额/手续费沿用 satoshiToBtcString。
AddressTx addressTxFromBtc(BtcAddressTx tx, String symbol) => AddressTx(
  txid: tx.txid,
  confirmed: tx.confirmed,
  blockTime: tx.blockTime,
  isSent: tx.isSent,
  peerAddress: tx.peerAddress,
  amountText: satoshiToBtcString(tx.amountSats),
  symbol: symbol,
  feeText: tx.feeSats == null ? null : satoshiToBtcString(tx.feeSats!),
  isCoinbase: tx.isCoinbase,
);

/// EVM 一页历史 + 下一页游标（Alchemy pageKey）。
class EvmAddressTxsPage {
  const EvmAddressTxsPage({required this.txs, this.nextCursor});

  final List<AddressTx> txs;

  /// Alchemy pageKey（10 分钟 TTL）；null = 没有更多。
  final String? nextCursor;
}

/// 两路（收发）查询的中间结果。
class _TransferQuery {
  const _TransferQuery(this.transfers, this.pageKey);

  final List<dynamic> transfers;
  final String? pageKey;
}

/// EVM 分页游标：收发两路各有独立 pageKey（Alchemy 的 pageKey 是 per-query，
/// 串用会拿到错方向的数据）。编码成一个 JSON 字符串在 UI 的单个 cursor 里传。
/// 任一路为 null 表示该路已翻完，下次从首页重取（按 txid 去重，不会重复显示）。
String encodeEvmCursor({String? from, String? to}) =>
    jsonEncode({'f': from, 't': to});

/// 解码 EVM 游标；格式非法（老数据/手改）时返回两路都 null（= 从头取）。
({String? from, String? to}) decodeEvmCursor(String? cursor) {
  if (cursor == null || cursor.isEmpty) return (from: null, to: null);
  try {
    final decoded = jsonDecode(cursor) as Map<String, dynamic>;
    return (from: decoded['f'] as String?, to: decoded['t'] as String?);
  } catch (_) {
    return (from: null, to: null);
  }
}

/// 该链是否支持 Alchemy 的 `internal` transfer category（纯函数，供测试）。
/// 实测 ETH 主/测试网与 Polygon 主网（MATIC）支持；polygon-amoy 会报
/// "The 'internal' category is only supported for ETH and MATIC"。
/// BNB Smart Chain 主网按 Alchemy Transfers API 文档也支持 internal。
bool supportsInternalCategory(String chain) => switch (chain) {
  'ethereum' || 'sepolia' || 'polygon' || 'bsc' => true,
  _ => false,
};

/// chain 名 → Alchemy 网络 key（alchemyRpcUrl 的入参）。ethereum 走 mainnet。
String _alchemyNetwork(String chain) => switch (chain) {
  'ethereum' => 'mainnet',
  'sepolia' => 'sepolia',
  'polygon' => 'polygon',
  'polygon-amoy' => 'polygon-amoy',
  'bsc' => 'bnb-mainnet',
  _ => 'mainnet',
};

/// 用 Alchemy `alchemy_getAssetTransfers` 按地址拉历史（新→旧）。
///
/// [address] 本地址（0x...）。[chain] 决定 Alchemy 端点。
/// [contractAddress] 非空时只取该 ERC-20 合约的 transfer（代币弹层跟自己的
/// 历史）；null 表示原生币弹层（external + internal + 全部 erc20）。
/// [pageKey] 续页游标，null 取首页。
///
/// 收发两路分别查（Alchemy 的 fromAddress/toAddress 是「与」关系，不能一次
/// 拿全），按 hash+from+to+asset+uniqueId 去重后按时间倒序合并。
Future<EvmAddressTxsPage> fetchEvmAddressTxs(
  String address, {
  required String chain,
  String? contractAddress,
  String? pageKey,
  int maxCount = 50,
}) async {
  final url = alchemyRpcUrl(_alchemyNetwork(chain));
  if (url == null) {
    throw const WalletError(
      WalletErrorCode.queryFailed,
      'Alchemy API key not configured',
    );
  }

  // Alchemy 的 `internal` category 只支持 ETH + MATIC 主网（实测 polygon-amoy
  // 测试网报错："The 'internal' category is only supported for ETH and MATIC"）。
  // 代币弹层只查 erc20；原生币按链决定要不要带 internal。
  final supportsInternal = supportsInternalCategory(chain);
  final categories = contractAddress != null
      ? <String>['erc20']
      : supportsInternal
      ? <String>['external', 'internal', 'erc20']
      : <String>['external', 'erc20'];
  final contractFilter = contractAddress == null
      ? null
      : <String>[contractAddress.toLowerCase()];

  Future<_TransferQuery> query({required String dir, String? cursor}) async {
    Future<_TransferQuery> send({required bool withMetadata}) async {
      final params = <String, dynamic>{
        'fromBlock': '0x0',
        'toBlock': 'latest',
        'category': categories,
        'maxCount': '0x${maxCount.toRadixString(16)}',
        'order': 'desc',
      };
      if (withMetadata) params['withMetadata'] = true;
      // dir: 'from' = 本地址转出, 'to' = 本地址收入
      if (dir == 'from') {
        params['fromAddress'] = address.toLowerCase();
      } else {
        params['toAddress'] = address.toLowerCase();
      }
      if (contractFilter != null) params['contractAddresses'] = contractFilter;
      if (cursor != null) params['pageKey'] = cursor;

      final body = jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'alchemy_getAssetTransfers',
        'params': [params],
      });
      final res = await http
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw WalletError(
          WalletErrorCode.queryFailed,
          'Alchemy HTTP ${res.statusCode}',
        );
      }
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final error = decoded['error'] as Map<String, dynamic>?;
      if (error != null) {
        throw WalletError(
          WalletErrorCode.queryFailed,
          'Alchemy RPC: ${error['message'] ?? error['code']}',
        );
      }
      final result = decoded['result'] as Map<String, dynamic>? ?? {};
      return _TransferQuery(
        result['transfers'] as List<dynamic>? ?? const [],
        result['pageKey'] as String?,
      );
    }

    try {
      return await send(withMetadata: true);
    } on WalletError catch (error) {
      // Alchemy 文档指 withMetadata 仅对部分网络开放（如 BSC 可能不支持）；
      // 该参数只为历史时间戳，缺它时降级重查，不整页报错（2026-12-26）
      if (!(error.detail ?? '').toLowerCase().contains('metadata')) rethrow;
      return send(withMetadata: false);
    }
  }

  // 收发两路各有独立游标（#6/#7/#9：pageKey 是 per-query 的，串用会拿到
  // 错方向数据；把两路 cursor 分开解出、各喂各的查询）。
  // 两路互不依赖，并发拉取（审查 P3 #1）：串行最坏 2×20s，并发最坏 20s。
  // 错误语义不变——任一失败 Future.wait 抛错，同 catch 处理→三点翻红。
  final cursors = decodeEvmCursor(pageKey);
  final results = await Future.wait([
    query(dir: 'from', cursor: cursors.from),
    query(dir: 'to', cursor: cursors.to),
  ]);
  final sent = results[0];
  final received = results[1];

  // 去重键用 hash|from|to：同一笔交易在收发两路都会出现（自转账甚至两路都是
  // 同一 from/to）。不能把 uniqueId 或 asset 放进键里——uniqueId 含查询方向，
  // 两路不同；native ETH 的 asset 一路是 "ETH"、另一路为空，放进键会导致
  // 同一 txid 出现两条记录、且一条没币种（老板 2026-12-19 实测）。
  // 重复时优先保留 asset 非空的那条（显示币种）。
  final byKey = <String, Map<String, dynamic>>{};
  final raw = <Map<String, dynamic>>[];
  for (final item in [...sent.transfers, ...received.transfers]) {
    final m = item as Map<String, dynamic>;
    final key = '${m['hash']}|${m['from']}|${m['to']}';
    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = m;
    } else if ((existing['asset'] as String?)?.isEmpty ?? true) {
      byKey[key] = m; // 旧条目无 asset，换成本条
    }
  }
  raw.addAll(byKey.values);

  final me = address.toLowerCase();
  final txs = raw.map((m) {
    final from = (m['from'] as String?) ?? '';
    final to = (m['to'] as String?) ?? '';
    final isSent = from.toLowerCase() == me;
    final peer = isSent ? to : from;

    // 金额：优先 rawContract.value（十六进制最小单位字符串，精度无损），回退
    // value（Alchemy 已按 decimals 转好的 double，可能丢精度）。
    // 容错（审查 #3）：decimal/value 兼容 String 与 JSON number 两种类型，
    // 单条解析失败只回退该条、不让一条坏数据毁掉整页映射。
    final rawContract = m['rawContract'] as Map<String, dynamic>? ?? {};
    final decimals = _parseDecimal(rawContract['decimal']);
    final valueDouble = m['value'] as num? ?? 0;
    var amountText = valueDouble.toString();
    final rawVal = rawContract['value'];
    if (rawVal is String) {
      final parsed = BigInt.tryParse(rawVal); // Dart 原生支持 '0x' 前缀
      if (parsed != null) amountText = formatTokenAmount(parsed, decimals);
    }

    // 时间：Alchemy 返回 ISO 8601（withMetadata=true）→ Unix 秒。
    final meta = m['metadata'] as Map<String, dynamic>? ?? {};
    final ts = meta['blockTimestamp'] as String?;
    final blockTime = ts == null ? null : _parseIsoSeconds(ts);
    final blockNumHex = m['blockNum'] as String?;

    return AddressTx(
      txid: (m['hash'] as String?) ?? '',
      confirmed: blockNumHex != null,
      blockTime: blockTime,
      isSent: isSent,
      peerAddress: peer,
      amountText: amountText,
      symbol:
          (m['asset'] as String?) ??
          (contractAddress != null ? 'TOKEN' : 'ETH'),
    );
  }).toList()..sort((a, b) => (b.blockTime ?? 0).compareTo(a.blockTime ?? 0));

  // 补查支出交易的 gas 手续费（老板 2026-12-18）：只查出去的交易 hash，
  // 收入不显示手续费。按 txid 回填到对应 AddressTx，顺带带回失败状态。
  final sentHashes = txs.where((t) => t.isSent).map((t) => t.txid).toSet();
  if (sentHashes.isNotEmpty) {
    final fees = await _fetchEvmGasFees(sentHashes, url);
    if (fees.isNotEmpty) {
      for (var i = 0; i < txs.length; i++) {
        final info = fees[txs[i].txid];
        if (info == null) continue;
        final old = txs[i];
        txs[i] = AddressTx(
          txid: old.txid,
          confirmed: old.confirmed,
          blockTime: old.blockTime,
          isSent: old.isSent,
          peerAddress: old.peerAddress,
          amountText: old.amountText,
          symbol: old.symbol,
          feeText: info.feeText,
          failed: info.failed,
        );
      }
    }
  }

  // 两路游标各自带回（#6/#7/#9）：都为 null 才表示没有更多；
  // 任一路到头（null）下次从首页重取该路、按 txid 去重即可。
  final nextCursor = sent.pageKey == null && received.pageKey == null
      ? null
      : encodeEvmCursor(from: sent.pageKey, to: received.pageKey);
  return EvmAddressTxsPage(txs: txs, nextCursor: nextCursor);
}

/// EVM gas 手续费文本：gasUsed(wei 单位 gas) × effectiveGasPrice(wei/gas)
/// = fee(wei)，按 18 位转成原生币（ETH/POL）显示。纯函数便于单测。
String formatEvmGasFeeText(BigInt gasUsed, BigInt gasPrice) =>
    formatTokenAmount(gasUsed * gasPrice, 18);

/// 一笔转出交易的回执摘要：手续费文本 + 是否执行失败（status=0）。
class _EvmReceiptInfo {
  const _EvmReceiptInfo({this.feeText, this.failed = false});
  final String? feeText;
  final bool failed;
}

/// 批量查 EVM 交易的 gas 手续费（老板 2026-12-18：代币转账也要显示手续费）。
/// 顺带带回执行失败状态（老板 2026-12-19：失败交易要打「失败」徽标）。
///
/// Alchemy 的 assetTransfers 不含 gas 字段，须用 eth_getTransactionReceipt
/// 补查：fee(wei) = gasUsed × effectiveGasPrice，再用 formatTokenAmount 按
/// 18 位转成原生币（ETH/POL）显示文本。查不到的 hash 不进映射（该笔不显示
/// 手续费，不影响交易本身）。[url] 是该链的 Alchemy JSON-RPC 端点。
Future<Map<String, _EvmReceiptInfo>> _fetchEvmGasFees(
  Set<String> hashes,
  String url,
) async {
  final result = <String, _EvmReceiptInfo>{};
  if (hashes.isEmpty) return result;
  // 分批限并发：一次刷新可能带几十上百笔转出交易，全并发会撞 Alchemy 限流。
  const batchSize = 8;
  final hashList = hashes.toList();
  for (var i = 0; i < hashList.length; i += batchSize) {
    final batch = hashList.skip(i).take(batchSize);
    await Future.wait(batch.map((hash) async {
      try {
        final body = jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'eth_getTransactionReceipt',
          'params': [hash],
        });
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: body,
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) return;
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final receipt = decoded['result'] as Map<String, dynamic>?;
        if (receipt == null) return;
        final failed = receipt['status'] == '0x0';
        final gasUsed = BigInt.tryParse(receipt['gasUsed'] as String? ?? '') ??
            BigInt.zero;
        final gasPrice = BigInt.tryParse(
              (receipt['effectiveGasPrice'] as String?) ??
                  (receipt['gasPrice'] as String?) ??
                  '',
            ) ??
            BigInt.zero;
        String? feeText;
        if (gasUsed != BigInt.zero && gasPrice != BigInt.zero) {
          feeText = formatEvmGasFeeText(gasUsed, gasPrice);
        }
        result[hash] = _EvmReceiptInfo(feeText: feeText, failed: failed);
      } catch (_) {
        // 单笔查失败：跳过，不影响其它交易
      }
    }));
  }
  return result;
}

/// 解析 Alchemy `rawContract.decimal`：兼容 hex 字符串（"0x12"）、十进制
/// 字符串、JSON number；解析失败回退 18。Dart 的 int.tryParse 原生支持 '0x'。
int _parseDecimal(Object? value) {
  if (value == null) return 18;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 18;
  return 18;
}

/// ISO 8601（含 Z / 毫秒）→ Unix 秒。Alchemy 形如 2024-06-15T10:30:00.000Z。
int? _parseIsoSeconds(String iso) {
  final t = DateTime.tryParse(iso);
  return t == null ? null : t.millisecondsSinceEpoch ~/ 1000;
}

/// 通用历史页（BTC/EVM 统一，供 UI 使用）。
class AddressTxsPage {
  const AddressTxsPage({required this.txs, this.nextCursor});

  final List<AddressTx> txs;
  final String? nextCursor;
}

// ── TON jetton 历史解析（老板 2026-12-18）──────────────────────────────
// toncenter getTransactions 给的是原始交易，jetton 收支要从消息 body（base64
// BOC）里解 op 与代币额。查「用户的 jetton wallet 地址」的历史即可天然按合约
// 隔离，不会串成原生 GRAM 历史。

/// jetton 消息里的三个标准 op（TEP-74 / TEP-89）：
/// - internal_transfer：wallet 收到代币（收款），字段 query_id, amount, from
/// - transfer：wallet 发出代币（发款），字段 query_id, amount, destination
/// - transfer notification：wallet 通知 owner 收款，字段 query_id, amount, sender
const int _jettonOpInternalTransfer = 0x2c76b973;
const int _jettonOpTransfer = 0x0f8a7ea5;
const int _jettonOpNotification = 0x7362d09c;

/// TON 历史每页条数（getTransactions limit=20，原生与 jetton 同一口径）。
/// 满页才认为可能还有下一页（BTC 同款判断），不足满页即到链上尽头。
const int _kTonHistoryPageSize = 20;

/// 一条 jetton 消息的解析结果：[amountRaw] 是最小单位代币额（未除 decimals）；
/// [direction] 为 'in'（收）或 'out'（发）；[peer] 是对方地址（已转 friendly 串）。
class JettonMove {
  const JettonMove(this.amountRaw, this.direction, this.peer);

  final BigInt amountRaw;
  final String direction;
  final String peer;
}

/// 解析一条 jetton 消息的 base64 BOC body，成功返回 [JettonMove]，否则 null。
/// 可单测的纯函数：BOC 非法、op 不认识、字段缺失都返回 null（跳过该交易）。
JettonMove? parseJettonMove(String? bodyB64) {
  if (bodyB64 == null || bodyB64.isEmpty) return null;
  try {
    final slice = Cell.fromBase64(bodyB64).beginParse();
    final op = slice.loadUint32();
    // 这三个 op 的前两字段布局一致：query_id(64) + amount(Coins)
    if (op != _jettonOpInternalTransfer &&
        op != _jettonOpTransfer &&
        op != _jettonOpNotification) {
      return null;
    }
    slice.loadUintBig(64); // query_id
    final amount = slice.loadCoins(); // 代币最小单位，VarUInteger 16
    // 第三个字段是对端地址：internal_transfer=from，transfer=destination，
    // notification=sender。不同实现都按 MsgAddress 编码，统一 loadAddressAny。
    String peer = '';
    try {
      final addr = slice.loadAddressAny();
      if (addr != null) peer = addr.toString();
    } catch (_) {
      // 对方地址解析失败不影响金额——peer 留空，UI 会隐藏对方地址行
    }
    final direction = op == _jettonOpTransfer ? 'out' : 'in';
    return JettonMove(amount, direction, peer);
  } catch (_) {
    return null;
  }
}

/// 从 jetton wallet 交易的 in_msg / out_msgs 解析结果确定气泡的对方地址与失败态。
///
/// [income] 是 in_msg 的解析结果（transfer op 也算 'out'，即发款）；
/// [outgoing] 是 out_msgs 中第一条 jetton 消息，[outPeer] 是它的 destination。
/// 发款时 in_msg 就带 transfer body（收款人地址在 move.peer），只有成功转发
/// 才会产生 out_msgs 里的 internal_transfer——此前直接取 `isSent ? outPeer : move.peer`
/// 把 outPeer 为空的普通发款/失败发款都标成「自付自收 / Self-spend」（老板 2026-12-24）。
({String peer, bool failed}) resolveJettonMoveDisplay(
  JettonMove? income,
  JettonMove? outgoing,
  String outPeer,
) {
  final move = income ?? outgoing;
  if (move == null) return (peer: '', failed: false);
  final isSent = move.direction == 'out';
  return (
    // 收款一律用 in_msg 的 sender，不被 out_msgs 的 notification 覆盖。
    peer: isSent && outPeer.isNotEmpty ? outPeer : move.peer,
    // 标准 jetton wallet 的 transfer 成功必发 internal_transfer；
    // in_msg 带 transfer 而 out_msgs 无任何 jetton 消息 = 合约中止（709 等）。
    failed: isSent && outgoing == null,
  );
}

/// 解析 TON 交易备注（可单测纯函数，老板 2026-12-18）：
/// 返回备注文本，无备注 / 解析失败返回 null（UI 不显示）。
/// 支持三类 body：
///  1) 纯文本 comment：op=0，后接 UTF-8 字节；
///  2) jetton transfer notification(0x7362d09c)：备注在 forward_payload；
///  3) jetton transfer(0x0f8a7ea5)：备注在 forward_payload。
/// forward_payload 是 `Either Cell ^Cell`：1 bit 标志，0=inline（剩余 bits），
/// 1=ref（loadRef）。payload cell 内是 op=0 + UTF-8 文本。
String? parseTonComment(String? bodyB64) {
  if (bodyB64 == null || bodyB64.isEmpty) return null;
  try {
    final slice = Cell.fromBase64(bodyB64).beginParse();
    final op = slice.loadUint32();
    if (op == 0) return _decodeCommentText(slice.asCell());

    if (op != _jettonOpNotification && op != _jettonOpTransfer) return null;
    // query_id(64) + amount(Coins) + sender/destination(MsgAddress)
    slice.loadUintBig(64);
    slice.loadCoins();
    slice.loadAddressAny();
    if (op == _jettonOpTransfer) {
      // transfer 比 notification 多一段：response_destination + custom_payload + forward_ton_amount
      slice.loadAddressAny();
      if (slice.loadBit()) slice.loadRef(); // custom_payload (Maybe ^Cell)
      slice.loadCoins(); // forward_ton_amount
    }
    final kind = slice.loadUint(1); // Either: 0=inline, 1=ref
    final payload = kind == 1 ? slice.loadRef() : slice.asCell();
    final payloadSlice = payload.beginParse();
    final payloadOp = payloadSlice.loadUint32();
    if (payloadOp != 0) return null; // 非文本 payload（如加密备注）跳过
    return _decodeCommentText(payloadSlice.asCell());
  } catch (_) {
    return null;
  }
}

/// 把 cell 剩余字节按 UTF-8 解码为备注；空串/非法 UTF-8/超长返回 null。
String? _decodeCommentText(Cell cell) {
  try {
    final slice = cell.beginParse();
    final bytes = slice.loadBuffer(slice.remainingBits ~/ 8);
    if (bytes.isEmpty) return null;
    final text = utf8.decode(bytes);
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

/// 从 toncenter v2 的一条消息里取备注（老板 2026-12-22 修 TON 备注消失）。
///
/// toncenter 现在把 `msg_data` 按 `@type` 分类返回，纯文本备注不再是 BOC cell：
/// - `msg.dataText`：`text` 是 **base64 编码的 UTF-8 明文**（没有 op=0 前缀），
///   不能再交给 [parseTonComment]（那会按 BOC 解析直接失败）；`message` 是
///   toncenter 解好的明文，可作兜底。
/// - `msg.dataRaw`（及旧版无 `@type` 的响应）：`body` 才是 base64 BOC cell，
///   交给 [parseTonComment] 解 op=0 文本或 jetton forward_payload。
String? parseTonMsgComment(Map<String, dynamic>? msg) {
  final msgData = msg?['msg_data'] as Map<String, dynamic>?;
  if (msgData == null) return null;
  if (msgData['@type'] == 'msg.dataText') {
    final text = msgData['text'] as String?;
    String? decoded;
    if (text != null && text.isNotEmpty) {
      try {
        decoded = utf8.decode(base64.decode(text));
      } catch (_) {
        // text 非 base64 时退回 toncenter 已解好的 message 字段
      }
    }
    decoded ??= msg!['message'] as String?;
    return (decoded == null || decoded.isEmpty) ? null : decoded;
  }
  return parseTonComment(msgData['body'] as String?);
}

/// 用 toncenter v2 `getTransactions` 按地址拉历史（新→旧）。
///
/// [address] 本地址（EQ/UQ...）。[testnet] 选测试网端点。[cursor] 续页，
/// null 取首页。toncenter 分页靠上一页最后一条的 lt + hash。
///
/// 收支判定：in_msg.source 非空 = 收入（对方为 source）；source 为空（外部
/// 入站消息，自己发起）= 支出，金额取 out_msgs 的第一笔 value。jetton 转账
/// 的 in_msg.value 恒为 1 nanoton（真实代币额在 body 里），这里只看原生 TON，
/// value=1 且无 out 的不计入（避免显示误导性的 "1"）。
Future<EvmAddressTxsPage> fetchTonAddressTxs(
  String address, {
  required bool testnet,
  required String symbol,
  ({String lt, String hash})? cursor,
}) async {
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    final query = <String, String>{
      'address': address,
      'limit': '20',
      if (cursor != null) ...{'lt': cursor.lt, 'hash': cursor.hash},
    };
    final uri = Uri.parse('$base/getTransactions')
        .replace(queryParameters: query);
    try {
      final res = await TonApiGate.instance.run(
        uri.host,
        () => http
            .get(uri, headers: TonApiGate.headersFor(uri.host))
            .timeout(const Duration(seconds: 15)),
        rateLimited: (r) => r.statusCode == 429,
        authRejected: (r) => r.statusCode == 401 || r.statusCode == 403,
        markBadKeyOn: (r) => r.statusCode == 401,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) throw Exception('toncenter: ${json['error']}');
      final list = (json['result'] as List?) ?? const [];

      final txs = <AddressTx>[];
      for (final raw in list) {
        final tx = raw as Map<String, dynamic>;
        final inMsg = tx['in_msg'] as Map<String, dynamic>? ?? {};
        final outMsgs = (tx['out_msgs'] as List?) ?? const [];
        final tid = tx['transaction_id'] as Map<String, dynamic>? ?? {};
        final hashB64 = tid['hash'] as String? ?? '';
        final hashHex = hashB64.isEmpty ? '' : tonTxHashToHex(hashB64);
        final utime = tx['utime'] as int?;
        final feeRaw = tx['fee'] as String?;
        final feeText = feeRaw == null
            ? null
            : nanotonToTonString(int.tryParse(feeRaw) ?? 0);
        final source = inMsg['source'] as String? ?? '';

        final isSent = source.isEmpty;
        String amountText;
        String peer;
        if (isSent) {
          // 自己发起：金额取第一笔出站 value（跳过 0 值/通知消息）
          final outgoing = outMsgs.where((m) {
            final map = m as Map<String, dynamic>;
            final v = map['value'] as String?;
            return v != null && (int.tryParse(v) ?? 0) > 0;
          }).toList();
          if (outgoing.isEmpty) continue; // 纯合约调用/0 值，不显示
          final first = outgoing.first as Map<String, dynamic>;
          amountText = nanotonToTonString(
            int.tryParse(first['value'] as String) ?? 0,
          );
          peer = (first['destination'] as String?) ?? '';
        } else {
          // 收入：in_msg.value
          final valueRaw = inMsg['value'] as String? ?? '0';
          final value = int.tryParse(valueRaw) ?? 0;
          // value=1 nanoton 的 jetton/内部转账，真实代币额在 body，跳过
          if (value <= 1) continue;
          amountText = nanotonToTonString(value);
          peer = source;
        }

        // 备注（老板 2026-12-18）：收款在 in_msg body，发款在转出消息 body；
        // 2026-12-22 起 toncenter 纯文本 comment 走 msg.dataText.text，统一由
        // parseTonMsgComment 兼容两种 msg_data 形态。
        String? note = parseTonMsgComment(inMsg);
        if (note == null) {
          for (final om in outMsgs) {
            note = parseTonMsgComment(om as Map<String, dynamic>);
            if (note != null) break;
          }
        }

        txs.add(
          AddressTx(
            txid: hashHex,
            confirmed: true, // getTransactions 只返回已上链交易
            blockTime: utime,
            isSent: isSent,
            peerAddress: peer,
            amountText: amountText,
            symbol: symbol,
            feeText: feeText,
            note: note,
          ),
        );
      }

      // 游标：取最后一条原始交易的 lt + hash（base64，含 /+= 要原样带回）。
      // 按 BTC 口径：只有满页（= limit 20）才认为可能还有下一页，不足满页
      // 说明已到链上尽头，不给游标——「加载更多」按钮随之消失，不再空点。
      String? nextCursor;
      if (list.length >= _kTonHistoryPageSize) {
        final lastTid =
            (list.last as Map<String, dynamic>)['transaction_id']
                as Map<String, dynamic>?;
        final lastLt = lastTid?['lt'] as String?;
        final lastHash = lastTid?['hash'] as String?;
        if (lastLt != null &&
            lastLt.isNotEmpty &&
            lastHash != null &&
            lastHash.isNotEmpty) {
          nextCursor = '$lastLt:$lastHash'; // 用 ':' 分隔，hash 本身不含 ':'
        }
      }
      return EvmAddressTxsPage(txs: txs, nextCursor: nextCursor);
    } catch (e) {
      lastError = e;
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'TON history: $lastError');
}

/// 查 owner 主地址历史，建「发出的 jetton transfer 消息 hash → 该主地址交易 fee」映射。
///
/// 一笔 jetton 发款在链上是两笔交易：主地址签名发出 transfer（外部 gas，从
/// 用户 TON 余额扣）+ jetton wallet 执行转发（内部 gas，从押金扣）。两笔通过
/// msg hash 关联：wallet 发款交易的 in_msg.hash == 主地址 SEND 的 out_msg.hash。
/// 失败返回空映射（外部 gas 显示不出来，不影响内部 gas 与交易本身）。
Future<Map<String, String>> _fetchOwnerExternalGas(
  String owner, {
  required bool testnet,
  required String base,
  required Set<String> sendHashes,
}) async {
  final result = <String, String>{};
  try {
    final uri = Uri.parse('$base/getTransactions').replace(
      queryParameters: {'address': owner, 'limit': '40'},
    );
    final res = await TonApiGate.instance.run(
      uri.host,
      () => http
          .get(uri, headers: TonApiGate.headersFor(uri.host))
          .timeout(const Duration(seconds: 15)),
      rateLimited: (r) => r.statusCode == 429,
      authRejected: (r) => r.statusCode == 401 || r.statusCode == 403,
      markBadKeyOn: (r) => r.statusCode == 401,
    );
    if (res.statusCode != 200) return result;
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    if (json['ok'] != true) return result;
    for (final raw in (json['result'] as List?) ?? const []) {
      final tx = raw as Map<String, dynamic>;
      final feeRaw = tx['fee'] as String?;
      if (feeRaw == null) continue;
      final feeText = nanotonToTonString(int.tryParse(feeRaw) ?? 0);
      for (final om in (tx['out_msgs'] as List?) ?? const []) {
        final h = (om as Map<String, dynamic>)['hash'] as String?;
        if (h != null && sendHashes.contains(h)) result[h] = feeText;
      }
    }
  } catch (_) {
    // 关联查询失败：外部 gas 不显示，不影响主流程
  }
  return result;
}

/// 拉某个 jetton 的历史（老板 2026-12-18）：先定位 [owner] 在 [master] 下的
/// jetton wallet 地址，再查该 wallet 的 getTransactions——它的每笔交易天然
/// 只属于这一个 jetton，不会串成原生 GRAM 历史。
///
/// - 收：in_msg body 是 internal_transfer(2c76b973) / notification(7362d09c)
/// - 发：某笔的 out_msg body 是 internal_transfer 或 transfer(0f8a7ea5)
/// 解不出 body 的交易跳过（不误显成原生币）。金额按 [decimals] 格式化，
/// 符号用币种自己的 [symbol]，手续费是 native TON（body 里的 in.value）。
Future<AddressTxsPage> fetchTonJettonAddressTxs(
  String owner, {
  required String master,
  required bool testnet,
  required int decimals,
  required String symbol,
  ({String lt, String hash})? cursor,
}) async {
  // 1) 定位 owner 在该 master 下的 jetton wallet（一次 getStateStack RPC）
  final jetton = TonJettonClient(testnet: testnet);
  String wallet;
  try {
    wallet = await jetton.fetchWalletAddress(master, owner, testnet: testnet);
  } finally {
    jetton.dispose();
  }

  // 2) 查 wallet 地址的历史（与原生 TON 同端点、同节流闸）
  final bases = testnet ? tonTestnetApis : tonMainnetApis;
  Object? lastError;
  for (final base in bases) {
    final query = <String, String>{
      'address': wallet,
      'limit': '20',
      if (cursor != null) ...{'lt': cursor.lt, 'hash': cursor.hash},
    };
    final uri = Uri.parse('$base/getTransactions')
        .replace(queryParameters: query);
    try {
      final res = await TonApiGate.instance.run(
        uri.host,
        () => http
            .get(uri, headers: TonApiGate.headersFor(uri.host))
            .timeout(const Duration(seconds: 15)),
        rateLimited: (r) => r.statusCode == 429,
        authRejected: (r) => r.statusCode == 401 || r.statusCode == 403,
        markBadKeyOn: (r) => r.statusCode == 401,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) throw Exception('toncenter: ${json['error']}');
      final list = (json['result'] as List?) ?? const [];

      final txs = <AddressTx>[];
      // 发款的 wallet in_msg.hash == 主地址 SEND 那笔的 out_msg.hash，
      // 用它把主地址外部 gas（用户 TON 真正扣的那笔）关联回来（老板 2026-12-18）。
      // 记录每条发款 AddressTx 对应的 in_msg.hash，回填时按此定位。
      final sendHashes = <String>[];      // 与 txs 中发款项一一对应
      final sentTxIndices = <int>[];      // 发款项在 txs 里的下标
      for (final raw in list) {
        final tx = raw as Map<String, dynamic>;
        final tid = tx['transaction_id'] as Map<String, dynamic>? ?? {};
        final hashB64 = tid['hash'] as String? ?? '';
        final hashHex = hashB64.isEmpty ? '' : tonTxHashToHex(hashB64);
        final utime = tx['utime'] as int?;
        final feeRaw = tx['fee'] as String?;
        final feeText = feeRaw == null
            ? null
            : nanotonToTonString(int.tryParse(feeRaw) ?? 0);

        // 收款优先：in_msg 的 internal_transfer / notification
        final inMsg = tx['in_msg'] as Map<String, dynamic>? ?? {};
        final inBody = (inMsg['msg_data'] as Map<String, dynamic>?)?['body'] as String?;
        final income = parseJettonMove(inBody);

        // 扫 out_msgs 找 jetton 消息：成功发款会有 internal_transfer，
        // 收款会有 transfer_notification；失败发款 out_msgs 为空（709 等）。
        JettonMove? outgoing;
        String outPeer = '';
        Map<String, dynamic>? outMsg;
        for (final om in (tx['out_msgs'] as List?) ?? const []) {
          final omMap = om as Map<String, dynamic>;
          final obody =
              (omMap['msg_data'] as Map<String, dynamic>?)?['body'] as String?;
          final move = parseJettonMove(obody);
          if (move != null) {
            outgoing = move;
            outPeer = (omMap['destination'] as String?) ?? move.peer;
            outMsg = omMap;
            break;
          }
        }

        final move = income ?? outgoing;
        if (move == null) continue; // 解不出 jetton 信息的交易跳过
        final isSent = move.direction == 'out';
        final display = resolveJettonMoveDisplay(income, outgoing, outPeer);
        final sendHash = isSent ? (inMsg['hash'] as String?) : null;
        // 备注（老板 2026-12-18）：jetton 的 transfer / notification body 落在
        // wallet 地址的 in_msg 上（含 forward_payload 备注），发款也一样——
        // 所以一律先解析 inMsg，取不到再退回 outMsg；同时兼容 msg.dataText。
        String? note = parseTonMsgComment(inMsg);
        note ??= parseTonMsgComment(outMsg);

        sentTxIndices.add(txs.length);
        sendHashes.add(sendHash ?? '');
        txs.add(
          AddressTx(
            txid: hashHex,
            confirmed: true, // getTransactions 只返回已上链交易
            blockTime: utime,
            isSent: isSent,
            peerAddress: display.peer,
            amountText: formatTokenAmount(move.amountRaw, decimals),
            symbol: symbol,
            feeText: feeText,
            note: note,
            failed: display.failed,
          ),
        );
      }

      // 查一次主地址历史，建 out_msg.hash → 主地址交易 fee 的映射，
      // 把外部 gas 回填到对应发款交易的 feeTextExternal。
      final wanted = sendHashes.where((h) => h.isNotEmpty).toSet();
      if (wanted.isNotEmpty) {
        final extFees = await _fetchOwnerExternalGas(
          owner,
          testnet: testnet,
          base: base,
          sendHashes: wanted,
        );
        for (var i = 0; i < sendHashes.length; i++) {
          final h = sendHashes[i];
          if (h.isEmpty) continue;
          final ext = extFees[h];
          if (ext == null) continue;
          final idx = sentTxIndices[i];
          final old = txs[idx];
          txs[idx] = AddressTx(
            txid: old.txid,
            confirmed: old.confirmed,
            blockTime: old.blockTime,
            isSent: old.isSent,
            peerAddress: old.peerAddress,
            amountText: old.amountText,
            symbol: old.symbol,
            feeText: old.feeText,
            feeTextExternal: ext,
            note: old.note,
            failed: old.failed,
          );
        }
      }

      String? nextCursor;
      if (list.length >= _kTonHistoryPageSize) {
        final lastTid =
            (list.last as Map<String, dynamic>)['transaction_id']
                as Map<String, dynamic>?;
        final lastLt = lastTid?['lt'] as String?;
        final lastHash = lastTid?['hash'] as String?;
        if (lastLt != null &&
            lastLt.isNotEmpty &&
            lastHash != null &&
            lastHash.isNotEmpty) {
          nextCursor = '$lastLt:$lastHash';
        }
      }
      return AddressTxsPage(txs: txs, nextCursor: nextCursor);
    } catch (e) {
      lastError = e;
    }
  }
  throw WalletError(WalletErrorCode.queryFailed, 'TON jetton history: $lastError');
}

/// 按币种链分发拉取历史首页/续页：BTC 走 Esplora、EVM 走 Alchemy
/// getAssetTransfers、TON 走 toncenter getTransactions。
///
/// [address] 当前地址。[chain] 币种链。[symbol] 币种符号（BTC 换算用）。
/// [contractAddress] 代币合约（EVM 代币弹层跟自己的历史；原生币 null）。
/// [cursor] 续页游标（BTC=txid、EVM=收发各一路 pageKey 编码的 JSON、
/// TON=lt:hash），null 取首页。
Future<AddressTxsPage> _fetchAddressTxsUnwrapped(
  String address, {
  required String chain,
  required String symbol,
  String? contractAddress,
  String? cursor,
  int decimals = 18,
}) async {
  if (chain.startsWith('bitcoin')) {
    final page = await fetchBtcAddressTxs(
      address,
      testnet: chain == 'bitcoin-testnet',
      afterTxid: cursor,
    );
    return AddressTxsPage(
      txs: page.txs.map((tx) => addressTxFromBtc(tx, symbol)).toList(),
      nextCursor: page.nextCursor,
    );
  }
  if (chain.startsWith('solana')) {
    return fetchSolanaAddressTxs(
      address,
      chain: chain,
      symbol: symbol,
      contractAddress: contractAddress,
      cursor: cursor,
      decimals: decimals,
    );
  }
  if (chain.startsWith('ton')) {
    // TON 游标是 "lt:hash"（hash 为 base64，不含 ':'）
    ({String lt, String hash})? tonCursor;
    if (cursor != null) {
      // lt 必须是十进制数字（toncenter 分页参数），hash 为 base64；非法游标
      // 当作首页处理，别把脏值传给 toncenter（审查 #12）
      final parts = cursor.split(':');
      if (parts.length == 2 &&
          int.tryParse(parts[0]) != null &&
          parts[1].isNotEmpty) {
        tonCursor = (lt: parts[0], hash: parts[1]);
      }
    }
    // jetton（带合约地址）走专用解析：查该代币的 jetton wallet 历史，
    // 按代币 decimals/symbol 显示真实收支，不再错显成原生 GRAM 历史。
    if (contractAddress != null) {
      return fetchTonJettonAddressTxs(
        address,
        master: contractAddress,
        testnet: chain == 'ton-testnet',
        decimals: decimals,
        symbol: symbol,
        cursor: tonCursor,
      );
    }
    final page = await fetchTonAddressTxs(
      address,
      testnet: chain == 'ton-testnet',
      symbol: symbol,
      cursor: tonCursor,
    );
    return AddressTxsPage(txs: page.txs, nextCursor: page.nextCursor);
  }
  // EVM（含代币宿主链；jetton 走 ton 分支不在这里）
  final page = await fetchEvmAddressTxs(
    address,
    chain: chain,
    contractAddress: contractAddress,
    pageKey: cursor,
  );
  return AddressTxsPage(txs: page.txs, nextCursor: page.nextCursor);
}

/// 统一给历史交易的手续费标注币种符号（老板 2026-12-18）：手续费走链原生币，
/// 与转账的代币不同（如转 USDT 付 ETH），标签必须写明币种避免误解。
AddressTxsPage _withFeeSymbol(AddressTxsPage page, String chain) {
  final feeSymbol = nativeFeeSymbolForChain(chain);
  return AddressTxsPage(
    txs: page.txs
        .map(
          (tx) => tx.feeText == null && tx.feeTextExternal == null
              ? tx
              : AddressTx(
                  txid: tx.txid,
                  confirmed: tx.confirmed,
                  blockTime: tx.blockTime,
                  isSent: tx.isSent,
                  peerAddress: tx.peerAddress,
                  amountText: tx.amountText,
                  symbol: tx.symbol,
                  feeText: tx.feeText,
                  feeTextExternal: tx.feeTextExternal,
                  feeSymbol: feeSymbol,
                  note: tx.note,
                  isCoinbase: tx.isCoinbase,
                  failed: tx.failed,
                ),
        )
        .toList(),
    nextCursor: page.nextCursor,
  );
}

/// Solana 交易历史：getSignaturesForAddress + getTransaction（jsonParsed）。
/// - 原生 SOL：由 preBalances/postBalances 在该地址账户上的净差算出收支金额
///   （转出时额外扣掉 fee，这里把 fee 加回来还原纯转账额）；
/// - SPL 代币：由 preTokenBalances/postTokenBalances 按 mint 聚合该地址的
///   代币净差（ATA 创建/关闭也会反映在余额差里）。
/// 游标为最后一条签名（before），与 getSignaturesForAddress 同形。
Future<AddressTxsPage> fetchSolanaAddressTxs(
  String address, {
  required String chain,
  required String symbol,
  String? contractAddress,
  String? cursor,
  int decimals = 9,
  http.Client? httpClient,
}) async {
  final client = SolanaRpcClient(
    urls: solanaRpcUrls(chain),
    httpClient: httpClient,
  );
  try {
    const limit = 20;
    final infos = await client.getSignaturesForAddress(
      address,
      limit: limit,
      before: cursor,
    );
    final txs = <AddressTx>[];
    // 分批并发取明细（评审 2026-12-26 #4）：公共 RPC 限流严格，逐条串行
    // 一页最坏 20 次往返；批内单条失败重试一次后仍失败则跳过，整批全失败
    // 则抛 WalletError 让页面进入重试态（不静默丢历史），按签名顺序组装。
    const batchSize = 5;
    for (var batchStart = 0;
        batchStart < infos.length;
        batchStart += batchSize) {
      final batch = infos.sublist(
        batchStart,
        (batchStart + batchSize).clamp(0, infos.length),
      );
      final fetched = await Future.wait(
        batch.map((info) async {
          Map<String, dynamic>? detail;
          for (var attempt = 0; attempt < 2; attempt++) {
            try {
              detail = await client.getTransaction(info.signature);
              break;
            } catch (_) {
              if (attempt == 0) {
                await Future<void>.delayed(const Duration(milliseconds: 300));
              }
            }
          }
          return (info: info, detail: detail);
        }),
      );
      if (fetched.every((entry) => entry.detail == null)) {
        throw WalletError(
          WalletErrorCode.queryFailed,
          'Solana getTransaction failed for ${batch.length} signatures',
        );
      }
      for (final entry in fetched) {
        final info = entry.info;
        final detail = entry.detail;
        if (detail == null) continue;
        final meta = detail['meta'] as Map<String, dynamic>? ?? const {};
        final message =
            (detail['transaction'] as Map<String, dynamic>)['message']
                as Map<String, dynamic>;
        final keys = (message['accountKeys'] as List<dynamic>).cast<String>();
        final preBalances = meta['preBalances'] as List<dynamic>? ?? const [];
        final postBalances = meta['postBalances'] as List<dynamic>? ?? const [];
        final fee = (meta['fee'] as num?)?.toInt() ?? 0;
        final failed = info.failed || meta['err'] != null;
        final confirmed = info.blockTime != null && !failed;
        final topInstructions = message['instructions'] as List<dynamic>? ?? const [];
        final innerInstructions = meta['innerInstructions'] as List<dynamic>? ?? const [];
        // ATA → owner 映射：SPL 指令里的 source/destination 是 ATA，
        // 历史列表要展示真实钱包地址（pre/postTokenBalances 带 owner）。
        final ataOwners = <String, String>{};
        for (final key in ['preTokenBalances', 'postTokenBalances']) {
          for (final raw in (meta[key] as List<dynamic>? ?? const [])) {
            final entry = raw as Map<String, dynamic>;
            final accountIndex = (entry['accountIndex'] as num?)?.toInt() ?? -1;
            final owner = entry['owner'] as String?;
            if (owner != null && accountIndex >= 0 && accountIndex < keys.length) {
              ataOwners[keys[accountIndex]] = owner;
            }
          }
        }

      final String amountText;
      final bool isSent;
      final String peerAddress;
      if (contractAddress == null) {
        final index = keys.indexOf(address);
        int delta = 0;
        if (index >= 0 && index < preBalances.length && index < postBalances.length) {
          delta = (postBalances[index] as num).toInt() -
              (preBalances[index] as num).toInt();
        }
        isSent = delta < 0;
        // 发送方还要付交易费，净额 = 余额减少 − 手续费
        final amountLamports = isSent
            ? (-delta - fee).clamp(0, 0x7fffffffffffffff)
            : delta.clamp(0, 0x7fffffffffffffff);
        amountText = lamportsToSolString(amountLamports);
        peerAddress = _solanaTransferPeer(
          instructions: topInstructions,
          address: address,
          isSent: isSent,
          ataOwners: ataOwners,
        );
      } else {
        BigInt preRaw = BigInt.zero;
        BigInt postRaw = BigInt.zero;
        for (final (post, list) in const [
          (false, 'preTokenBalances'),
          (true, 'postTokenBalances'),
        ]) {
          for (final entry in (meta[list] as List<dynamic>? ?? const [])) {
            final map = entry as Map<String, dynamic>;
            if (map['mint'] != contractAddress) continue;
            final owner = map['owner'] as String?;
            final accountIndex = (map['accountIndex'] as num?)?.toInt() ?? -1;
            if (owner != address &&
                (accountIndex < 0 ||
                    accountIndex >= keys.length ||
                    keys[accountIndex] != address)) {
              continue;
            }
            final raw = BigInt.parse(
              ((map['uiTokenAmount'] as Map<String, dynamic>)['amount']
                  as String),
            );
            if (post) {
              postRaw += raw;
            } else {
              preRaw += raw;
            }
          }
        }
        final delta = postRaw - preRaw;
        isSent = delta < BigInt.zero;
        amountText = formatTokenAmount(delta.abs(), decimals);
        peerAddress = _solanaTransferPeer(
          instructions: [...topInstructions, ...innerInstructions.expand(
            (inner) =>
                ((inner as Map<String, dynamic>)['instructions']
                    as List<dynamic>? ?? const []),
          )],
          address: address,
          isSent: isSent,
          mint: contractAddress,
          ataOwners: ataOwners,
        );
      }

      txs.add(
        AddressTx(
          txid: info.signature,
          confirmed: confirmed,
          blockTime: info.blockTime,
          isSent: isSent,
          peerAddress: peerAddress,
          amountText: amountText,
          symbol: symbol,
          feeText: lamportsToSolString(fee),
          failed: failed,
          note: info.memo,
        ),
      );
      }
    }
    return AddressTxsPage(
      txs: txs,
      nextCursor: infos.length == limit ? infos.last.signature : null,
    );
  } finally {
    client.dispose();
  }
}

/// 从 Solana jsonParsed 指令里挑出对方地址。
/// 原生币找 system transfer；SPL 找 transfer/transferChecked 且 mint 匹配。
String _solanaTransferPeer({
  required List<dynamic> instructions,
  required String address,
  required bool isSent,
  String? mint,
  Map<String, String> ataOwners = const {},
}) {
  for (final raw in instructions) {
    final instruction = raw as Map<String, dynamic>;
    final parsed = instruction['parsed'] as Map<String, dynamic>?;
    if (parsed == null) continue;
    final type = parsed['type'] as String?;
    if (type != 'transfer' && type != 'transferChecked') continue;
    final program = instruction['program'] as String?;
    if (mint == null) {
      // 原生 SOL 只认 system transfer，避免误取 SPL 的 ATA 地址
      if (program != 'system') continue;
    } else if (program != null &&
        program != 'spl-token' &&
        program != 'spl-token-2022') {
      continue;
    }
    final info = parsed['info'] as Map<String, dynamic>? ?? const {};
    if (mint != null && info['mint'] != null && info['mint'] != mint) continue;
    final source = info['source'] as String?;
    final destination = info['destination'] as String?;
    if (isSent && destination != null) {
      return ataOwners[destination] ?? destination;
    }
    if (!isSent && source != null) {
      return ataOwners[source] ?? source;
    }
    // spl-token 的 transfer 没有 mint 字段时：按 owner/authority 匹配地址
    final owner = info['owner'] as String? ?? info['authority'] as String?;
    if (owner == address) {
      final peer = isSent ? destination : source;
      return peer == null ? '' : (ataOwners[peer] ?? peer);
    }
  }
  return '';
}

/// 按币种链分发拉取历史首页/续页（对外入口）：内部按链取数据后，统一补上
/// 手续费币种符号。
Future<AddressTxsPage> fetchAddressTxs(
  String address, {
  required String chain,
  required String symbol,
  String? contractAddress,
  String? cursor,
  int decimals = 18,
}) async {
  final page = await _fetchAddressTxsUnwrapped(
    address,
    chain: chain,
    symbol: symbol,
    contractAddress: contractAddress,
    cursor: cursor,
    decimals: decimals,
  );
  return _withFeeSymbol(page, chain);
}

/// 交易去重键（老板 2026-12-19 审查）：优先用 txid；空 txid（TON 偶发缺
/// transaction_id.hash）用内容指纹。这样既能丢掉「fresh 已带回的空 id 旧副本」
/// 避免周期刷新无限累积，又能保留深层页独有的空 id 交易不被一刀切丢弃。
String txDedupKey(AddressTx tx) {
  if (tx.txid.isNotEmpty) return tx.txid;
  return 'no-id|${tx.blockTime}|${tx.isSent}|${tx.amountText}|'
      '${tx.peerAddress}|${tx.feeText ?? ''}';
}

/// 通用历史合并（老板 2026-12-17）：新页在前、旧页保留在后，按 txid 去重。
/// BTC 与 EVM 统一走这里（替换掉原来的 mergeBtcAddressTxs 调用）。
List<AddressTx> mergeAddressTxs(
  List<AddressTx> fresh,
  List<AddressTx>? previous,
) {
  if (previous == null || previous.isEmpty) return fresh;
  final freshKeys = fresh.map(txDedupKey).toSet();
  return [
    ...fresh,
    ...previous.where((tx) => !freshKeys.contains(txDedupKey(tx))),
  ];
}

/// 合并首页并补齐断档（老板 2026-12-19）：
/// 用户可能隔很久才回到历史页，期间新增交易数超过首页容量（BTC 25 / EVM 50 /
/// TON 20）。若只把首页插到旧列表前、旧列表保留，首页最旧几笔和旧列表头部之间
/// 会有一段交易永远不会被显示——游标停在旧列表深处，「加载更多」只往更早拉，
/// 不会回头补这段新交易。
///
/// 做法：首页 [fresh] 与旧列表 [previous] 合并后，检查首页是否已「接上」旧列表
/// （出现任一旧 txid）。没接上就从 [fresh.nextCursor] 循环 [fetchMore] 续拉，直到
/// 拉到某笔已在旧列表里的交易（接上）或无更多游标。最多拉 [maxPages] 页防止无限。
///
/// 返回的列表 = 新拉的（首页 + 补齐页）+ 旧列表，按 txid 去重；**不含游标**——
/// 调用方的「最深处游标」保持不变（用户翻过的页不打回第一页）。
Future<GapFillResult> mergeWithGapFill({
  required AddressTxsPage fresh,
  required List<AddressTx> previous,
  required Future<AddressTxsPage> Function(String cursor) fetchMore,
  int maxPages = 20,
}) async {
  if (previous.isEmpty) return GapFillResult(fresh.txs);

  // 旧列表的去重键集合（txid 或空 id 内容指纹）：用来判断「接上」。
  // 用 txDedupKey 后空 id 交易也有可靠锚点，不再一刀切排除。
  final known = previous.map(txDedupKey).toSet();

  final merged = <AddressTx>[...fresh.txs];
  final seen = merged.map(txDedupKey).toSet();

  bool touchedOldList() => merged.any((tx) => known.contains(txDedupKey(tx)));

  var cursor = fresh.nextCursor;
  var pages = 0;
  var stalled = false; // 续页返回重复数据且游标不前进 → 卡住，断档没补完
  // 首页若已含旧 txid，说明这期间没断档，直接合并旧列表即可
  while (!touchedOldList() && cursor != null && pages < maxPages) {
    final page = await fetchMore(cursor);
    pages++;
    var added = false;
    for (final tx in page.txs) {
      if (seen.add(txDedupKey(tx))) {
        merged.add(tx);
        added = true;
      }
    }
    // 整页都是重复的极端情况：游标原地不动 → 停止，并标记断档没补完
    if (!added && page.nextCursor == cursor) {
      stalled = true;
      break;
    }
    cursor = page.nextCursor;
  }

  // 必须在 addAll 旧列表**之前**判定 hasGap——addAll 后 merged 含旧 txid，
  // touchedOldList() 会恒为 true，把断档误判成已补齐。
  // 没接上、且还有下一页（cursor 非 null）→ 中间仍有交易没显示。两种情况：
  //  ① 拉满 maxPages；② 游标卡住提前 break（stalled）。
  // 拉到链头（cursor=null）或已接上都不算断档。
  final hasGap = (pages >= maxPages || stalled) &&
      !touchedOldList() &&
      cursor != null;

  // 旧列表中没在新页出现过的交易保留在后（用户已翻的深层页不丢）。
  // 用 txDedupKey 去重：fresh/补齐页已带回的空 id 旧副本被丢，深层页独有的保留。
  merged.addAll(previous.where((tx) => !seen.contains(txDedupKey(tx))));

  // hasGap 时把补齐停下的游标带出，供「加载空缺」按钮从此处继续拉。
  return GapFillResult(merged, hasGap: hasGap, gapCursor: hasGap ? cursor : null);
}

/// [mergeWithGapFill] 的结果：补齐后的列表 + 是否仍有断档未补齐。
class GapFillResult {
  const GapFillResult(this.txs, {this.hasGap = false, this.gapCursor});

  final List<AddressTx> txs;

  /// 拉满补齐上限仍未接上旧列表，中间还有交易没显示（UI 需提示用户）。
  final bool hasGap;

  /// 断档补齐停下的游标（hasGap 时非 null）：「加载空缺」从这里继续拉。
  final String? gapCursor;
}

/// 「加载空缺」：从 [gapCursor] 继续拉一页，把新交易按时间降序并回去重合并进
/// 现有列表（老板 2026-12-19）。断档交易比列表头部旧、比旧列表段新，按 blockTime
/// 排序能落到正确位置；链上交易都有 blockTime，缺失当 0（排最后）。
List<AddressTx> mergeGapPage(List<AddressTx> existing, List<AddressTx> page) {
  final ids = existing.map(txDedupKey).toSet();
  final combined = <AddressTx>[...existing];
  for (final tx in page) {
    if (!ids.add(txDedupKey(tx))) continue; // 去重（空 id 用内容指纹）
    combined.add(tx);
  }
  combined.sort((a, b) => (b.blockTime ?? 0).compareTo(a.blockTime ?? 0));
  return combined;
}

/// 「加载更多」追加一页：接在现有列表后面，按 txid 去重，只收没显示过的新交易。
///
/// 必须去重的原因（两条链都会带回旧交易）：
/// - BTC：`/txs/chain/:txid` 续页会把游标那笔（首页最后一笔）一起带回来；
/// - EVM：某路翻完后游标为 null，下次从首页重取该路，带回首页已显示的交易。
/// 不做跨页去重，同一笔交易会被反复追加（老板 2026-12-17 报的 bug）。
List<AddressTx> mergeLoadMorePage(
  List<AddressTx> existing,
  List<AddressTx> page,
) {
  // 空 txid（TON 偶发缺 transaction_id.hash）不能当去重键，否则同为 '' 的
  // 多笔交易会被误判成重复而丢弃；空 id 一律保留。
  final seen = existing.map((tx) => tx.txid).where((id) => id.isNotEmpty).toSet();
  return [...existing, ...page.where((tx) => tx.txid.isEmpty || seen.add(tx.txid))];
}

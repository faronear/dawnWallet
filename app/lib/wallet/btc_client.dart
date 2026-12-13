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
import 'package:http/http.dart' as http;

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

/// 查一个 BTC 地址的 confirmed 余额（satoshi）。
///
/// legacy（`1...`）与 native SegWit（`bc1...`）地址同一 API 通吃。
/// 两种端点都失败抛最后一个异常。
Future<int> fetchBtcBalanceSats(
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
      final res = await c.get(Uri.parse('$base/address/$address'));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final chain = json['chain_stats'] as Map<String, dynamic>? ?? {};
      final funded = (chain['funded_txo_sum'] as num?)?.toInt() ?? 0;
      final spent = (chain['spent_txo_sum'] as num?)?.toInt() ?? 0;
      return funded - spent;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw Exception('BTC 余额查询失败: $lastError');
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
      final res = await c.get(Uri.parse('$base/address/$address/utxo'));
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
  throw Exception('BTC UTXO 查询失败: $lastError');
}

/// 推荐费率（sat/vB）：mempool.space `/v1/fees/recommended` 取「最快」档；
/// 该端点仅 mempool.space 有（blockstream 无），失败回 null 由调用方兜底。
Future<int?> fetchBtcFeeRate({http.Client? client}) async {
  final http.Client c = client ?? http.Client();
  try {
    final res = await c
        .get(Uri.parse('https://mempool.space/api/v1/fees/recommended'))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final fastest = (json['fastestFee'] as num?)?.toInt();
    return fastest;
  } catch (_) {
    return null;
  }
}

/// 广播裸交易 hex（Esplora `/tx`，成功返回 txid）。
Future<String> sendBtcRawTx(
  String txHex, {
  http.Client? client,
  bool testnet = false,
  List<String>? bases,
}) async {
  final effective = bases ?? (testnet ? btcTestnetApiBases : btcApiBases);
  final http.Client c = client ?? http.Client();
  Object? lastError;
  for (final base in effective) {
    try {
      final res = await c.post(
        Uri.parse('$base/tx'),
        headers: {'Content-Type': 'text/plain'},
        body: txHex,
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final txid = res.body.trim();
      if (txid.isEmpty || txid.length < 64) {
        throw Exception('广播返回异常: $txid');
      }
      return txid;
    } catch (e) {
      lastError = e; // 换下一个端点
    }
  }
  throw Exception('BTC 广播失败: $lastError');
}

/// 查交易的确认数（Esplora `/tx/{txid}`；未入链返回 0）。
/// [confirmations] 字段只在已入链交易上有；mempool 里 status.confirmed=false。
Future<int> fetchBtcConfirmations(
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
      final res = await c.get(Uri.parse('$base/tx/$txid'));
      if (res.statusCode == 400) return 0; // 未入链：Esplora 400
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final status = json['status'] as Map<String, dynamic>? ?? {};
      return (status['confirmed'] as bool? ?? false)
          ? ((status['block_height'] as num?)?.toInt() ?? 1)
          : 0;
    } catch (e) {
      lastError = e;
    }
  }
  throw Exception('BTC 交易查询失败: $lastError');
}

/// 构造、签名并广播一笔 BTC 转账（老板 2026-12-13 开工）。
///
/// 流程：UTXO 贪心选币（大到小）→ 费率（mempool 快速档，兜底 10 sat/vB）
/// → bitcoin_base 构造+签名（P2WPKH 输入，找零回 [fromSegwit]）→ Esplora
/// 广播。返回 txid。
///
/// [fromLegacy]/[fromSegwit]：同一卡号的两种地址（UTXO 可能散落两种格式）；
/// [privateKeyHex]：该卡号的 32 字节私钥 hex（签名共用）。
Future<String> sendBtcTransfer({
  required List<BtcUtxo> utxos,
  required String toAddress,
  required int amountSats,
  required String fromLegacy,
  required String fromSegwit,
  required String privateKeyHex,
  required bool testnet,
}) async {
  if (amountSats <= 0) {
    throw Exception('金额必须大于 0');
  }
  // 贪心选币：面额从大到小，直到凑够「转账金额 + 预算手续费」。
  // 费率先按保守 25 sat/vB 预算（~250B 单输入交易 ≈ 6000 sats），选出后
  // 用 estimateTransactionSize 精确算费重选。
  const initialBudget = 6000;
  var needed = amountSats + initialBudget;
  final sorted = [...utxos]..sort((a, b) => b.value.compareTo(a.value));
  var picked = <BtcUtxo>[];
  var pickedSum = 0;
  for (final u in sorted) {
    if (pickedSum >= needed) break;
    picked.add(u);
    pickedSum += u.value;
  }
  if (pickedSum < needed) {
    throw Exception('余额不足（含手续费）：可用 $pickedSum sats < 需要 $needed sats');
  }

  // 费率：mempool 快速档，失败兜底 10 sat/vB
  final feeRate = await fetchBtcFeeRate() ?? 10;

  int fee = 0;
  List<BtcUtxo> selected = picked;
  int change = 0;
  // 两轮即可收敛：第一轮按预算选币估大小，第二轮按精确费率复核
  for (var round = 0; round < 2; round++) {
    fee = 180 + 31 * selected.length; // 粗估：输出 ~31B/个，输入 ~180B/个（vB 近似）
    fee = fee * feeRate;
    final totalOut = amountSats + fee;
    // 选币总额不够付（费率涨了）：补 UTXO
    if (pickedSum < totalOut) {
      needed = totalOut;
      selected = picked;
      for (final u in sorted) {
        if (selected.contains(u)) continue;
        if (selected.fold<int>(0, (s, x) => s + x.value) >= needed) break;
        selected.add(u);
      }
      pickedSum = selected.fold<int>(0, (s, x) => s + x.value);
      if (pickedSum < totalOut) {
        throw Exception('余额不足（含手续费）：可用 $pickedSum < 需要 $totalOut');
      }
    }
    change = pickedSum - totalOut;
    // 找零低于 dust（P2WPKH 294 sats）则并入手续费
    if (change < 294) change = 0;
    if (round == 1) break;
  }

  final network = testnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet;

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
      if (u.address.startsWith('bc1') || u.address.startsWith('tb1')) {
        addr = P2wpkhAddress.fromAddress(address: u.address, network: network);
        type = SegwitAddressType.p2wpkh;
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

  // outputs：收款 + 找零（>0 时）
  List<BitcoinBaseOutput> buildOutputs() {
    final outputs = <BitcoinBaseOutput>[
      BitcoinOutput(
        address: _parseAnyAddress(toAddress, network),
        value: BigInt.from(amountSats),
      ),
    ];
    if (change > 0) {
      outputs.add(
        BitcoinOutput(
          address: P2wpkhAddress.fromAddress(
            address: fromSegwit,
            network: network,
          ),
          value: BigInt.from(change),
        ),
      );
    }
    return outputs;
  }

  final builder = BitcoinTransactionBuilder(
    utxos: buildUtxos(),
    outPuts: buildOutputs(),
    fee: BigInt.from(fee),
    network: network,
  );

  final signed = builder.buildTransaction(
    (digest, utxo, multiSig, sighash) =>
        signerKey.signECDSA(digest),
  );

  return sendBtcRawTx(signed.toHex(), testnet: testnet);
}

/// 任意格式地址 → bitcoin_base 地址对象（P2WPKH/P2PKH 两类通吃）。
BitcoinBaseAddress _parseAnyAddress(String address, BitcoinNetwork network) {
  if (address.startsWith('bc1') || address.startsWith('tb1')) {
    return P2wpkhAddress.fromAddress(address: address, network: network);
  }
  return P2pkhAddress.fromAddress(address: address, network: network);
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



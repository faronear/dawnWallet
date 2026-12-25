/// WalletConnect dApp 请求（personal_sign / eth_sendTransaction）的归一化模型
/// 与解析纯函数（老板 2026-12-24 M2/M3）。
///
/// 业务层/UI 只消费本文件的结构与风险标记，不直接处理 Reown 的 dynamic params。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'wc_models.dart';

/// 交易风险标记：UI 据此展示分级提示。
enum WcRiskFlag {
  tokenApproval,
  unlimitedApproval,
  setApprovalForAll,
  contractCreation,
  contractCall,
  valueTransfer,
}

/// 常见 ERC-20/721 方法选择器（4 字节 hex，不带 0x）。
const String _selectorApprove = '095ea7b3';
const String _selectorSetApprovalForAll = 'a22cb465';
const String _selectorTransfer = 'a9059cbb';
final BigInt _maxUint256 =
      BigInt.parse('ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff', radix: 16);

/// 严格解析 `0x` 十六进制字节串；非法返回 null。
Uint8List? wcHexToBytes(Object? raw) {
  if (raw is! String) return null;
  var hex = raw.trim();
  if (hex.startsWith('0x') || hex.startsWith('0X')) hex = hex.substring(2);
  if (hex.length.isOdd || RegExp(r'[^0-9a-fA-F]').hasMatch(hex)) return null;
  final bytes = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return Uint8List.fromList(bytes);
}

/// 解析 JSON-RPC QUANTITY（0x hex 或十进制 int/string）。
BigInt? wcParseQuantity(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw >= 0 ? BigInt.from(raw) : null;
  if (raw is! String) return null;
  var text = raw.trim();
  if (text.isEmpty) return null;
  if (text.startsWith('-')) return null;
  if (text.startsWith('+')) text = text.substring(1);
  final isHex = text.startsWith('0x') || text.startsWith('0X');
  final digits = isHex ? text.substring(2) : text;
  if (digits.isEmpty) return null;
  final valid = isHex
      ? RegExp(r'^[0-9a-fA-F]+$').hasMatch(digits)
      : RegExp(r'^[0-9]+$').hasMatch(digits);
  if (!valid) return null;
  return BigInt.parse(digits, radix: isHex ? 16 : 10);
}

/// 从 `personal_sign` 的 params 中提取消息字节（hex，不带 0x）。
/// 兼容 `[messageHex, address]` 与 `[address, messageHex]` 两种顺序，
/// 以及非 hex 纯文本消息（按 UTF-8 编码，MetaMask 同款宽容度）。
String? wcParsePersonalMessageParam(Object? params) {
  if (params is! List || params.isEmpty) return null;
  for (final item in params) {
    if (item is! String) continue;
    final trimmed = item.trim();
    final bare = trimmed.startsWith('0x') || trimmed.startsWith('0X')
        ? trimmed.substring(2)
        : trimmed;
    // 20 字节地址不是消息本身
    if (bare.length == 40 && RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(bare)) {
      continue;
    }
    final bytes = wcHexToBytes(trimmed);
    if (bytes != null) {
      return wcEncodeHex(bytes);
    }
    // 非 hex 明文：按 UTF-8 字节签名
    return wcEncodeHex(utf8.encode(trimmed));
  }
  return null;
}

/// 将消息字节 hex 解码为可显示文本；含不可打印控制字符时返回 null（UI 改显 hex）。
String? wcDecodePersonalMessageText(String messageHex) {
  final bytes = wcHexToBytes('0x$messageHex');
  if (bytes == null || bytes.isEmpty) return null;
  try {
    final text = utf8.decode(bytes);
    // 控制字符（除 \n \r \t）不按文本展示，避免终端转义/混淆
    for (final unit in text.codeUnits) {
      if (unit < 0x20 && unit != 0x0a && unit != 0x0d && unit != 0x09) {
        return null;
      }
    }
    return text;
  } catch (_) {
    return null;
  }
}

String wcEncodeHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// `eth_sendTransaction` 的交易对象（归一化）。
class WcTxInfo {
  const WcTxInfo({
    required this.from,
    required this.to,
    required this.valueWei,
    required this.dataHex,
    this.gasLimit,
    this.gasPriceWei,
    this.maxFeePerGasWei,
    this.maxPriorityFeePerGasWei,
    this.nonce,
    this.chainIdHex,
  });

  final String? from;
  final String? to; // null = 合约创建
  final BigInt valueWei;
  final String dataHex; // 不带 0x，小写

  final BigInt? gasLimit;
  final BigInt? gasPriceWei;
  final BigInt? maxFeePerGasWei;
  final BigInt? maxPriorityFeePerGasWei;
  final BigInt? nonce;
  final String? chainIdHex;

  bool get isContractCreation => to == null;
  bool get isContractCall => dataHex.isNotEmpty;

  /// 方法摘要（供 UI 显示，不猜合约 ABI 细节）。
  String get methodLabel {
    final selector = dataHex.length >= 8 ? dataHex.substring(0, 8) : '';
    switch (selector) {
      case _selectorApprove:
        return 'ERC-20 approve';
      case _selectorSetApprovalForAll:
        return 'setApprovalForAll';
      case _selectorTransfer:
        return 'ERC-20 transfer';
      default:
        return isContractCreation ? 'Contract creation' : 'Contract call';
    }
  }

  Set<WcRiskFlag> get riskFlags {
    final flags = <WcRiskFlag>{};
    if (isContractCreation) flags.add(WcRiskFlag.contractCreation);
    if (valueWei > BigInt.zero) flags.add(WcRiskFlag.valueTransfer);
    final selector = dataHex.length >= 8 ? dataHex.substring(0, 8) : '';
    if (selector == _selectorApprove && dataHex.length >= 136) {
      // 任何额度的 ERC-20 approve 都是链上授权，与连接会话无关，断连不撤销。
      flags.add(WcRiskFlag.tokenApproval);
      final amount = BigInt.tryParse(dataHex.substring(72, 136), radix: 16);
      if (amount == _maxUint256) {
        flags.add(WcRiskFlag.unlimitedApproval);
      }
    } else if (selector == _selectorSetApprovalForAll && dataHex.length >= 136) {
      final enabled = BigInt.tryParse(dataHex.substring(72, 136), radix: 16);
      if (enabled != null && enabled > BigInt.zero) {
        flags.add(WcRiskFlag.setApprovalForAll);
      } else {
        flags.add(WcRiskFlag.contractCall);
      }
    } else if (isContractCall) {
      flags.add(WcRiskFlag.contractCall);
    }
    return flags;
  }

  /// 是否是链上代币/NFT 授权交易（断连 WalletConnect 不会撤销这类授权）。
  bool get isOnChainApproval =>
      riskFlags.contains(WcRiskFlag.tokenApproval) ||
      riskFlags.contains(WcRiskFlag.setApprovalForAll);
}

/// 归一化后的 dApp 请求。
class WcRequestInfo {
  const WcRequestInfo({
    required this.id,
    required this.topic,
    required this.chainId,
    required this.method,
    required this.dappName,
    required this.dappUrl,
    this.verifyState,
    this.messageHex,
    this.tx,
  });

  final int id;
  final String topic;

  /// CAIP-2 链（如 `eip155:1`）。
  final String chainId;
  final String method;
  final String dappName;
  final String dappUrl;
  final String? verifyState;

  /// `personal_sign` 消息字节 hex（不带 0x）。
  final String? messageHex;

  /// `eth_sendTransaction` 交易对象。
  final WcTxInfo? tx;

  WcSupportedChain? get supportedChain => wcChainForCaip2(chainId);
  bool get isPersonalSign => method == 'personal_sign';
  bool get isSendTransaction => method == 'eth_sendTransaction';
}

/// 将 Reown 的 `SessionRequestEvent` 原始参数归一化为 [WcRequestInfo]；
/// 不支持的方法或参数畸形返回 null（由调用方按 JSON-RPC 错误答复）。
WcRequestInfo? parseWcRequest({
  required int id,
  required String topic,
  required String chainId,
  required String method,
  required Object? params,
  required String dappName,
  required String dappUrl,
  String? verifyState,
}) {
  if (wcChainForCaip2(chainId) == null) return null;

  if (method == 'personal_sign') {
    final messageHex = wcParsePersonalMessageParam(params);
    if (messageHex == null) return null;
    return WcRequestInfo(
      id: id,
      topic: topic,
      chainId: chainId,
      method: method,
      dappName: dappName,
      dappUrl: dappUrl,
      verifyState: verifyState,
      messageHex: messageHex,
    );
  }

  if (method == 'eth_sendTransaction') {
    if (params is! List || params.isEmpty || params.first is! Map) return null;
    final raw = Map<String, dynamic>.from(params.first as Map);
    final toRaw = raw['to'];
    String? to;
    if (toRaw != null) {
      if (toRaw is! String ||
          !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(toRaw.trim())) {
        return null;
      }
      to = toRaw.trim();
    }
    final valueWei = wcParseQuantity(raw['value']) ?? BigInt.zero;
    final dataBytes = wcHexToBytes(raw['data'] ?? raw['input']);
    final fromRaw = raw['from'];
    final chainIdRaw = raw['chainId'];
    return WcRequestInfo(
      id: id,
      topic: topic,
      chainId: chainId,
      method: method,
      dappName: dappName,
      dappUrl: dappUrl,
      verifyState: verifyState,
      tx: WcTxInfo(
        from: fromRaw is String ? fromRaw.trim() : null,
        to: to,
        valueWei: valueWei,
        dataHex: dataBytes == null ? '' : wcEncodeHex(dataBytes).toLowerCase(),
        gasLimit: wcParseQuantity(raw['gas'] ?? raw['gasLimit']),
        gasPriceWei: wcParseQuantity(raw['gasPrice']),
        maxFeePerGasWei: wcParseQuantity(raw['maxFeePerGas']),
        maxPriorityFeePerGasWei: wcParseQuantity(raw['maxPriorityFeePerGas']),
        nonce: wcParseQuantity(raw['nonce']),
        chainIdHex: chainIdRaw is String ? chainIdRaw : null,
      ),
    );
  }

  return null;
}

/// 以最小精度误差把 wei 格式化为原生币数量（最多 6 位小数，去尾零）。
String wcFormatWei(BigInt wei, {int decimals = 18}) {
  if (wei <= BigInt.zero) return '0';
  final factor = BigInt.from(10).pow(decimals);
  final whole = wei ~/ factor;
  final frac = (wei % factor).toString().padLeft(decimals, '0');
  final trimmed = frac.substring(0, decimals > 6 ? 6 : decimals)
      .replaceFirst(RegExp(r'0+$'), '');
  return trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
}

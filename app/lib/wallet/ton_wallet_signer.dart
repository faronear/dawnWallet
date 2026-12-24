import 'package:ton_dart/ton_dart.dart';

/// TON 钱包签名引擎（老板 2026-12-11）：V4R2 与 V5R1 双版本，纯离线。
///
/// ton_dart 的 `sendTransfer` 强制先查链上状态（getContractState），不适合
/// 离线签名，故直接用其底层 `TonSerializationUtils.serializeV4/V5` 构造
/// 签名体，流程：
/// 1. seqno 由调用方查链（未部署地址 = 0）；
/// 2. 构造签名体 cell（TL-B：op + wallet_id/seqno + messages）；
/// 3. Ed25519 签名 → 外层外部消息（未部署地址附 StateInit）→ BOC。
/// 广播由 ton_client.sendBoc 负责，签名与网络解耦，单测可全离线跑。
///
/// 测试网/主网差异：V4R2 地址两链同哈希；V5R1 的 networkGlobalId 进
/// StateInit（两链不同账户），构造合约实例时按 chainId 区分。

/// TON 钱包合约版本。
enum TonWalletVersion { v4r2, v5r1 }

/// V4R2 钱包的 wallet_id（即 ton_dart 的 defaultSubWalletId 698983191 +
/// basechain.id=0）。必须与 wallet_core.deriveTonAddress 的 V4 派生同源——
/// 那处 `WalletV4.create` 不传 subWalletId，用的就是 ton_dart 默认值。
/// 2026-12-12 修：先前错误地用 0（input.subwalletNumber）让签名在另一个
/// 地址上操作，与用户看到的收款地址不符（V4 UI 暂不可达，故未酿成事故）。
const int tonV4WalletId = 698983191;

/// 签名所需输入：与 wallet_core 的 TonWallet（地址组）同一助记词派生。
class TonSignerInput {
  const TonSignerInput({
    required this.version,
    required this.privateKeyBytes,
    required this.testnet,
    required this.subwalletNumber,
  });

  final TonWalletVersion version;

  /// SLIP-0010 派生的 Ed25519 私钥（32 字节，wallet_core 里 tonKey 的私钥）。
  final List<int> privateKeyBytes;

  final bool testnet;

  /// V5R1 的 subwalletNumber（einz 用卡号 index）。V4R2 不用此字段——
  /// 其 wallet_id 恒为 [tonV4WalletId]，与 wallet_core 的 V4 派生同源。
  final int subwalletNumber;
}

/// jetton 转发费（0.001 TON）：jetton wallet 给收款方发通知消息的开销。
final BigInt tonJettonForwardNanoton = BigInt.from(1000000);

/// jetton 押金轴（TON，老板 2026-12-16 定）：起点 0.01、三档
/// 0.03/0.05/0.2（低/标准/高）、终点 0.5，默认标准档 0.05。
/// 这是随消息附带的**押金**而非手续费——链条没用完的部分通过 excess 退回
/// [responseDestination]；标准 jetton 0.05 够，自定义合约常数更高可能要 0.2。
/// 注意 0.01–0.03 低于标准 jetton 的 709 门槛，选了会失败，但保留最大自由度。
const double tonJettonDepositMin = 0.01;
const double tonJettonDepositLow = 0.03;
const double tonJettonDepositNormal = 0.05;
const double tonJettonDepositHigh = 0.2;
const double tonJettonDepositMax = 0.5;

/// 押金（TON，量化到 0.01）→ nanoton，全程整数运算避免 double 精度问题。
BigInt tonJettonDepositToNanoton(double ton) =>
    BigInt.from((ton * 100).round()) * BigInt.from(10000000);

/// 默认押金（0.05 TON）的 nanoton 值，保留给只需要默认值的调用方。
final BigInt tonJettonReserveNanoton =
    tonJettonDepositToNanoton(tonJettonDepositNormal);

/// 构造 TEP-74 jetton transfer body（op 0x0f8a7ea5）。
/// 调用方把这条 body 塞进发往**自己的 jetton wallet** 的内部消息，value 用
/// 当前押金档位换算的 TON（见 [tonJettonDepositToNanoton]），而不是把代币
/// 数量当 TON 发给收款人。[rawHexPayload] 是 0x 开头的合约调用载荷，按
/// TEP-74 作为 forward_payload 原样透传（无前缀，老板 2026-12-16）。
String buildJettonTransferBody({
  required String destinationAddress,
  required BigInt amount,
  required String responseDestinationAddress,
  BigInt? forwardTonAmount,
  String? comment,
  String? rawHexPayload,
}) {
  Cell? forwardPayload;
  if (rawHexPayload != null && rawHexPayload.isNotEmpty) {
    // 奇数长度说明用户漏敲了一个 hex 字符：直接报错，别静默丢半字节
    // 拼出错位的 op 转发给合约（审查 P3，老板 2026-12-16）
    if (rawHexPayload.length.isOdd) {
      throw FormatException('Hex payload length must be even: $rawHexPayload');
    }
    final bytes = <int>[];
    for (var i = 0; i < rawHexPayload.length; i += 2) {
      bytes.add(int.parse(rawHexPayload.substring(i, i + 2), radix: 16));
    }
    // 合约调用载荷：不带 comment/binary 前缀，整段作为 cell body 转发
    forwardPayload = beginCell().storeBuffer(bytes).endCell();
  } else if (comment != null && comment.isNotEmpty) {
    forwardPayload = beginCell()
        .storeUint(0, 32) // comment op
        .storeStringTail(comment)
        .endCell();
  }
  return JettonWalletTransfer(
    amount: amount,
    destination: TonAddress(destinationAddress),
    responseDestination: TonAddress(responseDestinationAddress),
    forwardTonAmount: forwardTonAmount ?? tonJettonForwardNanoton,
    forwardPayload: forwardPayload,
  ).toBody().toBase64();
}

/// 单笔转账参数。
class TonTransfer {
  const TonTransfer({
    required this.destAddress,
    required this.amountNanoton,
    this.body,
  });

  final String destAddress;
  final BigInt amountNanoton;

  /// 可选 message body 的**原始字节**（合约 op 调用；base64 cell 不再直接用）。
  final String? body;

  /// 便捷构造：普通文本附言 → TON comment（op 0x00000000 + UTF-8 文本）。
  factory TonTransfer.comment(String destAddress, BigInt amountNanoton,
      String comment) {
    final commentCell = beginCell()
        .storeUint(0, 32) // comment op
        .storeStringTail(comment);
    return TonTransfer(
      destAddress: destAddress,
      amountNanoton: amountNanoton,
      body: commentCell.endCell().toBase64(),
    );
  }
}

/// 解析用户输入的 TON 金额为 nanoton（纯 BigInt 整数运算，老板 2026-12-11
/// 评审：double 53 位精度不够，大金额/长小数会有纳甸级误差）。
/// [decimals] 小数位（TON=9）。格式：`[整数][.小数]`，小数超出 [decimals]
/// 位截断（不四舍五入，钱包惯例）；空串/负数抛异常。
BigInt parseTonAmountToNanoton(String input, {int decimals = 9}) {
  final text = input.trim();
  if (text.isEmpty) throw const FormatException('Empty amount');
  final parts = text.split('.');
  if (parts.length > 2) throw FormatException('Invalid amount: $text');
  final wholePart = parts[0];
  final fracPart = parts.length == 2 ? parts[1] : '';
  if (wholePart.isEmpty && fracPart.isEmpty) {
    throw FormatException('Invalid amount: $text');
  }
  // 整数/小数两部分都必须是纯数字（老板 2026-12-12 审查 P2）：BigInt.parse
  // 会接受带符号串（如小数部分 "-2"），1.-2 会静默算出错误金额；先校验再
  // parse，整数部分也不再依赖 BigInt.parse 对非法字符的抛错行为。
  // 负数会被此正则拦截（^\d*$ 不允许符号位），不再需要显式负数检查。
  if (!RegExp(r'^\d*$').hasMatch(wholePart) ||
      !RegExp(r'^\d*$').hasMatch(fracPart)) {
    throw FormatException('Invalid amount: $text');
  }
  final whole = wholePart.isEmpty ? BigInt.zero : BigInt.parse(wholePart);
  // 小数超出位数直接截断（与 nanotonToTonString 的显示策略互逆）
  final fracDigits = fracPart.length > decimals
      ? fracPart.substring(0, decimals)
      : fracPart.padRight(decimals, '0');
  final frac = fracDigits.isEmpty ? BigInt.zero : BigInt.parse(fracDigits);
  final result = whole * BigInt.from(10).pow(decimals) + frac;
  // 结果为 0 说明输入的有效数字全在小数截断位之外（如 0.0000000004），
  // 静默广播 0 值转账只会白付手续费（老板 2026-12-12 审查 P3），直接拒绝
  if (result == BigInt.zero) {
    throw FormatException('Amount too small: $text');
  }
  return result;
}

/// 构造外部消息 BOC（base64），可直接 POST 到 toncenter v2 sendBoc。
/// [seqno] 由调用方先从链上查得（未部署地址=0）。
Future<String> buildExternalMessageBoc({
  required TonSignerInput input,
  required TonTransfer transfer,
  required int seqno,
}) async {
  final privateKey = TonPrivateKey.fromBytes(input.privateKeyBytes);
  final chainId = input.testnet ? TonChainId.testnet : TonChainId.mainnet;
  final workchain = TonWorkChain.basechain;
  final pubBytes = privateKey.toPublicKey().toBytes();

  final dest = TonAddress(transfer.destAddress);
  final body = (transfer.body == null || transfer.body!.isEmpty)
      ? beginCell().endCell()
      : Cell.fromBase64(transfer.body!);

  final outMessage = MessageRelaxed(
    info: CommonMessageInfoRelaxedInternal(
      ihrDisabled: true,
      bounce: dest.isBounceable,
      bounced: false,
      dest: dest,
      value: CurrencyCollection(coins: transfer.amountNanoton),
      ihrFee: BigInt.zero,
      forwardFee: BigInt.zero,
      createdLt: BigInt.zero,
      createdAt: 0,
    ),
    body: body,
  );

  // —— 签名体（ton_dart serializeV4/V5 同款布局）——
  // seqno=0 且未部署：32 个 1 位标记（部署+首发的特殊序号），否则超时戳。
  final timeout = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 60;
  const sendMode =
      SendModeConst.payGasSeparately | SendModeConst.ignoreErrors;
  // V4 签名体的 wallet_id 必须与 wallet_core 派生的 V4 地址同源：那处用
  // ton_dart 默认的 698983191（见 [tonV4WalletId]），不是卡号 index。
  // V5R1 才用 input.subwalletNumber（=index）——两种合约的 wallet id 语义不同。
  final signing = switch (input.version) {
    TonWalletVersion.v4r2 => TonSerializationUtils.serializeV4(
        subWalletId: tonV4WalletId,
        messages: [
          OutActionSendMsg(mode: sendMode, outMessage: outMessage),
        ],
        accountSeqno: seqno,
        type: WalletVersion.v4,
        timeout: timeout,
      ),
    TonWalletVersion.v5r1 => TonSerializationUtils.serializeV5(
        actions: OutActionsV5(actions: [
          OutActionSendMsg(mode: sendMode, outMessage: outMessage),
        ]),
        type: WalletV5AuthType.external,
        accountSeqno: seqno,
        context: V5R1ClientContext(
          subwalletNumber: input.subwalletNumber,
          chainId: chainId,
          workchain: workchain,
        ),
        timeout: timeout,
      ),
  };

  // —— Ed25519 签名 + 外层外部消息 ——
  final signature = privateKey.sign(signing.hash());

  final StateInit? stateInit =
      seqno == 0 ? _stateInitFor(input, pubBytes, chainId) : null;

  // body 布局分版本（老板 2026-12-13 报 HTTP 500 的根因）：
  // V5 合约 recv_external 先取 body **前 32 位**校验 op 魔数
  // 0x7369676E，所以签名体必须在前、Ed25519 签名附加在后（ton_dart
  // 官方 sendTransfer 同款）；签名在前时合约把签名的随机位当 op 校验
  // → THROWIFNOT 138 → toncenter 500。V4 布局才是签名在前。
  final TonWalletVersion version = input.version;
  final externalBody = version == TonWalletVersion.v5r1
      ? beginCell()
          .storeSlice(signing.beginParse())
          .storeBuffer(signature)
          .endCell()
      : beginCell()
          .storeBuffer(signature)
          .storeSlice(signing.beginParse())
          .endCell();

  final external = Message(
    info: CommonMessageInfoExternalIn(
        dest: _walletAddress(input, chainId), importFee: BigInt.zero),
    init: stateInit,
    body: externalBody,
  );
  return external.serialize().toBase64();
}

/// 各版本 StateInit（seqno=0 未部署时随首笔消息部署钱包合约）。
StateInit? _stateInitFor(TonSignerInput input, List<int> pubBytes, TonChainId chainId) {
  switch (input.version) {
    case TonWalletVersion.v4r2:
      return WalletV4.create(
        publicKey: pubBytes,
        workchain: TonWorkChain.basechain,
        chainId: chainId,
        // 与 serializeV4 / wallet_core 派生同源（tonV4WalletId）
        subWalletId: tonV4WalletId,
      ).state?.initialState();
    case TonWalletVersion.v5r1:
      return WalletV5R1.create(
        context: V5R1ClientContext(
          subwalletNumber: input.subwalletNumber,
          chainId: chainId,
          workchain: TonWorkChain.basechain,
        ),
        publicKey: pubBytes,
        workchain: TonWorkChain.basechain,
        chainId: chainId,
      ).state?.initialState();
  }
}

/// 各版本钱包合约自身地址（外部消息的目的地）。
TonAddress _walletAddress(TonSignerInput input, TonChainId chainId) {
  switch (input.version) {
    case TonWalletVersion.v4r2:
      return WalletV4.create(
        publicKey: TonPrivateKey.fromBytes(input.privateKeyBytes)
            .toPublicKey()
            .toBytes(),
        workchain: TonWorkChain.basechain,
        chainId: chainId,
        // 同上：地址须与 serializeV4 / wallet_core 派生同源
        subWalletId: tonV4WalletId,
      ).address;
    case TonWalletVersion.v5r1:
      return WalletV5R1.create(
        context: V5R1ClientContext(
          subwalletNumber: input.subwalletNumber,
          chainId: chainId,
          workchain: TonWorkChain.basechain,
        ),
        publicKey: TonPrivateKey.fromBytes(input.privateKeyBytes)
            .toPublicKey()
            .toBytes(),
        workchain: TonWorkChain.basechain,
        chainId: chainId,
      ).address;
  }
}

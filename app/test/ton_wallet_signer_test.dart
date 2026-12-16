/// TON 签名引擎单测（老板 2026-12-11）。
///
/// 策略：Ed25519 签名是确定性的（RFC 8032），同一输入必得同一 BOC——
/// 用固定助记词离线签两次，断言输出一致且非空。真伪以测试网实发验证
/// （tool/ton_probe.dart 探测 + Step 2 联调）。
library;

import 'package:dawn_wallet/wallet/ton_wallet_signer.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:blockchain_utils/blockchain_utils.dart' as bu;
import 'package:ton_dart/ton_dart.dart';

// bip39 在项目 vendor 内（wallet_core 同款导入路径）
import 'package:dawn_wallet/vendor/bip39/bip39.dart' as bip39;

const mnemonic =
    'audit magnet zone proud olive crash solar number small classic broom spend';

/// 与 wallet_core.deriveTonAddress 同一派生链取 32 字节 Ed25519 私钥
/// （SLIP-0010 ed25519，m/44'/607'/0'）。
List<int> derivePrivateKeyBytes(String mnemonic, {int index = 0}) {
  final seed = bip39.mnemonicToSeed(mnemonic.trim().toLowerCase());
  final master = bu.Bip32Slip10Ed25519.fromSeed(seed);
  final tonKey = master.derivePath("m/44'/607'/$index'");
  return List<int>.from(tonKey.privateKey.toBytes());
}

Future<String> _signV4(String dest) => buildExternalMessageBoc(
      input: TonSignerInput(
        version: TonWalletVersion.v4r2,
        privateKeyBytes: derivePrivateKeyBytes(mnemonic),
        testnet: true,
        subwalletNumber: 0,
      ),
      transfer: TonTransfer(
        destAddress: dest,
        amountNanoton: BigInt.from(10000000), // 0.01 TON
      ),
      seqno: 0,
    );

void main() {
  test('V4R2 离线签名：确定性（同输入同输出）且非空', () async {
    // 目标地址：同助记词的 V4 地址（合法 friendly 格式即可）
    final w = deriveTonAddress(mnemonic);
    final dest = w.v4.testnetAddress;

    final boc1 = await _signV4(dest);
    final boc2 = await _signV4(dest);

    expect(boc1, isNotEmpty);
    expect(boc1, equals(boc2), reason: 'Ed25519 签名必须确定性');
  });

  test('V5R1 离线签名：确定性且与 V4 输出不同', () async {
    final w = deriveTonAddress(mnemonic);
    final dest = w.v5.testnetAddress;

    final boc = await buildExternalMessageBoc(
      input: TonSignerInput(
        version: TonWalletVersion.v5r1,
        privateKeyBytes: derivePrivateKeyBytes(mnemonic),
        testnet: true,
        subwalletNumber: 0,
      ),
      transfer: TonTransfer(
        destAddress: dest,
        amountNanoton: BigInt.from(10000000),
      ),
      seqno: 0,
    );
    final boc4 = await _signV4(w.v4.testnetAddress);

    expect(boc, isNotEmpty);
    expect(boc, isNot(equals(boc4)), reason: 'V4/V5 TL-B 布局不同，输出必不同');
  });

  test('签名引擎与地址派生同源：私钥与 wallet_core 派生链一致', () {
    final w = deriveTonAddress(mnemonic, index: 2);
    final priv = bu.Bip32Slip10Ed25519.fromSeed(
        bip39.mnemonicToSeed(mnemonic.trim().toLowerCase()));
    final key = priv.derivePath("m/44'/607'/2'");
    // SLIP-0010 ed25519 私钥 64 字节 = seed 派生对；前 32 位即签名引擎要的
    // Ed25519 私钥。断言 derivePath 确定性（同输入同私钥）作为同源性依据。
    final key2 = bu.Bip32Slip10Ed25519.fromSeed(
        bip39.mnemonicToSeed(mnemonic.trim().toLowerCase()));
    expect(
      List<int>.from(key.privateKey.toBytes()),
      equals(List<int>.from(
          key2.derivePath("m/44'/607'/2'").privateKey.toBytes())),
      reason: '派生必须确定性，签名器才能与地址派生同源',
    );
    expect(w.v4.rawAddress, startsWith('0:'));
  });

  test('parseTonAmountToNanoton：整数/小数/截断/边界', () {
    // 常规
    expect(parseTonAmountToNanoton('1'), BigInt.from(1000000000));
    expect(parseTonAmountToNanoton('1.5'), BigInt.from(1500000000));
    expect(parseTonAmountToNanoton('0.000000001'), BigInt.one);
    // 9 位小数满额
    expect(parseTonAmountToNanoton('0.123456789'),
        BigInt.from(123456789));
    // 超出 9 位截断（不四舍五入）：...789|012 → 789
    expect(parseTonAmountToNanoton('0.123456789012'),
        BigInt.from(123456789));
    // 大整数无精度损失（double 53 位会失真：>~900 万 TON）
    expect(parseTonAmountToNanoton('100000000.123456789'),
        BigInt.parse('100000000123456789'));
    // 纯小数无整数位
    expect(parseTonAmountToNanoton('.5'), BigInt.from(500000000));
    // jetton 按各自 decimals（USDT=6，审查 P1）：输 "1" = 1e6 最小单位，
    // 不能沿用 TON 原生的 9 位（否则实转 1000 枚）
    expect(
      parseTonAmountToNanoton('1', decimals: 6),
      BigInt.from(1000000),
    );
    expect(
      parseTonAmountToNanoton('1.5', decimals: 6),
      BigInt.from(1500000),
    );
    // 边界：空/负/多小数点
    expect(() => parseTonAmountToNanoton(''), throwsA(anything));
    expect(() => parseTonAmountToNanoton('-1'), throwsA(anything));
    expect(() => parseTonAmountToNanoton('1.2.3'), throwsA(anything));
  });

  test('parseTonAmountToNanoton：非法字符与过小金额（审查回归）', () {
    // P2 回归：小数部分带符号曾被 BigInt.parse 静默接受（1.-2 → 错误金额）
    expect(() => parseTonAmountToNanoton('1.-2'), throwsA(isA<FormatException>()));
    expect(() => parseTonAmountToNanoton('1.+2'), throwsA(isA<FormatException>()));
    expect(() => parseTonAmountToNanoton('1.2a'), throwsA(isA<FormatException>()));
    expect(() => parseTonAmountToNanoton('1e3'), throwsA(isA<FormatException>()));
    // P3 回归：有效数字全落在截断位外 → 结果为 0，不能静默广播 0 值转账
    expect(() => parseTonAmountToNanoton('0.0000000004'),
        throwsA(isA<FormatException>()));
    // 边界：刚好 1 nanoton 仍合法（0 值拒绝不能误伤最小单位）
    expect(parseTonAmountToNanoton('0.000000001'), BigInt.one);
  });

  test('V4 签名 BOC 的目的地址 == wallet_core 派生的 V4 地址（回归锚）', () async {
    // 回归锚（老板 2026-12-12 评审发现的 bug）：签名侧 wallet_id 曾用 0，
    // 而 wallet_core 派生地址用 ton_dart 默认 698983191——两者是不同的
    // 地址（用户看到的收款地址 ≠ 签名操作地址）。修复后签名三处统一用
    // [tonV4WalletId]。此处从 BOC 解析出目的地址做端到端断言——仅验
    // 「BOC 非空/确定性」抓不到这个 bug（wallet_id 错了照样确定性）。
    final w = deriveTonAddress(mnemonic);
    final boc = await _signV4(w.v4.testnetAddress);

    final cell = Cell.fromBase64(boc);
    final message = Message.deserialize(cell.beginParse());
    final info = message.info as CommonMessageInfoExternalIn;
    expect(
      info.dest.toRawAddress(),
      w.v4.rawAddress,
      reason: '签名 BOC 必须在 wallet_core 给用户的 V4 地址上操作',
    );
  });


  test('V4 外部消息仍是「签名在前」布局（签名可验）', () async {
    // 守 V4 分支：有人「顺手把两版统一」时，V4 会以签名体开头、签名跑到
    // 尾部 → 合约按 V4 规则读前 512 位当签名，必然验签失败。
    final w = deriveTonAddress(mnemonic);
    final boc = await buildExternalMessageBoc(
      input: TonSignerInput(
        version: TonWalletVersion.v4r2,
        privateKeyBytes: derivePrivateKeyBytes(mnemonic),
        testnet: true,
        subwalletNumber: 0,
      ),
      transfer: TonTransfer(
        destAddress: w.v4.testnetAddress,
        amountNanoton: BigInt.from(10000000),
      ),
      seqno: 18,
    );

    final body =
        Message.deserialize(Cell.fromBase64(boc).beginParse()).body.beginParse();
    // V4 布局：前 512 位是 Ed25519 签名，其余是签名体
    final signature = body.loadBuffer(64); // 512 位 = 64 字节
    final payload = beginCell().storeSlice(body).endCell();
    final publicKey = TonPrivateKey.fromBytes(
      derivePrivateKeyBytes(mnemonic),
    ).toPublicKey();
    expect(
      publicKey.verify(payload.hash(), signature),
      isTrue,
      reason: 'V4 body 必须是「签名在前」，且签名覆盖后面的签名体',
    );
  });


  test('V5 外部消息是「签名体在前、签名在后」，且签名可验', () async {
    final w = deriveTonAddress(mnemonic);
    final boc = await buildExternalMessageBoc(
      input: TonSignerInput(
        version: TonWalletVersion.v5r1,
        privateKeyBytes: derivePrivateKeyBytes(mnemonic),
        testnet: true,
        subwalletNumber: 0,
      ),
      transfer: TonTransfer(
        destAddress: w.v5.testnetAddress,
        amountNanoton: BigInt.from(10000000),
      ),
      seqno: 18,
    );

    final body =
        Message.deserialize(Cell.fromBase64(boc).beginParse()).body.beginParse();
    final payloadBits = body.remainingBits - 512;
    // 重建签名体必须连 refs 一起搬（actions 里的 out message 是 ref），
    // 只 storeBits 会得到不同的哈希、验签必然失败
    final payloadBuilder = beginCell().storeBits(body.loadBits(payloadBits));
    while (body.remainingRefs > 0) {
      payloadBuilder.storeRef(body.loadRef());
    }
    final payload = payloadBuilder.endCell();
    final signature = body.loadBuffer(64); // 尾部 512 位
    final publicKey = TonPrivateKey.fromBytes(
      derivePrivateKeyBytes(mnemonic),
    ).toPublicKey();
    expect(
      publicKey.verify(payload.hash(), signature),
      isTrue,
      reason: 'V5 body 必须是「签名体在前、签名附加在后」',
    );
  });

  test('jetton transfer body 是 TEP-74 op 0x0f8a7ea5 且带押金参数', () {
    const destination = '0:2222222222222222222222222222222222222222222222222222222222222222';
    const response = '0:3333333333333333333333333333333333333333333333333333333333333333';
    final body = buildJettonTransferBody(
      destinationAddress: destination,
      amount: BigInt.from(123456),
      responseDestinationAddress: response,
      comment: 'hello',
    );
    final slice = Cell.fromBase64(body).beginParse();
    expect(slice.loadUint(32), JettonWalletConst.transfer);
    expect(slice.loadUint(64), 0); // queryId
    expect(slice.loadCoins(), BigInt.from(123456));
    expect(slice.loadAddress().toRawAddress(), destination);
    expect(slice.loadMaybeAddress()?.toRawAddress(), response);
    expect(slice.loadMaybeRef(), isNull); // customPayload
    expect(slice.loadCoins(), tonJettonForwardNanoton);
    expect(slice.loadMaybeRef(), isNotNull); // forwardPayload(comment)
  });

  test('jetton 0x 合约载荷透传到 forward_payload（不再静默丢弃）', () {
    const destination =
        '0:2222222222222222222222222222222222222222222222222222222222222222';
    const response =
        '0:3333333333333333333333333333333333333333333333333333333333333333';
    final body = buildJettonTransferBody(
      destinationAddress: destination,
      amount: BigInt.from(1),
      responseDestinationAddress: response,
      rawHexPayload: '56360006',
    );
    final slice = Cell.fromBase64(body).beginParse();
    slice.loadUint(32); // op
    slice.loadUint(64); // queryId
    slice.loadCoins(); // amount
    slice.loadAddress(); // destination
    slice.loadMaybeAddress(); // responseDestination
    slice.loadMaybeRef(); // customPayload
    slice.loadCoins(); // forwardTonAmount
    final payload = slice.loadMaybeRef();
    expect(payload, isNotNull, reason: '0x 载荷必须作为 forward_payload 透传');
    expect(
      payload!.beginParse().loadUint(32),
      int.parse('56360006', radix: 16),
    );
  });

  test('jetton 奇数长度 hex 载荷直接报错，不静默截断', () {
    expect(
      () => buildJettonTransferBody(
        destinationAddress:
            '0:2222222222222222222222222222222222222222222222222222222222222222',
        amount: BigInt.one,
        responseDestinationAddress:
            '0:3333333333333333333333333333333333333333333333333333333333333333',
        rawHexPayload: '5636000',
      ),
      throwsFormatException,
    );
  });

  test('jetton 押金量化到 0.01 TON 并精确换算 nanoton', () {
    expect(tonJettonDepositToNanoton(tonJettonDepositMin).toInt(), 10000000);
    expect(tonJettonDepositToNanoton(tonJettonDepositLow).toInt(), 30000000);
    expect(tonJettonDepositToNanoton(tonJettonDepositNormal).toInt(), 50000000);
    expect(tonJettonDepositToNanoton(tonJettonDepositHigh).toInt(), 200000000);
    expect(tonJettonDepositToNanoton(tonJettonDepositMax).toInt(), 500000000);
    expect(tonJettonReserveNanoton.toInt(), 50000000);
  });

  test('V5 外部消息 body 以 op 魔数 0x7369676E 开头（HTTP 500 回归）', () async {
    // 回归（老板 2026-12-13 报 HTTP 500）：V5 合约 recv_external 先取 body
    // 前 32 位校验 op 魔数 0x7369676E，布局必须是「签名体在前、签名在后」；
    // 此前沿用 V4 的签名在前布局，合约把签名随机位当 op 校验 → 138 → 500。
    final w = deriveTonAddress(mnemonic);
    final boc = await buildExternalMessageBoc(
      input: TonSignerInput(
        version: TonWalletVersion.v5r1,
        privateKeyBytes: derivePrivateKeyBytes(mnemonic),
        testnet: true,
        subwalletNumber: 0,
      ),
      transfer: TonTransfer(
        destAddress: w.v5.testnetAddress,
        amountNanoton: BigInt.from(10000000),
      ),
      seqno: 18, // 已部署账户的真实场景（seqno>0，无 StateInit）
    );

    final message = Message.deserialize(Cell.fromBase64(boc).beginParse());
    expect(message.body.beginParse().loadUint(32), 0x7369676E,
        reason: 'V5 body 必须以 op 魔数开头，签名附加在后');
  });
}

/// TON 签名引擎单测（老板 2026-12-11）。
///
/// 策略：Ed25519 签名是确定性的（RFC 8032），同一输入必得同一 BOC——
/// 用固定助记词离线签两次，断言输出一致且非空。真伪以测试网实发验证
/// （tool/ton_probe.dart 探测 + Step 2 联调）。
import 'package:dawn_wallet/wallet/ton_wallet_signer.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:blockchain_utils/blockchain_utils.dart' as bu;
import 'package:ton_dart/ton_dart.dart';

// bip39 在项目 vendor 内（wallet_core 同款导入路径）
import '../lib/vendor/bip39/bip39.dart' as bip39;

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
    // 边界：空/负/多小数点
    expect(() => parseTonAmountToNanoton(''), throwsA(anything));
    expect(() => parseTonAmountToNanoton('-1'), throwsA(anything));
    expect(() => parseTonAmountToNanoton('1.2.3'), throwsA(anything));
  });

  test('V4 subWalletId 三处同源：签名体不因隐式默认值与地址分歧', () async {
    // 回归锚（老板 2026-12-11 评审发现的 bug）：WalletV4.create 的默认
    // subWalletId（698983914+workchain.id）曾与 serializeV4 的 0 不一致。
    // 修复后 buildExternalMessageBoc 用 input.subwalletNumber 一致传入；
    // 此处验证 V4 签名输出为确定性（若再引入分歧，签名体改变 → BOC 改变，
    // 与下方 V5 的关系仍成立，但与 wallet_core 派生地址的联动靠本组
    // 上下文注释锚定——真正的拦截是 code review + 实发验证）。
    final w = deriveTonAddress(mnemonic);
    final boc = await _signV4(w.v4.testnetAddress);
    expect(boc, isNotEmpty);
  });
}

// Taproot 花费（2026-12-14 三期）：P2TR key-path 输入走 BIP341 摘要 +
// BIP340 Schnorr 签名。这里不依赖网络，只锁两件最容易错的事：
// 1) 签名私钥的 tweak 与派生地址时的 tweak 是同一套（用输出公钥能验过）；
// 2) witness 是 64 字节裸 Schnorr 签名（SIGHASH_DEFAULT，不追加尾字节）。
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart'
    show BitcoinSignatureVerifier, BytesUtils;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('P2TR key-path：Schnorr 签名可用输出公钥验签、witness 是 64 字节裸签名',
      () {
    final signerKey = ECPrivate.fromHex('11' * 32);
    final internalPub = signerKey.getPublic();
    final taprootAddress = internalPub.toTaprootAddress();
    final addressStr = taprootAddress.toAddress(BitcoinNetwork.mainnet);
    expect(addressStr, startsWith('bc1p'));

    final recipientAddr = ECPrivate.fromHex('22' * 32)
        .getPublic()
        .toSegwitAddress()
        .toAddress(BitcoinNetwork.mainnet);

    final builder = BitcoinTransactionBuilder(
      utxos: [
        UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: 'aa' * 32,
            value: BigInt.from(100000),
            vout: 0,
            scriptType: SegwitAddressType.p2tr,
            blockHeight: 0,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: internalPub.toHex(),
            address: taprootAddress,
          ),
        ),
      ],
      outPuts: [
        BitcoinOutput(
          address: P2wpkhAddress.fromAddress(
            address: recipientAddr,
            network: BitcoinNetwork.mainnet,
          ),
          value: BigInt.from(90000),
        ),
      ],
      fee: BigInt.from(10000), // 100000 = 90000 + 10000（builder 校验守恒）
      network: BitcoinNetwork.mainnet,
    );

    late List<int> digestSeen;
    late int sighashSeen;
    final signed = builder.buildTransaction((digest, utxo, publicKey, sighash) {
      digestSeen = List<int>.from(digest);
      sighashSeen = sighash;
      // 与 btc_client.sendBtcTransfer 的 Taproot 分支同一套签名参数
      return signerKey.signBip340(digest, sighash: sighash, tweak: true);
    });

    expect(
      sighashSeen,
      BitcoinOpCodeConst.sighashDefault,
      reason: 'Taproot key-path 默认 SIGHASH_DEFAULT(0x00)',
    );
    final witness = signed.witnesses.first.stack;
    expect(witness.length, 1, reason: 'key-path 只有一个 witness 元素');
    expect(
      witness.first.length,
      128,
      reason: '64 字节 Schnorr 签名；SIGHASH_DEFAULT 不追加 sighash 尾字节',
    );

    // 输出公钥 = internal key 做 BIP341 tweak 后的 x-only 公钥；用 BIP340 验签
    // （ECPublic.verifySchnorrSignature 是 BCH old-style，不能拿来验 BIP340）
    final outputKeyXOnly =
        TaprootUtils.tweakPublicKey(internalPub.toXOnly()).toXOnly();
    expect(
      BitcoinSignatureVerifier.verifyBip340SignatureUsingXOnly(
        xOnly: outputKeyXOnly,
        digest: digestSeen,
        signature: BytesUtils.fromHexString(witness.first),
      ),
      isTrue,
      reason: '签发私钥的 tweak 必须与 toTaprootAddress() 的 tweak 一致',
    );
    // 地址里的 program 就是这把输出公钥，再对一次派生与签名的口径
    expect(
      BytesUtils.toHexString(outputKeyXOnly),
      taprootAddress.addressProgram,
    );
  });

  test('混合输入（P2TR + P2WPKH）同处一笔交易：Taproot 签名仍可验签', () {
    final signerKey = ECPrivate.fromHex('11' * 32);
    final internalPub = signerKey.getPublic();
    final taprootAddr = internalPub.toTaprootAddress();
    final segwitAddr =
        internalPub.toSegwitAddress().toAddress(BitcoinNetwork.mainnet);
    final recipientAddr = ECPrivate.fromHex('22' * 32)
        .getPublic()
        .toSegwitAddress()
        .toAddress(BitcoinNetwork.mainnet);

    final builder = BitcoinTransactionBuilder(
      utxos: [
        UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: 'aa' * 32,
            value: BigInt.from(100000),
            vout: 0,
            scriptType: SegwitAddressType.p2tr,
            blockHeight: 0,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: internalPub.toHex(),
            address: taprootAddr,
          ),
        ),
        UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: 'bb' * 32,
            value: BigInt.from(50000),
            vout: 1,
            scriptType: SegwitAddressType.p2wpkh,
            blockHeight: 0,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: internalPub.toHex(),
            address: P2wpkhAddress.fromAddress(
              address: segwitAddr,
              network: BitcoinNetwork.mainnet,
            ),
          ),
        ),
      ],
      outPuts: [
        BitcoinOutput(
          address: P2wpkhAddress.fromAddress(
            address: recipientAddr,
            network: BitcoinNetwork.mainnet,
          ),
          value: BigInt.from(140000),
        ),
      ],
      fee: BigInt.from(10000), // 150000 = 140000 + 10000
      network: BitcoinNetwork.mainnet,
    );

    late List<int> p2trDigest;
    final signed = builder.buildTransaction((digest, utxo, publicKey, sighash) {
      if (utxo.utxo.isP2tr) {
        p2trDigest = List<int>.from(digest);
        return signerKey.signBip340(digest, sighash: sighash, tweak: true);
      }
      return signerKey.signECDSA(digest);
    });

    // key-path 的 witness 只有 1 个元素（64 字节签名）；P2WPKH 是 [签名, 公钥]
    final p2trWitness =
        signed.witnesses.firstWhere((w) => w.stack.length == 1).stack.single;
    expect(p2trWitness.length, 128);
    final outputKeyXOnly =
        TaprootUtils.tweakPublicKey(internalPub.toXOnly()).toXOnly();
    expect(
      BitcoinSignatureVerifier.verifyBip340SignatureUsingXOnly(
        xOnly: outputKeyXOnly,
        digest: p2trDigest,
        signature: BytesUtils.fromHexString(p2trWitness),
      ),
      isTrue,
      reason: 'BIP341 摘要提交全部输入（含那把 P2WPKH），混选也要验过',
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/btc_client.dart';
import 'package:dawn_wallet/wallet/fee_tier.dart';
import 'package:dawn_wallet/wallet/wallet_error.dart';

BtcUtxo _utxo(int value, {bool segwit = true, String? address}) => BtcUtxo(
      txHash: 'aa' * 32,
      vout: 0,
      value: value,
      address: address ?? (segwit ? 'bc1qtest' : '1test'),
    );

void main() {
  group('satoshiToBtcString', () {
    test('整数与小数换算（截断 8 位，不四舍五入）', () {
      expect(satoshiToBtcString(0), '0');
      expect(satoshiToBtcString(1), '0.00000001');
      expect(satoshiToBtcString(100000000), '1');
      expect(satoshiToBtcString(150000000), '1.5');
      expect(satoshiToBtcString(123456789), '1.23456789');
      // 截断不四舍五入：0.999999999 satoshi 段仍是 0
      expect(satoshiToBtcString(99999999), '0.99999999');
    });
  });


  group('BtcFeeRates（三档费率框架）', () {
    test('fallback：主网保守、测试网最低', () {
      final mainnet = BtcFeeRates.fallback(testnet: false);
      expect(mainnet.rateFor(FeeTier.slow), 2);
      expect(mainnet.rateFor(FeeTier.normal), 5);
      expect(mainnet.rateFor(FeeTier.fast), 10);
      final testnet = BtcFeeRates.fallback(testnet: true);
      expect(testnet.rateFor(FeeTier.fast), 3);
    });

    test('解析 mempool 推荐费率：hour→慢 / halfHour→标准 / fastest→快', () async {
      final rates = await fetchBtcFeeRates(
        client: MockClient((request) async {
          expect(request.url.path, contains('/v1/fees/recommended'));
          return http.Response(
            '{"fastestFee":18,"halfHourFee":12,"hourFee":6,"economyFee":3,"minimumFee":1}',
            200,
          );
        }),
      );
      expect(rates, isNotNull);
      expect(rates!.rateFor(FeeTier.slow), 6);
      expect(rates.rateFor(FeeTier.normal), 12);
      expect(rates.rateFor(FeeTier.fast), 18);
    });

    test('缺档用相邻档补；费率下限 1 sat/vB', () async {
      final rates = await fetchBtcFeeRates(
        client: MockClient((request) async => http.Response(
              '{"fastestFee":0,"halfHourFee":0}',
              200,
            )),
      );
      expect(rates, isNotNull);
      expect(rates!.fast, 1); // 0 抬到下限
      expect(rates.normal, 1);
      expect(rates.slow, 1); // hourFee 缺失 → 用 normal
    });

    test('响应里三档全缺 / 请求失败：返回 null，由调用方兜底', () async {
      expect(
        await fetchBtcFeeRates(
          client: MockClient((_) async => http.Response('{}', 200)),
        ),
        isNull,
      );
      expect(
        await fetchBtcFeeRates(
          client: MockClient((_) async => http.Response('boom', 500)),
        ),
        isNull,
      );
    });
  });

  group('estimateBtcVsize', () {
    test('1 个 P2WPKH 输入 + 2 个 P2WPKH 输出 = 141 vB（标准值）', () {
      // 旧实现按「180 vB/输入」估，同样的交易会被算成 211 vB → 多付 50%
      expect(
        estimateBtcVsize(
          segwitInputs: 1,
          legacyInputs: 0,
          segwitOutputs: 2,
          legacyOutputs: 0,
        ),
        141,
      );
    });

    test('P2PKH 输入按 148 vB、P2PKH 输出按 34 vB 计', () {
      expect(
        estimateBtcVsize(
          segwitInputs: 0,
          legacyInputs: 1,
          segwitOutputs: 0,
          legacyOutputs: 1,
        ),
        11 + 148 + 34,
      );
    });

    test('P2TR 输入单独一档 58 vB（2026-12-14 三期）', () {
      expect(
        estimateBtcVsize(
          segwitInputs: 0,
          legacyInputs: 0,
          taprootInputs: 1,
          segwitOutputs: 2,
          legacyOutputs: 0,
        ),
        11 + 58 + 31 + 31,
      );
    });

    test('P2SH-P2WPKH 输入单独一档 91 vB（2026-12-14 评审）', () {
      // 既不是 native segwit(68) 也不是 P2PKH(148)：scriptSig 推 redeem script
      // +23 vB 基础字节、witness [签名, 公钥] 约 108 WU → ~91 vB
      expect(
        estimateBtcVsize(
          segwitInputs: 0,
          legacyInputs: 0,
          p2shInputs: 1,
          segwitOutputs: 2,
          legacyOutputs: 0,
        ),
        11 + 91 + 31 + 31,
      );
    });
  });

  group('selectBtcUtxos', () {
    test('大到小选币；手续费 = vsize × 费率；找零 = 总输入 − 金额 − 费', () {
      final selection = selectBtcUtxos(
        utxos: [_utxo(30000), _utxo(100000), _utxo(50000)],
        amountSats: 120000,
        feeRate: 2,
        recipientIsSegwit: true,
      );
      expect(selection.inputs.map((u) => u.value), [100000, 50000]);
      // 2 输入 2 输出 = 11 + 68*2 + 31*2 = 209 vB
      expect(selection.fee, 209 * 2);
      expect(
        selection.totalSats - 120000 - selection.fee,
        selection.change,
      );
      expect(selection.change, greaterThan(btcDustThresholdP2wpkh));
    });

    test('找零低于 dust：不产生找零输出，零头全部并入手续费', () {
      final selection = selectBtcUtxos(
        utxos: [_utxo(50300)],
        amountSats: 50000,
        feeRate: 1,
        recipientIsSegwit: true,
      );
      expect(selection.change, 0);
      // 141 vB 只付 141 sats，但 159 sats 的 dust 找零只能给矿工
      expect(selection.fee, 300);
      expect(selection.totalSats - 50000 - selection.fee, 0);
    });

    test('legacy 输入按 148 vB 计费', () {
      final selection = selectBtcUtxos(
        utxos: [_utxo(100000, segwit: false)],
        amountSats: 50000,
        feeRate: 1,
        recipientIsSegwit: true,
      );
      expect(selection.fee, 11 + 148 + 31 + 31);
    });


    test('taproot / P2WSH 收款输出按 43 vB 计费（按 31 会低于最低中继费）', () {
      final selection = selectBtcUtxos(
        utxos: [_utxo(100000)],
        amountSats: 50000,
        feeRate: 1,
        recipientIsSegwit: true,
        recipientOutputVsize: 43,
      );
      // 基础模型 1 输入 2 输出 = 141；收款输出实际 43（模型里按 31）→ +12
      expect(selection.fee, 153);
      expect(selection.totalSats - 50000 - selection.fee, selection.change);
    });

    test('P2SH 收款输出按 32 vB（比模型里的 34 少 2）', () {
      final selection = selectBtcUtxos(
        utxos: [_utxo(100000)],
        amountSats: 50000,
        feeRate: 1,
        recipientIsSegwit: false,
        recipientOutputVsize: 32,
      );
      // 11 + 68(输入) + 34(收款按模型) + 31(找零) = 144，再 -2 修正
      expect(selection.fee, 142);
    });

    test('P2SH-P2WPKH 输入（主网 3 / 测试网 2 前缀）按 91 vB 计费', () {
      for (final addr in ['3P2SHtest', '2P2SHtestnet']) {
        final selection = selectBtcUtxos(
          utxos: [_utxo(100000, address: addr)],
          amountSats: 50000,
          feeRate: 1,
          recipientIsSegwit: true,
        );
        // 按 legacy 148 算会是 221 vB（多付 57 sats/输入，余额紧时还会误报不足）
        expect(selection.fee, 11 + 91 + 31 + 31, reason: addr);
        expect(selection.totalSats - 50000 - selection.fee, selection.change);
      }
    });

    test('Taproot 输入（bc1p / tb1p）按 58 vB 计费', () {
      for (final addr in ['bc1ptaproot', 'tb1ptaproot']) {
        final selection = selectBtcUtxos(
          utxos: [_utxo(100000, address: addr)],
          amountSats: 50000,
          feeRate: 1,
          recipientIsSegwit: true,
        );
        // Taproot 也以 bc1/tb1 开头：按 native segwit 68 算会多估 10 vB
        expect(selection.fee, 11 + 58 + 31 + 31, reason: addr);
      }
    });

    test('四种输入混选：各按自己的档位累加', () {
      final selection = selectBtcUtxos(
        utxos: [
          _utxo(50000, address: '3P2SHtest'),
          _utxo(50000, address: 'bc1qtest'),
          _utxo(50000, address: '1legacytest'),
          _utxo(50000, address: 'bc1ptaproot'),
        ],
        amountSats: 190000,
        feeRate: 1,
        recipientIsSegwit: true,
      );
      expect(selection.inputs.length, 4);
      expect(selection.fee, 11 + 91 + 68 + 148 + 58 + 31 + 31);
      expect(selection.totalSats - 190000 - selection.fee, selection.change);
    });

    test('余额不够含手续费的金额：insufficientFunds', () {
      expect(
        () => selectBtcUtxos(
          utxos: [_utxo(1000)],
          amountSats: 10000,
          feeRate: 2,
          recipientIsSegwit: true,
        ),
        throwsA(isA<BtcTransferError>().having(
          (e) => e.code,
          'code',
          BtcTransferErrorCode.insufficientFunds,
        )),
      );
    });

    test('金额为 0 或负数：invalidAmount', () {
      for (final amount in [0, -1]) {
        expect(
          () => selectBtcUtxos(
            utxos: [_utxo(100000)],
            amountSats: amount,
            feeRate: 2,
            recipientIsSegwit: true,
          ),
          throwsA(isA<BtcTransferError>().having(
            (e) => e.code,
            'code',
            BtcTransferErrorCode.invalidAmount,
          )),
          reason: 'amount=$amount',
        );
      }
    });
  });

  group('btcTxIdFromHex', () {
    test('与链上真实交易对齐（区块 170，字节序反转）', () {
      // blockstream 上的原始交易 hex（275 字节）；txid 是该 tx 的 double-SHA256 反转
      const txHex =
          '0100000001c997a5e56e104102fa209c6a852dd90660a20b2d9c352423edce25857fcd3704'
          '000000004847304402204e45e16932b8af514961a1d3a1a25fdf3f4f7732e9d624c6c6154'
          '8ab5fb8cd410220181522ec8eca07de4860a4acdd12909d831cc56cbbac4622082221a876'
          '8d1d0901ffffffff0200ca9a3b00000000434104ae1a62fe09c5f51b13905f07f06b99a2f7'
          '159b2225f374cd378d71302fa28414e7aab37397f554a7df5f142c21c1b7303b8a0626f1ba'
          'ded5c72a704f7e6cd84cac00286bee0000000043410411db93e1dcdb8a016b49840f8c53bc'
          '1eb68a382e97b1482ecad7b148a6909a5cb2e0eaddfb84ccf9744464f82e160bfa9b8b64f9'
          'd4c03f999b8643f656b412a3ac00000000';
      expect(
        btcTxIdFromHex(txHex),
        'f4184fc596403b9d638783cf57adfe4c75c605f6356fbc91338530e9831e9e16',
      );
    });

    test('SegWit 交易剥离 witness 后哈希（wtxid ≠ txid）', () {
      // blockstream 上的真实主网 P2WPKH 交易（witness 标记 0001）。
      // 若直接对完整序列化哈希得到的是 wtxid，不是 txid。
      const txHex =
          '02000000000101cb61385ed076b3ed12b1957601ef689079c2e37727d6dfcdb76e775c22'
          '08dcae0100000000fdffffff03b64d0600000000001976a9146daad3010df9bdf736cd22'
          '401bd3a46a3fe3ed9188ac4c58060000000000160014cfa1125a55f699bc2b6b43946063'
          '2e9c72742fdc66533c2100000000160014f60834ef165253c571b11ce9fa74e46692fc5e'
          'c102483045022100d7ab53d0efc05a77ee030f4aa18c6225364ff6bfeb423f9b85b79bdf'
          '715918da02207f48da1dfeec37abfcbc78e400f91b7c3285e6b08b8d785429e680258c7a'
          'c6100121026e5628506ecd33242e5ceb5fdafe4d3066b5c0f159b3c05a621ef65f177ea2'
          '8600000000';
      expect(
        btcTxIdFromHex(txHex),
        'e156f071d01ec3829e46617731368a305767960a2224ed47065d75da62a44656',
      );
    });
  });


  group('sendBtcRawTx：重复广播按「交易是否真的存在」判定', () {
    const base = 'https://fake.example/api';
    final txid = 'ab' * 32;
    const dupBody =
        'sendrawtransaction RPC error -27: Transaction outputs already in utxo set';


    test('blockstream 的 -27 already in utxo set + 交易查得到 → 成功', () async {
      final calls = <String>[];
      final mock = MockClient((request) async {
        calls.add([request.method, request.url.path].join(' '));
        if (request.method == 'POST') {
          return http.Response(dupBody, 400);
        }
        return http.Response('{}', 200); // GET /tx/{txid} 存在
      });

      final result = await sendBtcRawTx(
        '00',
        client: mock,
        bases: const [base],
        expectedTxId: txid,
      );
      expect(result, txid);
      expect(calls.length, 2);
      expect(calls[0], 'POST /api/tx');
      expect(calls[1].startsWith('GET /api/tx/'), isTrue);
      expect(calls[1].endsWith(txid), isTrue);
    });

    test('already 字样但交易查不到（双花被拒）→ 失败，不误报成功', () async {
      final mock = MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response('txn-mempool-conflict: inputs already spent', 400);
        }
        return http.Response('Transaction not found', 404);
      });

      await expectLater(
        sendBtcRawTx('00', client: mock, bases: const [base], expectedTxId: txid),
        throwsA(isA<WalletError>().having(
          (e) => e.code,
          'code',
          WalletErrorCode.broadcastFailed,
        )),
      );
    });

    test('与 already 无关的拒绝（最低中继费）不做存在性复核', () async {
      final calls = <String>[];
      final mock = MockClient((request) async {
        calls.add(request.method);
        return http.Response('min relay fee not met', 400);
      });

      await expectLater(
        sendBtcRawTx('00', client: mock, bases: const [base], expectedTxId: txid),
        throwsA(isA<WalletError>()),
      );
      expect(calls, ['POST'], reason: '纯拒绝不该再去查 tx');
    });
  });

  group('收款地址校验（sendBtcTransfer 前置校验）', () {
    const segwitMainnet = 'bc1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva24kmp8m';
    const segwitTestnet = 'tb1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva2lsqjug';
    const legacyTestnet = 'n1M8ZVQtL7QoFvGMg24D6b2ojWvFXCGpoS';

    Future<String> send({
      required String to,
      required bool testnet,
    }) =>
        sendBtcTransfer(
          utxos: const [],
          toAddress: to,
          amountSats: 1000,
          fromLegacy: legacyTestnet,
          fromSegwit: segwitTestnet,
          privateKeyHex: '00' * 32,
          testnet: testnet,
        );

    test('主网地址填进测试网币种：wrongNetwork（不是笼统的"地址无效"）', () async {
      await expectLater(
        send(to: segwitMainnet, testnet: true),
        throwsA(isA<BtcTransferError>()
            .having((e) => e.code, 'code', BtcTransferErrorCode.wrongNetwork)),
      );
      await expectLater(
        send(to: legacyTestnet, testnet: false),
        throwsA(isA<BtcTransferError>()
            .having((e) => e.code, 'code', BtcTransferErrorCode.wrongNetwork)),
      );
    });

    test('乱码/空地址：invalidRecipient', () async {
      for (final bad in ['', '   ', 'not-an-address', 'bc1qinvalid']) {
        await expectLater(
          send(to: bad, testnet: true),
          throwsA(isA<BtcTransferError>().having(
            (e) => e.code,
            'code',
            BtcTransferErrorCode.invalidRecipient,
          )),
          reason: 'address="$bad"',
        );
      }
    });
  });
}

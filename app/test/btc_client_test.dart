import 'dart:convert';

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

    test('解析 mempool precise 费率：hour→慢 / halfHour→标准 / fastest→快',
        () async {
      final quote = await fetchBtcFeeRates(
        client: MockClient((request) async {
          expect(request.url.path, contains('/v1/fees/precise'));
          return http.Response(
            '{"fastestFee":18.4,"halfHourFee":12.3,"hourFee":6.2,"economyFee":3.1,"minimumFee":0.1}',
            200,
          );
        }),
      );
      expect(quote, isNotNull);
      expect(quote!.source, contains('mempool.space/api/v1/fees/precise'));
      expect(quote.rates.rateFor(FeeTier.slow), 6.2);
      expect(quote.rates.rateFor(FeeTier.normal), 12.3);
      expect(quote.rates.rateFor(FeeTier.fast), 18.4);
    });

    test('测试网浮点三档：0.1 / 0.5 / 1（recommended 会把它们全取整成 1）',
        () async {
      final quote = await fetchBtcFeeRates(
        testnet: true,
        client: MockClient((request) async {
          expect(request.url.host, 'mempool.space');
          return http.Response(
            '{"fastestFee":1,"halfHourFee":0.5,"hourFee":0.1,"minimumFee":0.1}',
            200,
          );
        }),
      );
      expect(quote!.source, contains('mempool.space/testnet/api'));
      expect(quote.rates.rateFor(FeeTier.slow), 0.1);
      expect(quote.rates.rateFor(FeeTier.normal), 0.5);
      expect(quote.rates.rateFor(FeeTier.fast), 1);
    });

    test('官方源失败 → 社区 mempool 实例兜底，并回报来源 URL', () async {
      final quote = await fetchBtcFeeRates(
        client: MockClient((request) async {
          if (request.url.host == 'mempool.space') {
            return http.Response('boom', 500);
          }
          expect(request.url.host, 'mempool.emzy.de');
          return http.Response(
            '{"fastestFee":3,"halfHourFee":1.5,"hourFee":0.7}',
            200,
          );
        }),
      );
      expect(quote, isNotNull);
      expect(quote!.source, contains('mempool.emzy.de'));
      expect(quote.rates.rateFor(FeeTier.slow), 0.7);
    });

    test('社区源也失败 → Blockstream fee-estimates，测试网不封顶', () async {
      final quote = await fetchBtcFeeRates(
        testnet: true,
        client: MockClient((request) async {
          if (request.url.host == 'mempool.space') {
            return http.Response('boom', 500);
          }
          expect(request.url.host, 'blockstream.info');
          expect(request.url.path, contains('/fee-estimates'));
          return http.Response(
            '{"144":1.011,"6":2,"1":264.071}',
            200,
          );
        }),
      );
      expect(quote, isNotNull);
      expect(quote!.source, contains('blockstream.info/testnet/api'));
      expect(quote.rates.slow, 1);
      expect(quote.rates.normal, 2);
      // 测试网不做封顶：真实源给出的 264 sat/vB 原样呈现
      expect(quote.rates.fast, 264.1);
    });

    test('缺档用相邻档补；费率下限 0.1 sat/vB', () async {
      final quote = await fetchBtcFeeRates(
        client: MockClient((request) async => http.Response(
              '{"fastestFee":0,"halfHourFee":0}',
              200,
            )),
      );
      expect(quote, isNotNull);
      expect(quote!.rates.fast, 0.1); // 0 抬到下限
      expect(quote.rates.normal, 0.1);
      expect(quote.rates.slow, 0.1); // hourFee 缺失 → 用 normal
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
      expect(selection.vsize, 209);
      expect(
        selection.totalSats - 120000 - selection.fee,
        selection.change,
      );
      expect(selection.change, greaterThan(btcDustThresholdP2wpkh));
    });

    test('小数费率：手续费按 vsize × 费率向上取整到整数 sat（下限 0.1）', () {
      final slowest = selectBtcUtxos(
        utxos: [_utxo(30000), _utxo(100000), _utxo(50000)],
        amountSats: 120000,
        feeRate: 0.1,
        recipientIsSegwit: true,
      );
      // 209 vB × 0.1 = 20.9 sat → 向上取整 21 sat（实付费率 0.1005）
      expect(slowest.fee, 21);

      final half = selectBtcUtxos(
        utxos: [_utxo(30000), _utxo(100000), _utxo(50000)],
        amountSats: 120000,
        feeRate: 0.5,
        recipientIsSegwit: true,
      );
      expect(half.fee, 105);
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
      // 无找零：只算收款输出，110 vB；dust 找零并入手续费所以 ≠ 110
      expect(selection.vsize, 110);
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

  group('fetchBtcAddressTxs：方向/净额解析与 Esplora 分页', () {
    // 真实主网 SegWit 地址（同下方地址校验用例），保证解析路径不靠假地址
    const address = 'bc1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva24kmp8m';
    const otherAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

    String txidOf(int i) => i.toString().padLeft(2, '0').padRight(64, '0');

    /// 一笔交易的 Esplora 形状（只列解析用到的字段）。
    Map<String, dynamic> tx({
      required String txid,
      required bool confirmed,
      int? blockTime,
      List<Map<String, dynamic>> vin = const [],
      List<Map<String, dynamic>> vout = const [],
      int? fee,
    }) =>
        {
          'txid': txid,
          'status': {
            'confirmed': confirmed,
            'block_time': ?blockTime,
          },
          'vin': vin,
          'vout': vout,
          'fee': ?fee,
        };

    Map<String, dynamic> prevout(String addr, int value) =>
        {'scriptpubkey_address': addr, 'value': value};

    Map<String, dynamic> output(String addr, int value) =>
        {'scriptpubkey_address': addr, 'value': value};

    test('支出扣掉找零、收入原样到账、coinbase 收款的对方地址为空', () async {
      final page = await fetchBtcAddressTxs(
        address,
        client: MockClient((request) async {
          expect(request.url.path, contains('/address/$address/txs'));
          expect(request.url.path, isNot(contains('/chain/')));
          return http.Response(
            jsonEncode([
              // 支出：花 100000，打给对方 40000，找零 55000 回自己
              tx(
                txid: txidOf(1),
                confirmed: true,
                blockTime: 1700000000,
                vin: [
                  {'prevout': prevout(address, 100000)},
                ],
                vout: [
                  output(otherAddress, 40000),
                  output(address, 55000),
                ],
                fee: 5000,
              ),
              // 收入：对方发送 30000，到账 29000（费由付款方付）
              tx(
                txid: txidOf(2),
                confirmed: true,
                blockTime: 1700000100,
                vin: [
                  {'prevout': prevout(otherAddress, 30000)},
                ],
                vout: [output(address, 29000)],
                fee: 1000,
              ),
              // coinbase（挖矿）：vin 没有 prevout，只能按收入处理
              tx(
                txid: txidOf(3),
                confirmed: false,
                vin: [
                  {'coinbase': 'abcdef'},
                ],
                vout: [output(address, 5000)],
              ),
            ]),
            200,
          );
        }),
        bases: const ['https://example.invalid/api'],
      );

      expect(page.txs, hasLength(3));
      final sent = page.txs[0];
      expect(sent.isSent, isTrue);
      expect(sent.sentSats, 100000);
      expect(sent.receivedSats, 55000);
      expect(sent.amountSats, 45000, reason: '净额要扣掉找零，不能把找零算成收入');
      expect(sent.peerAddress, otherAddress);
      expect(sent.feeSats, 5000);
      expect(sent.blockTime, 1700000000);
      expect(sent.isCoinbase, isFalse);

      final received = page.txs[1];
      expect(received.isSent, isFalse);
      expect(received.amountSats, 29000, reason: '收入到账即净额');
      expect(received.peerAddress, otherAddress, reason: '收入的对方取付款地址');

      final coinbase = page.txs[2];
      expect(coinbase.isSent, isFalse);
      expect(coinbase.amountSats, 5000);
      expect(coinbase.peerAddress, isEmpty);
      expect(coinbase.confirmed, isFalse);
      expect(coinbase.blockTime, isNull);
      expect(coinbase.isCoinbase, isTrue,
          reason: 'coinbase 要标记出来，UI 才不当作本地址自转');

      expect(page.nextCursor, isNull, reason: '确认交易不满 25 条 = 已经到底');
    });

    test('首屏满 25 条确认才给游标；续页走 /txs/chain/{last_seen} 并接在后面', () async {
      final requestedPaths = <String>[];
      final client = MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path.contains('/chain/')) {
          // 续页：5 条确认（不满 25 = 到底）
          return http.Response(
            jsonEncode([
              for (var i = 0; i < 5; i++)
                tx(
                  txid: txidOf(100 + i),
                  confirmed: true,
                  blockTime: 1600000000 + i,
                  vin: [
                    {'prevout': prevout(otherAddress, 20000)},
                  ],
                  vout: [output(address, 19000)],
                ),
            ]),
            200,
          );
        }
        // 首页：1 条 mempool + 25 条确认（Esplora 的固定口径）
        return http.Response(
          jsonEncode([
            tx(
              txid: txidOf(200),
              confirmed: false,
              vin: [
                {'prevout': prevout(otherAddress, 20000)},
              ],
              vout: [output(address, 19000)],
            ),
            for (var i = 0; i < 25; i++)
              tx(
                txid: txidOf(i),
                confirmed: true,
                blockTime: 1500000000 + i,
                vin: [
                  {'prevout': prevout(otherAddress, 20000)},
                ],
                vout: [output(address, 19000)],
              ),
          ]),
          200,
        );
      });

      final first = await fetchBtcAddressTxs(
        address,
        client: client,
        bases: const ['https://example.invalid/api'],
      );
      expect(first.txs, hasLength(26));
      // 游标 = 本页最旧的确认交易（列表最后一条）
      expect(first.nextCursor, txidOf(24));

      final second = await fetchBtcAddressTxs(
        address,
        client: client,
        bases: const ['https://example.invalid/api'],
        afterTxid: first.nextCursor,
      );
      expect(requestedPaths.last,
          '/api/address/$address/txs/chain/${txidOf(24)}');
      expect(second.txs, hasLength(5));
      expect(second.nextCursor, isNull);
    });

    test('续页游标被节点判为无效（404）：当作到底，不把历史变错误态', () async {
      final page = await fetchBtcAddressTxs(
        address,
        client: MockClient((request) async => http.Response('not found', 404)),
        bases: const ['https://example.invalid/api'],
        afterTxid: txidOf(0),
      );
      expect(page.txs, isEmpty);
      expect(page.nextCursor, isNull);
    });

    test('双端点兜底：第一个 base 挂了换第二个', () async {
      final page = await fetchBtcAddressTxs(
        address,
        client: MockClient((request) async {
          if (request.url.host == 'down.invalid') {
            return http.Response('boom', 500);
          }
          return http.Response(jsonEncode([
            tx(
              txid: txidOf(9),
              confirmed: true,
              vin: [
                {'prevout': prevout(otherAddress, 20000)},
              ],
              vout: [output(address, 19000)],
            ),
          ]), 200);
        }),
        bases: const ['https://down.invalid/api', 'https://up.invalid/api'],
      );
      expect(page.txs, hasLength(1));
    });

    test('全部端点失败：抛 WalletError 由调用方显示重试', () async {
      await expectLater(
        fetchBtcAddressTxs(
          address,
          client: MockClient((request) async => http.Response('boom', 500)),
          bases: const ['https://down.invalid/api'],
        ),
        throwsA(isA<WalletError>()),
      );
    });
  });

  group('estimateBtcTxFee（费率轴换算具体金额）', () {
    const recipient = 'bc1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva24kmp8m';

    test('与选币模型同一套口径：1 个 P2WPKH 输入 + 2 个输出 = 141 vB', () {
      final fee = estimateBtcTxFee(
        utxos: [_utxo(100000)],
        toAddress: recipient,
        amountSats: 50000,
        feeRate: 5,
        testnet: false,
      );
      expect(fee, 705, reason: '141 vB × 5 sat/vB');
    });

    test('小数费率同样向上取整，估算与实付同一口径', () {
      final fee = estimateBtcTxFee(
        utxos: [_utxo(100000)],
        toAddress: recipient,
        amountSats: 50000,
        feeRate: 0.1,
        testnet: false,
      );
      // 141 vB × 0.1 = 14.1 sat → 15 sat
      expect(fee, 15);
    });

    test('展示用估算：没填地址/金额或 UTXO 失败时仍走真实体积模型', () {
      const recipient = 'bc1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva24kmp8m';
      // 表单填齐：就是实际会付的手续费（141 vB × 1）
      expect(
        estimateBtcDisplayFee(
          utxos: [_utxo(100000)],
          fallbackAddress: recipient,
          toAddress: recipient,
          amountSats: 50000,
          feeRate: 1,
          testnet: false,
        )!.fee,
        141,
      );
      // 地址/金额没填、UTXO 缓存为空：模拟输入仍走 selectBtcUtxos，
      // 得到同一套 141 vB 模型的结果，而不是写死的常数
      expect(
        estimateBtcDisplayFee(
          utxos: null,
          fallbackAddress: recipient,
          toAddress: '',
          amountSats: null,
          feeRate: 1,
          testnet: false,
        )!.fee,
        141,
      );
      // 金额填得比余额大：退回代表性金额继续展示，别让金额消失
      expect(
        estimateBtcDisplayFee(
          utxos: [_utxo(100000)],
          fallbackAddress: recipient,
          toAddress: recipient,
          amountSats: 999999,
          feeRate: 1,
          testnet: false,
        )!.fee,
        141,
      );
      // 半截地址不该让金额消失
      expect(
        estimateBtcDisplayFee(
          utxos: [_utxo(100000)],
          fallbackAddress: recipient,
          toAddress: 'bc1qhalf',
          amountSats: 50000,
          feeRate: 0.5,
          testnet: false,
        )!.fee,
        71,
      );
    });

    test('estimateBtcFeeDetail 同时给出 vsize 与手续费', () {
      final detail = estimateBtcFeeDetail(
        utxos: [_utxo(100000)],
        toAddress: recipient,
        amountSats: 50000,
        feeRate: 0.5,
        testnet: false,
      )!;
      expect(detail.vsize, 141);
      expect(detail.fee, 71); // ceil(141 × 0.5)
    });

    test('地址非法 / 余额不足：返回 null 让 UI 降级（只显示 sat/vB）', () {
      expect(
        estimateBtcTxFee(
          utxos: [_utxo(100000)],
          toAddress: 'not-an-address',
          amountSats: 50000,
          feeRate: 5,
          testnet: false,
        ),
        isNull,
      );
      expect(
        estimateBtcTxFee(
          utxos: [_utxo(1000)],
          toAddress: recipient,
          amountSats: 50000,
          feeRate: 5,
          testnet: false,
        ),
        isNull,
      );
    });
  });

  test('fetchBtcBalanceSats 成功回报实际使用的端点 source', () async {
    String? source;
    final sats = await fetchBtcBalanceSats(
      'bc1qtest',
      bases: const ['https://node-a.example/api', 'https://node-b.example/api'],
      client: MockClient((request) async {
        // 第一个端点失败，第二个成功——source 应是真正用的那个
        if (request.url.host == 'node-a.example') {
          return http.Response('boom', 500);
        }
        return http.Response(
          '{"chain_stats":{"funded_txo_sum":100000,"spent_txo_sum":40000}}',
          200,
        );
      }),
      onSource: (value) => source = value,
    );
    expect(sats, 60000);
    expect(source, 'https://node-b.example/api');
  });

  BtcAddressTx fakeTx(String txid) => BtcAddressTx(
      txid: txid,
      confirmed: true,
      sentSats: 0,
      receivedSats: 1,
      peerAddress: '',
    );

  group('mergeBtcAddressTxs', () {
    test('previous 为 null 或空：整体替换（返回 fresh 本体）', () {
      final fresh = [fakeTx('a'), fakeTx('b')];
      expect(mergeBtcAddressTxs(fresh, null), same(fresh));
      expect(mergeBtcAddressTxs(fresh, []), same(fresh));
    });

    test('翻页后周期刷：新首页在前，深层旧交易保留在后', () {
      // previous = 首页 25 条 + 翻页拉到的第 26~30 条；fresh = 新首页（含 1 条新交易）
      final previous = [
        for (var i = 2; i <= 30; i++) fakeTx('tx$i'),
      ];
      final fresh = [fakeTx('tx1-new'), for (var i = 2; i <= 25; i++) fakeTx('tx$i')];
      final merged = mergeBtcAddressTxs(fresh, previous);
      expect(merged.take(3).map((t) => t.txid).toList(),
          ['tx1-new', 'tx2', 'tx3']);
      // 首页覆盖不到的深层页交易不被打回
      for (var i = 26; i <= 30; i++) {
        expect(merged.any((t) => t.txid == 'tx$i'), isTrue, reason: 'tx$i 丢失');
      }
      // 无重复、总数 = fresh + previous 独有
      expect(merged.map((t) => t.txid).toSet().length, merged.length);
      expect(merged.length, fresh.length + 5);
    });

    test('同一笔交易在两边都有：按 txid 去重，fresh 顺序优先', () {
      final previous = [fakeTx('old1'), fakeTx('old2')];
      final fresh = [fakeTx('old2'), fakeTx('old3')];
      final merged = mergeBtcAddressTxs(fresh, previous);
      expect(merged.map((t) => t.txid).toList(), ['old2', 'old3', 'old1']);
    });

    test('fresh 为空（地址暂无交易）：previous 全部保留', () {
      final previous = [fakeTx('old1'), fakeTx('old2')];
      final merged = mergeBtcAddressTxs(<BtcAddressTx>[], previous);
      expect(merged.map((t) => t.txid).toList(), ['old1', 'old2']);
    });

    test('previous 里本身有重复 txid 时不会引入新重复', () {
      final previous = [fakeTx('old1'), fakeTx('old1'), fakeTx('old2')];
      final fresh = [fakeTx('new1')];
      final merged = mergeBtcAddressTxs(fresh, previous);
      expect(merged.map((t) => t.txid).toList(),
          ['new1', 'old1', 'old1', 'old2']);
    });
  });
}

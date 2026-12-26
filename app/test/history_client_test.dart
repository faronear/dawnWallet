import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart' show TonAddress, beginCell;

import 'package:dawn_wallet/wallet/btc_client.dart';
import 'package:dawn_wallet/wallet/history_client.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart'
    show formatTokenAmount, nativeFeeSymbolForChain;

AddressTx _tx(String id) => AddressTx(
  txid: id,
  confirmed: true,
  isSent: false,
  peerAddress: 'peer-$id',
  amountText: '1',
  symbol: 'ETH',
);

void main() {
  group('addressTxFromBtc', () {
    test('支出净额扣找零、手续费/金额按 btc 格式化', () {
      // sent=100000, received=20000(找零) → 净支出 80000 sat = 0.0008 BTC
      final btc = BtcAddressTx(
        txid: 'abc',
        confirmed: true,
        blockTime: 1700000000,
        sentSats: 100000,
        receivedSats: 20000,
        peerAddress: 'bc1qpeer',
        feeSats: 1500,
      );
      final tx = addressTxFromBtc(btc, 'BTC');
      expect(tx.isSent, isTrue);
      expect(tx.amountText, '0.0008');
      expect(tx.feeText, '0.000015');
      expect(tx.symbol, 'BTC');
      expect(tx.peerAddress, 'bc1qpeer');
      expect(tx.isCoinbase, isFalse);
    });

    test('收入无手续费时 feeText 为 null，coinbase 透传', () {
      final btc = BtcAddressTx(
        txid: 'def',
        confirmed: false,
        sentSats: 0,
        receivedSats: 50000000,
        peerAddress: '',
        isCoinbase: true,
      );
      final tx = addressTxFromBtc(btc, 'BTC');
      expect(tx.isSent, isFalse);
      expect(tx.amountText, '0.5');
      expect(tx.feeText, isNull);
      expect(tx.confirmed, isFalse);
      expect(tx.isCoinbase, isTrue);
    });
  });

  group('EVM 分页游标（收发两路隔离）', () {
    test('收发两路 pageKey 编码后各自解出', () {
      final encoded = encodeEvmCursor(from: 'FROM_KEY', to: 'TO_KEY');
      final decoded = decodeEvmCursor(encoded);
      expect(decoded.from, 'FROM_KEY');
      expect(decoded.to, 'TO_KEY');
    });

    test('单路翻完（null）保持为 null，不会被串成另一路', () {
      final encoded = encodeEvmCursor(from: 'FROM_KEY', to: null);
      final decoded = decodeEvmCursor(encoded);
      expect(decoded.from, 'FROM_KEY');
      expect(decoded.to, isNull);
    });

    test('非法/空游标当作两路从头取', () {
      expect(decodeEvmCursor(null).from, isNull);
      expect(decodeEvmCursor('garbage').to, isNull);
    });
  });

  group('supportsInternalCategory', () {
    test('ETH 主/测试网与 Polygon 主网支持，polygon-amoy 不支持', () {
      expect(supportsInternalCategory('ethereum'), isTrue);
      expect(supportsInternalCategory('sepolia'), isTrue);
      expect(supportsInternalCategory('polygon'), isTrue);
      expect(supportsInternalCategory('bsc'), isTrue);
      expect(supportsInternalCategory('polygon-amoy'), isFalse);
    });
  });

  group('mergeAddressTxs', () {
    test('首次/换地址（previous null 或空）直接返回 fresh', () {
      final fresh = [_tx('a')];
      expect(mergeAddressTxs(fresh, null), same(fresh));
      expect(mergeAddressTxs(fresh, []), same(fresh));
    });

    test('翻页后周期刷：新页在前、深层旧交易保留、按 txid 去重', () {
      final previous = [for (var i = 2; i <= 30; i++) _tx('tx$i')];
      final fresh = [_tx('tx1-new'), for (var i = 2; i <= 25; i++) _tx('tx$i')];
      final merged = mergeAddressTxs(fresh, previous);
      expect(merged.take(3).map((t) => t.txid).toList(), [
        'tx1-new',
        'tx2',
        'tx3',
      ]);
      for (var i = 26; i <= 30; i++) {
        expect(merged.any((t) => t.txid == 'tx$i'), isTrue, reason: 'tx$i 丢失');
      }
      expect(merged.map((t) => t.txid).toSet().length, merged.length);
      expect(merged.length, fresh.length + 5);
    });

    test('fresh 为空时 previous 全部保留', () {
      final previous = [_tx('old1'), _tx('old2')];
      final merged = mergeAddressTxs(<AddressTx>[], previous);
      expect(merged.map((t) => t.txid).toList(), ['old1', 'old2']);
    });

    test('fresh 已带回的空 id 旧副本被去重（避免周期刷新累积重复）', () {
      // previous 里两笔空 id 与 fresh 那笔内容相同（同 blockTime/金额/对方）→
      // 是同批交易的旧副本，应被去重
      final previous = [_tx(''), _tx('old'), _tx('')];
      final fresh = [_tx('new'), _tx('')];
      final merged = mergeAddressTxs(fresh, previous);
      expect(merged.where((t) => t.txid.isEmpty).length, 1); // 只留 fresh 这份
      expect(merged.map((t) => t.txid).toList(), ['new', '', 'old']);
    });

    test('深层页独有的空 id 交易被保留（内容指纹不同，不被一刀切丢弃）', () {
      // previous 里有两笔内容不同的空 id 交易（不同 blockTime），fresh 里没有 →
      // 它们是深层页独有的交易，必须保留（老板 2026-12-19 审查 P2）
      AddressTx emptyAt(int time) => AddressTx(
            txid: '',
            confirmed: true,
            blockTime: time,
            isSent: false,
            peerAddress: 'peer-empty-$time',
            amountText: '1',
            symbol: 'TON',
          );
      final previous = [emptyAt(100), emptyAt(90), _tx('old')];
      final fresh = [_tx('new')]; // fresh 不含这些空 id 交易
      final merged = mergeAddressTxs(fresh, previous);
      // 两笔深层空 id 交易都在（按指纹区分），没被丢
      expect(merged.where((t) => t.txid.isEmpty).length, 2);
      expect(merged.map((t) => t.txid).toList(), ['new', '', '', 'old']);
    });
  });

  group('parseJettonMove（TON jetton 历史，老板 2026-12-18）', () {
    // 真实链上样本（测试网）：transfer notification op 0x7362d09c，
    // amount=997×10^9（配合 body 文本「gram 997」），sender 为对方 jetton wallet。
    const notificationBody =
        'te6cckEBAgEAWgABZnNi0JwAAAAAAAAAAF6CHUsgCAGFS98Lq/cMhNSnkW7wAaHT/R7XzOOgZOb7XXKc5c7Y3wEARAAAAABjYW4gZGF3biBhZGQgY29tbWVudD8gZ3JhbSA5OTcH+JWh';

    test('transfer notification 解析出金额与方向=收', () {
      final move = parseJettonMove(notificationBody);
      expect(move, isNotNull);
      expect(move!.amountRaw, BigInt.from(997000000000));
      expect(move.direction, 'in');
      expect(move.peer, isNotEmpty);
    });

    test('金额按代币 decimals 格式化（9 位 → 997，不是原生 TON/GRAM）', () {
      final move = parseJettonMove(notificationBody)!;
      expect(formatTokenAmount(move.amountRaw, 9), '997');
      expect(formatTokenAmount(move.amountRaw, 9), isNot('0.000000997'));
    });

    test('transfer op 0f8a7ea5 识别为发款（out）并取到代币额', () {
      // 标准 TEP-74 transfer body：op(32) query_id(64) amount(Coins) destination
      final dest = TonAddress('EQDCpe-F1fuGQmpTyLd4ANDp_o9r5nHQMnN9rrlOcudsb_oK');
      final body = beginCell()
        .storeUint(0x0f8a7ea5, 32)
        .storeUint(0, 64)
        .storeCoins(BigInt.from(500000000))
        .storeAddress(dest)
        .endCell()
        .toBase64();
      final move = parseJettonMove(body);
      expect(move, isNotNull);
      expect(move!.direction, 'out');
      expect(move.amountRaw, BigInt.from(500000000));
      expect(move.peer, dest.toString());
    });

    test('非法 / 空 body 返回 null（该交易跳过，不误显成原生币）', () {
      expect(parseJettonMove(null), isNull);
      expect(parseJettonMove(''), isNull);
      expect(parseJettonMove('garbage'), isNull);
    });
  });

  group('resolveJettonMoveDisplay（对方地址与失败态，老板 2026-12-24）', () {
    final dest = TonAddress('EQDCpe-F1fuGQmpTyLd4ANDp_o9r5nHQMnN9rrlOcudsb_oK');

    test('成功发款：in_msg 带 transfer，out_msgs 带 internal_transfer → 有对方、非失败', () {
      final income = JettonMove(BigInt.from(100), 'out', dest.toString());
      final outgoing = JettonMove(BigInt.from(100), 'in', '');
      final display = resolveJettonMoveDisplay(
        income,
        outgoing,
        'EQ recipient jetton wallet',
      );
      expect(display.peer, 'EQ recipient jetton wallet');
      expect(display.failed, isFalse);
    });

    test('失败发款（709）：in_msg 带 transfer、out_msgs 空 → 取 transfer 收款人且标失败', () {
      final income = JettonMove(BigInt.from(100), 'out', dest.toString());
      final display = resolveJettonMoveDisplay(income, null, '');
      expect(display.peer, dest.toString());
      expect(display.peer, isNotEmpty); // 不再误标 Self-spend
      expect(display.failed, isTrue); // 气泡打「失败/Failed」徽标
    });

    test('收款：out_msgs 的 notification 不覆盖 in_msg 的 sender，且非失败', () {
      final income = JettonMove(BigInt.from(100), 'in', dest.toString());
      final outgoing = JettonMove(BigInt.from(100), 'in', '');
      final display = resolveJettonMoveDisplay(
        income,
        outgoing,
        'EQ owner',
      );
      expect(display.peer, dest.toString());
      expect(display.failed, isFalse);
    });
  });

  group('nativeFeeSymbolForChain（手续费币种=链原生币，老板 2026-12-18）', () {
    test('各链手续费币种映射（复用 builtinCoins）', () {
      expect(nativeFeeSymbolForChain('bitcoin'), 'BTC');
      expect(nativeFeeSymbolForChain('bitcoin-testnet'), 'BTC');
      expect(nativeFeeSymbolForChain('ethereum'), 'ETH');
      expect(nativeFeeSymbolForChain('sepolia'), 'ETH');
      expect(nativeFeeSymbolForChain('polygon'), 'POL');
      expect(nativeFeeSymbolForChain('bsc'), 'BNB');
      expect(nativeFeeSymbolForChain('polygon-amoy'), 'POL');
      expect(nativeFeeSymbolForChain('ton'), 'GRAM'); // TON 币官方新名 GRAM
      expect(nativeFeeSymbolForChain('ton-testnet'), 'GRAM');
    });
  });

  group('formatEvmGasFeeText（EVM 原生+代币手续费，老板 2026-12-18）', () {
    test('gasUsed × effectiveGasPrice 按 18 位转成原生币', () {
      // 真实 receipt 样本：gasUsed=21000, effectiveGasPrice=0x7e06e3d0
      final text = formatEvmGasFeeText(BigInt.from(21000), BigInt.from(0x7e06e3d0));
      expect(text, '0.000044'); // 44401995792000 wei = 0.0000440.. ETH
    });

    test('零 gas 不产生手续费文本', () {
      expect(formatEvmGasFeeText(BigInt.zero, BigInt.from(100)), '0');
    });
  });

  group('mergeLoadMorePage', () {
    test('续页把游标那笔（已显示）带回来时不重复添加', () {
      // BTC /txs/chain/:txid 与 EVM 某路重取首页都会带回 tx1
      final existing = [_tx('tx1'), _tx('tx2')];
      final page = [_tx('tx1'), _tx('tx3'), _tx('tx4')];
      final merged = mergeLoadMorePage(existing, page);
      expect(merged.map((t) => t.txid).toList(), [
        'tx1',
        'tx2',
        'tx3',
        'tx4',
      ]);
      expect(merged.map((t) => t.txid).toSet().length, merged.length);
    });

    test('整页都是重复交易时列表不变（游标由调用方照常前进）', () {
      final existing = [_tx('only')];
      final merged = mergeLoadMorePage(existing, [_tx('only')]);
      expect(merged.map((t) => t.txid).toList(), ['only']);
      expect(identical(merged, existing), isFalse);
    });

    test('空现有列表直接收下整页', () {
      final page = [_tx('a'), _tx('b')];
      final merged = mergeLoadMorePage(<AddressTx>[], page);
      expect(merged.map((t) => t.txid).toList(), ['a', 'b']);
    });
  });

  group('mergeWithGapFill（历史断档补齐，老板 2026-12-19）', () {
    // 旧列表（用户已翻页）：old3(最新) → old1(最深)，游标 deepest
    List<AddressTx> oldList() => [_tx('old3'), _tx('old2'), _tx('old1')];

    test('首页已接上旧列表时不额外拉取，直接合并去重', () async {
      final fresh = AddressTxsPage(
        txs: [_tx('new2'), _tx('new1'), _tx('old3')], // 含旧 txid old3 = 接上
        nextCursor: 'c_new',
      );
      var fetchCalls = 0;
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          fetchCalls++;
          return AddressTxsPage(txs: []);
        },
      );
      expect(fetchCalls, 0);
      expect(result.txs.map((t) => t.txid).toList(),
          ['new2', 'new1', 'old3', 'old2', 'old1']);
    });

    test('首页断档时补齐中间交易直到接上旧列表', () async {
      // 首页只有 new3/new2（没含旧 txid），nextCursor=c1；
      // fetchMore(c1) 返回 new1 + old3 → 接上。中间 new1 本会丢失，现补齐。
      final fresh = AddressTxsPage(
        txs: [_tx('new3'), _tx('new2')],
        nextCursor: 'c1',
      );
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          expect(c, 'c1');
          return AddressTxsPage(txs: [_tx('new1'), _tx('old3')], nextCursor: 'c2');
        },
      );
      expect(result.txs.map((t) => t.txid).toList(),
          ['new3', 'new2', 'new1', 'old3', 'old2', 'old1']);
      expect(result.hasGap, isFalse); // 接上了，无断档
      expect(result.gapCursor, isNull);
    });

    test('断档跨多页才接上', () async {
      final fresh = AddressTxsPage(txs: [_tx('n5')], nextCursor: 'c1');
      var call = 0;
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          call++;
          if (c == 'c1') return AddressTxsPage(txs: [_tx('n4')], nextCursor: 'c2');
          if (c == 'c2') return AddressTxsPage(txs: [_tx('n3')], nextCursor: 'c3');
          return AddressTxsPage(txs: [_tx('n2'), _tx('old2')], nextCursor: 'c4');
        },
      );
      expect(call, 3);
      expect(result.txs.map((t) => t.txid).toList(),
          ['n5', 'n4', 'n3', 'n2', 'old2', 'old3', 'old1']);
    });

    test('拉到链头（游标 null）即停，不无限拉取', () async {
      final fresh = AddressTxsPage(txs: [_tx('n2')], nextCursor: 'c1');
      var call = 0;
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          call++;
          return AddressTxsPage(txs: [_tx('n1')], nextCursor: null);
        },
      );
      expect(call, 1); // 第二页 nextCursor=null，循环停
      expect(result.txs.map((t) => t.txid).toList(),
          ['n2', 'n1', 'old3', 'old2', 'old1']);
    });

    test('maxPages 上限：始终接不上也只拉上限页', () async {
      final fresh = AddressTxsPage(txs: [_tx('fresh')], nextCursor: 'c0');
      var call = 0;
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          call++;
          return AddressTxsPage(txs: [_tx('x$call')], nextCursor: 'c$call');
        },
        maxPages: 3,
      );
      expect(call, 3);
      // 旧列表仍保留在后（已翻页不丢）
      expect(result.txs.map((t) => t.txid).toList(),
          ['fresh', 'x1', 'x2', 'x3', 'old3', 'old2', 'old1']);
      // 拉满上限仍没接上，标记有断档，并带出继续拉的游标
      expect(result.hasGap, isTrue);
      expect(result.gapCursor, 'c3'); // 最后拉到的 nextCursor
    });

    test('游标卡住（重复页且游标不前进）也标 hasGap 并带出游标', () async {
      final fresh = AddressTxsPage(txs: [_tx('fresh')], nextCursor: 'c1');
      final merged = await mergeWithGapFill(
        fresh: fresh,
        previous: oldList(),
        fetchMore: (c) async {
          // 返回已在 fresh 的重复交易，且 nextCursor 原地不动 → stalled
          return AddressTxsPage(txs: [_tx('fresh')], nextCursor: 'c1');
        },
        maxPages: 5,
      );
      expect(merged.hasGap, isTrue);
      expect(merged.gapCursor, 'c1');
    });

    test('previous 为空直接返回首页，不拉取', () async {
      final fresh = AddressTxsPage(txs: [_tx('a')], nextCursor: 'c');
      final result = await mergeWithGapFill(
        fresh: fresh,
        previous: const [],
        fetchMore: (c) async => AddressTxsPage(txs: []),
      );
      expect(result.txs.map((t) => t.txid).toList(), ['a']);
    });
  });

  group('mergeGapPage（加载空缺按时间合并，老板 2026-12-19）', () {
    AddressTx txAt(String id, int time) => AddressTx(
          txid: id,
          confirmed: true,
          blockTime: time,
          isSent: false,
          peerAddress: 'peer-$id',
          amountText: '1',
          symbol: 'BTC',
        );

    test('新交易按 blockTime 插到正确位置（比头部旧、比尾部新）', () {
      // 现有：t100, t80, t60（新→旧）；新拉：t90, t70 → 应插到中间
      final existing = [txAt('a', 100), txAt('b', 80), txAt('c', 60)];
      final merged = mergeGapPage(existing, [txAt('x', 90), txAt('y', 70)]);
      expect(merged.map((t) => t.txid).toList(), ['a', 'x', 'b', 'y', 'c']);
    });

    test('重复 txid 被去重，不重复插入', () {
      final existing = [txAt('a', 100), txAt('b', 80)];
      final merged = mergeGapPage(existing, [txAt('b', 80), txAt('x', 90)]);
      expect(merged.map((t) => t.txid).toList(), ['a', 'x', 'b']);
    });

    test('空 txid 交易也按时间合并（不去重、不丢）', () {
      final existing = [txAt('a', 100)];
      final merged = mergeGapPage(existing, [txAt('', 90), txAt('', 80)]);
      expect(merged.map((t) => t.blockTime).toList(), [100, 90, 80]);
    });
  });

  group('parseTonComment（TON 备注，老板 2026-12-18）', () {
    // 真实链上 body（toncenter getTransactions 抓自测试网）
    const notification =
        'te6cckEBAgEAWgABZnNi0JwAAAAAAAAAAF6CHUsgCAGFS98Lq/cMhNSnkW7wAaHT/R7XzOOgZOb7XXKc5c7Y3wEARAAAAABjYW4gZGF3biBhZGQgY29tbWVudD8gZ3JhbSA5OTcH+JWh';
    const transfer =
        'te6cckEBAgEAfwABsA+KfqUAAAAAAAAAAF6CHUsgCADguAEfyHYDEzipzk7cJoY9UbOdrJbk1eJtvMzJYnaObQAwqXvhdX7hkJqU8i3eADQ6f6Pa+Zx0DJzfa65TnLnbG8YehIEBAEQAAAAAY2FuIGRhd24gYWRkIGNvbW1lbnQ/IGdyYW0gOTk3Nco5LA==';

    test('jetton notification 的 forward_payload 备注', () {
      expect(parseTonComment(notification), 'can dawn add comment? gram 997');
    });

    test('jetton transfer 的 forward_payload 备注', () {
      expect(parseTonComment(transfer), 'can dawn add comment? gram 997');
    });

    test('纯文本 comment（op=0 + UTF-8）', () {
      // 真实链上暂未抓到 op=0 样本，用 ton_dart 按 TL-B 构造
      final cell = beginCell()
          .storeUint(0, 32)
          .storeStringTail('你好 dawn')
          .endCell();
      expect(parseTonComment(cell.toBase64()), '你好 dawn');
    });

    test('无备注 / 非法 body 返回 null', () {
      expect(parseTonComment(null), isNull);
      expect(parseTonComment(''), isNull);
      expect(parseTonComment('garbage'), isNull);
    });
  });

  group('parseTonMsgComment（toncenter msg.dataText / msg.dataRaw 兼容，老板 2026-12-22）', () {
    test('msg.dataText：纯文本 comment 的 text 是 base64 UTF-8，不是 BOC', () {
      // 真实 toncenter getTransactions 样本（testnet 0QDCpe... 领水交易）
      final msg = <String, dynamic>{
        'msg_data': <String, dynamic>{
          '@type': 'msg.dataText',
          'text': 'aHR0cHM6Ly90Lm1lL3Rlc3RnaXZlcl90b25fYm90',
        },
        'message': 'https://t.me/testgiver_ton_bot',
      };
      expect(parseTonMsgComment(msg), 'https://t.me/testgiver_ton_bot');
    });

    test('msg.dataText：中文 UTF-8 备注', () {
      final msg = <String, dynamic>{
        'msg_data': <String, dynamic>{
          '@type': 'msg.dataText',
          'text': base64.encode(utf8.encode('测试中文备注')),
        },
      };
      expect(parseTonMsgComment(msg), '测试中文备注');
    });

    test('msg.dataText：text 非 base64 时退回 message 明文', () {
      final msg = <String, dynamic>{
        'msg_data': <String, dynamic>{
          '@type': 'msg.dataText',
          'text': 'plain text comment',
        },
        'message': 'plain text comment',
      };
      expect(parseTonMsgComment(msg), 'plain text comment');
    });

    test('msg.dataRaw / 旧版无 @type：body 仍走 BOC 解析', () {
      const notification =
          'te6cckEBAgEAWgABZnNi0JwAAAAAAAAAAF6CHUsgCAGFS98Lq/cMhNSnkW7wAaHT/R7XzOOgZOb7XXKc5c7Y3wEARAAAAABjYW4gZGF3biBhZGQgY29tbWVudD8gZ3JhbSA5OTcH+JWh';
      for (final type in ['msg.dataRaw', null]) {
        final msg = <String, dynamic>{
          'msg_data': <String, dynamic>{
            '@type': ?type,
            'body': notification,
          },
        };
        expect(parseTonMsgComment(msg), 'can dawn add comment? gram 997');
      }
    });

    test('无 msg_data / 空备注返回 null', () {
      expect(parseTonMsgComment(null), isNull);
      expect(parseTonMsgComment(<String, dynamic>{}), isNull);
      expect(
        parseTonMsgComment(<String, dynamic>{
          'msg_data': <String, dynamic>{'@type': 'msg.dataText', 'text': ''},
        }),
        isNull,
      );
    });
  });
}

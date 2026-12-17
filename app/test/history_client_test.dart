import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/btc_client.dart';
import 'package:dawn_wallet/wallet/history_client.dart';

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
}

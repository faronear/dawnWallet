// USD 估值口径回归（老板 2026-12-24 定稿）：
// 按币累积最近一次成功价；缺价 / 无报价 / 取价失败 / 余额不可解析时，
// 有历史估值就沿用并染红，没有历史估值就显示「$—」。
import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/price_provider.dart';
import 'package:dawn_wallet/wallet/usd_valuation.dart';

CoinPrice _price(String key, double usd) => CoinPrice(
      coinKey: key,
      symbol: 'X',
      usd: usd,
      updatedAt: DateTime.utc(2026, 12, 24),
      source: 'CoinGecko',
    );

void main() {
  group('UsdValuation', () {
    test(r'尚无历史估值时显示 $— 且不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 60000)});
      expect(valuation.textFor('ethereum', '2'), kUsdPricePending);
      expect(valuation.failedFor('ethereum', '2'), isFalse);
    });

    test('取到价且余额可解析时算出估值，正常状态不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', '2'), isFalse);
    });

    test('最新成功响应缺价 / 已无报价：沿用历史估值并染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 617.28),
        'ethereum': _price('ethereum', 3000),
      });
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.textFor('ethereum', '1'), r'$3,000.00');

      // 本轮只有 ethereum 返回价；bitcoin 沿用旧估值文本并翻红
      valuation.applyPrices({'ethereum': _price('ethereum', 3100)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', '2'), isTrue);
      expect(valuation.textFor('ethereum', '1'), r'$3,100.00');
      expect(valuation.failedFor('ethereum', '1'), isFalse);
    });

    test(r'取价失败：沿用历史估值并染红，无历史价的 $— 也染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      valuation.markFailure();
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', '2'), isTrue);
      expect(valuation.textFor('ethereum', '1'), kUsdPricePending);
      expect(valuation.failedFor('ethereum', '1'), isTrue);

      // 下次取价成功后恢复常态
      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 617.28),
        'ethereum': _price('ethereum', 3000),
      });
      expect(valuation.failedFor('bitcoin', '2'), isFalse);
      expect(valuation.textFor('ethereum', '1'), r'$3,000.00');
      expect(valuation.failedFor('ethereum', '1'), isFalse);
    });

    test(r'余额不可解析：有历史估值则沿用并染红，否则 $—', () {
      final valuation = UsdValuation();
      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 617.28),
        'ethereum': _price('ethereum', 3000),
      });
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      expect(valuation.textFor('bitcoin', 'bad'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', 'bad'), isTrue);
      expect(valuation.textFor('ethereum', 'bad'), kUsdPricePending);
      expect(valuation.failedFor('ethereum', 'bad'), isFalse);
    });

    test('余额 pending / null：整行不渲染且不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '...'), isNull);
      expect(valuation.failedFor('bitcoin', '...'), isFalse);
      expect(valuation.textFor('bitcoin', null), isNull);
      expect(valuation.failedFor('bitcoin', null), isFalse);
    });

    test('缺价币种恢复报价后回到正常估值且不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      valuation.applyPrices({});
      expect(valuation.failedFor('bitcoin', '2'), isTrue);

      valuation.applyPrices({'bitcoin': _price('bitcoin', 700)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,400.00');
      expect(valuation.failedFor('bitcoin', '2'), isFalse);
    });

    test(r'市场单价按量级格式化，无历史价显示 $—，失败时染红', () {
      final valuation = UsdValuation();
      expect(valuation.unitPriceTextFor('bitcoin'), kUsdPricePending);
      expect(valuation.unitPriceFailedFor('bitcoin'), isFalse);

      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 61728.5),
        'ton': _price('ton', 0.712644),
        'small': _price('small', 0.0001234),
      });
      expect(valuation.unitPriceTextFor('bitcoin'), r'$61,728.50');
      expect(valuation.unitPriceTextFor('ton'), r'$0.7126');
      expect(valuation.unitPriceTextFor('small'), r'$0.000123');
      expect(valuation.unitPriceFailedFor('bitcoin'), isFalse);

      valuation.markFailure();
      expect(valuation.unitPriceTextFor('bitcoin'), r'$61,728.50');
      expect(valuation.unitPriceFailedFor('bitcoin'), isTrue);
      expect(valuation.unitPriceTextFor('ethereum'), kUsdPricePending);
      expect(valuation.unitPriceFailedFor('ethereum'), isTrue);
    });

    test('切钱包重置估值文本：不沿用旧钱包金额，币价保留', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      valuation.resetForAccount();
      // 新钱包余额不可解析时不再沿用旧钱包估值
      expect(valuation.textFor('bitcoin', 'bad'), kUsdPricePending);
      // 新钱包余额就绪后直接用现有币价算出新估值
      expect(valuation.textFor('bitcoin', '3'), r'$1,851.84');
    });
  });
}

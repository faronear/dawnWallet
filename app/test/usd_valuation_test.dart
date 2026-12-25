// USD 估值口径回归（老板 2026-12-24 定稿，2026-12-25 修订）：
// 资产价在初次计算成功前不能计算就不显示；初次成功后按普遍规则显示最新价
// 或历史价，现价/余额任一为旧或失败即染红；现价/余额任一询价即呼吸。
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
    test(r'尚无历史估值时资产价不显示，单价显示 $— 且不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 60000)});
      expect(valuation.textFor('ethereum', '2'), isNull);
      expect(valuation.failedFor('ethereum', '2'), isFalse);
      expect(valuation.unitPriceTextFor('ethereum'), kUsdPricePending);
      expect(valuation.unitPriceFailedFor('ethereum'), isFalse);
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

    test(r'取价失败：沿用历史估值并染红，无历史价的资产价不显示、单价 $— 染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      valuation.markFailure();
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', '2'), isTrue);
      expect(valuation.textFor('ethereum', '1'), isNull);
      expect(valuation.unitPriceTextFor('ethereum'), kUsdPricePending);
      expect(valuation.unitPriceFailedFor('ethereum'), isTrue);

      // 下次取价成功后恢复常态
      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 617.28),
        'ethereum': _price('ethereum', 3000),
      });
      expect(valuation.failedFor('bitcoin', '2'), isFalse);
      expect(valuation.textFor('ethereum', '1'), r'$3,000.00');
      expect(valuation.failedFor('ethereum', '1'), isFalse);
    });

    test('余额不可解析：不渲染估值也不染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({
        'bitcoin': _price('bitcoin', 617.28),
        'ethereum': _price('ethereum', 3000),
      });
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      // 2026-12-25 修订：不缓存历史估值文本，余额不可解析就留空
      // （与跨账户不沿用旧钱包估值同一口径）
      expect(valuation.textFor('bitcoin', 'bad'), isNull);
      expect(valuation.failedFor('bitcoin', 'bad'), isFalse);
      expect(valuation.textFor('ethereum', 'bad'), isNull);
      expect(valuation.failedFor('ethereum', 'bad'), isFalse);
    });

    test('同一币不同抽屉余额在缺价/取价失败时各按自身余额重算，不串用', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.textFor('bitcoin', '5'), r'$3,086.40');

      // 本轮响应缺价：沿用旧单价并按当前余额重算，全部染红
      valuation.applyPrices({});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.textFor('bitcoin', '5'), r'$3,086.40');
      expect(valuation.textFor('bitcoin', '3'), r'$1,851.84');
      expect(valuation.failedFor('bitcoin', '3'), isTrue);

      // 取价失败同理，不串用其他抽屉的数字
      valuation.markFailure();
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.textFor('bitcoin', '5'), r'$3,086.40');
      expect(valuation.failedFor('bitcoin', '5'), isTrue);

      valuation.applyPrices({'bitcoin': _price('bitcoin', 700)});
      expect(valuation.textFor('bitcoin', '3'), r'$2,100.00');
      expect(valuation.failedFor('bitcoin', '3'), isFalse);
    });

    test('余额失败（旧余额）：资产价也染红', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');
      expect(valuation.failedFor('bitcoin', '2'), isFalse);
      expect(
        valuation.failedFor('bitcoin', '2', balanceFailed: true),
        isTrue,
      );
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

    test('询价中通知监听者，结束后再次通知', () {
      final valuation = UsdValuation();
      var notifications = 0;
      valuation.addListener(() => notifications++);
      valuation.setLoading(true);
      expect(valuation.loading, isTrue);
      valuation.setLoading(true);
      expect(notifications, 1);
      valuation.setLoading(false);
      expect(valuation.loading, isFalse);
      expect(notifications, 2);
    });

    test('切钱包重置估值文本：不沿用旧钱包金额，币价保留', () {
      final valuation = UsdValuation();
      valuation.applyPrices({'bitcoin': _price('bitcoin', 617.28)});
      expect(valuation.textFor('bitcoin', '2'), r'$1,234.56');

      valuation.resetForAccount();
      // 新钱包余额不可解析时不沿用旧钱包估值，资产价不显示
      expect(valuation.textFor('bitcoin', 'bad'), isNull);
      // 新钱包余额就绪后直接用现有币价算出新估值
      expect(valuation.textFor('bitcoin', '3'), r'$1,851.84');
    });
  });
}

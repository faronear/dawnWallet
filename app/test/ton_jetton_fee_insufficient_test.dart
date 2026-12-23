// TON jetton 手续费不足的判定与原生余额共享缓存（老板 2026-12-23）。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/coin_sheet.dart';
import 'package:dawn_wallet/wallet/coin_sheet_runtime_store.dart';

void main() {
  group('tonJettonFeeExceedsNativeBalance', () {
    test('原生余额 0 或低于押金+gas → 手续费不足', () {
      expect(tonJettonFeeExceedsNativeBalance(0, 0.05), isTrue);
      expect(tonJettonFeeExceedsNativeBalance(10000000, 0.05), isTrue); // 0.01 TON
      // 余额恰好等于押金 0.05 TON：还需留 ~0.0005 TON 付外层 gas
      expect(tonJettonFeeExceedsNativeBalance(50000000, 0.05), isTrue);
    });

    test('余额覆盖押金+gas → 足够；自定义高押金按当前档比', () {
      expect(tonJettonFeeExceedsNativeBalance(50500000, 0.05), isFalse);
      expect(tonJettonFeeExceedsNativeBalance(1000000000, 0.05), isFalse);
      expect(tonJettonFeeExceedsNativeBalance(100000000, 0.2), isTrue);
      expect(tonJettonFeeExceedsNativeBalance(200500000, 0.2), isFalse);
    });

    test('原生余额尚未查到时不误报', () {
      expect(tonJettonFeeExceedsNativeBalance(null, 0.05), isFalse);
    });
  });

  group('CoinSheetRuntimeStore 原生 TON 余额共享缓存', () {
    setUp(() => CoinSheetRuntimeStore.clearAll());

    test('按账户+owner 地址分键，原生 GRAM 与 jetton 弹层共享', () {
      final key = CoinSheetRuntimeStore.tonNativeBalanceKey('acc-1', 'UQowner');
      expect(key, 'acc-1|ton|UQowner');
      CoinSheetRuntimeStore.tonNativeBalanceNanoton[key] = 0;
      expect(
        CoinSheetRuntimeStore.tonNativeBalanceNanoton[
            CoinSheetRuntimeStore.tonNativeBalanceKey('acc-1', 'UQowner')],
        0,
      );
      expect(
        CoinSheetRuntimeStore.tonNativeBalanceNanoton[
            CoinSheetRuntimeStore.tonNativeBalanceKey('acc-1', 'UQother')],
        isNull,
      );
      expect(
        CoinSheetRuntimeStore.tonNativeBalanceNanoton[
            CoinSheetRuntimeStore.tonNativeBalanceKey('acc-2', 'UQowner')],
        isNull,
      );
    });

    test('clearAccount / clearAll 同步清理', () {
      CoinSheetRuntimeStore.tonNativeBalanceNanoton[
          CoinSheetRuntimeStore.tonNativeBalanceKey('acc-1', 'UQowner')] = 0;
      CoinSheetRuntimeStore.tonNativeBalanceNanoton[
          CoinSheetRuntimeStore.tonNativeBalanceKey('acc-2', 'UQowner')] = 1;
      CoinSheetRuntimeStore.clearAccount('acc-1');
      expect(CoinSheetRuntimeStore.tonNativeBalanceNanoton.length, 1);
      CoinSheetRuntimeStore.clearAll();
      expect(CoinSheetRuntimeStore.tonNativeBalanceNanoton, isEmpty);
    });
  });
}

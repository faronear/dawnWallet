// 观察地址（只读账户）识别、派生地址集与账户模型测试（2026-12-25）。
import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart';

import 'package:dawn_wallet/wallet/watch_address.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
  group('detectWatchAddress', () {
    test('EVM 地址归一化为 EIP-55 并可见全部 EVM 链', () {
      final info = detectWatchAddress(
        '0x1234567890abcdef1234567890abcdef12345678',
      );
      expect(info, isNotNull);
      expect(info!.chain, 'ethereum');
      expect(info.btcType, -1);
      expect(info.address, '0x1234567890AbcdEF1234567890aBcdef12345678');
      final derived = derivedForWatchAddress(info);
      expect(derived.displayAddress('ethereum'), info.address);
      expect(derived.displayAddress('polygon'), info.address);
      expect(derived.displayAddress('bitcoin'), isNull);
      expect(derived.displayAddress('ton'), isNull);
    });

    test('EVM 地址省略 0x 也识别，归一化结果与带 0x 一致', () {
      const bare = '1234567890abcdef1234567890abcdef12345678';
      final info = detectWatchAddress(bare);
      expect(info, isNotNull);
      expect(info!.chain, 'ethereum');
      expect(info.address, '0x1234567890AbcdEF1234567890aBcdef12345678');
      expect(
        info.address,
        detectWatchAddress('0x$bare')!.address,
      );
      final derived = derivedForWatchAddress(info);
      expect(derived.displayAddress('ethereum'), info.address);
      expect(derived.displayAddress('polygon'), info.address);
    });

    test('BTC 主网/测试网与四种格式识别', () {
      final cases = <String, (String chain, int type)>{
        '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa': ('bitcoin', 1),
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4': ('bitcoin', 0),
        '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy': ('bitcoin', 2),
        'tb1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva2lsqjug': ('bitcoin-testnet', 0),
      };
      cases.forEach((raw, expected) {
        final info = detectWatchAddress(raw);
        expect(info, isNotNull, reason: raw);
        expect(info!.chain, expected.$1, reason: raw);
        expect(info.btcType, expected.$2, reason: raw);
        final derived = derivedForWatchAddress(info);
        expect(derived.watchOnly, isTrue);
        expect(derived.watchBtcType, expected.$2);
        expect(derived.displayAddress(expected.$1), raw);
        if (expected.$1 == 'bitcoin') {
          expect(derived.displayAddress('bitcoin-testnet'), isNull);
        } else {
          expect(derived.displayAddress('bitcoin'), isNull);
        }
        expect(derived.displayAddress('ton'), isNull);
        expect(derived.displayAddress('ethereum'), isNull);
      });
    });

    test('bech32 全大写粘贴归一为小写，与小写形式等价（评审 2026-12-26 补修）',
        () {
      const lower = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
      const upper = 'BC1QW508D6QEJXTDG4Y5R3ZARVARY0C5XW7KV8F3T4';
      expect(isBech32Address(upper), isTrue);
      expect(isBech32Address(lower), isTrue);
      expect(isBech32Address('1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa'), isFalse);
      final fromLower = detectWatchAddress(lower);
      final fromUpper = detectWatchAddress(upper);
      expect(fromUpper, isNotNull);
      expect(fromUpper!.address, lower);
      expect(fromUpper.chain, fromLower!.chain);
      expect(fromUpper.btcType, fromLower.btcType);
      expect(
        derivedForWatchAddress(fromUpper).watchAddress,
        derivedForWatchAddress(fromLower).watchAddress,
      );

      const testnetLower = 'tb1qmxrw6qdh5g3ztfcwm0et5l8mvws4eva2lsqjug';
      final testnetUpper = detectWatchAddress(testnetLower.toUpperCase());
      expect(testnetUpper?.address, testnetLower);
      expect(testnetUpper?.chain, 'bitcoin-testnet');
    });

    test('TON friendly / raw 与测试网识别', () {
      const raw =
          '0:ff5dd59ebce46d61c64132c863d994e141789485f5577f9c4301f319021d0c3b';
      final friendly = TonAddress(raw)
          .toFriendly(bounceable: true, testOnly: false)
          .toString();
      final testnet = TonAddress(raw)
          .toFriendly(bounceable: true, testOnly: true)
          .toString();
      for (final entry in [friendly, raw]) {
        final info = detectWatchAddress(entry);
        expect(info, isNotNull, reason: entry);
        expect(info!.chain, 'ton');
        final derived = derivedForWatchAddress(info);
        expect(derived.displayAddress('ton'), contains('UQ'));
        expect(derived.watchAddress, derived.tonMainnetFriendly);
        expect(derived.tonV5MainnetBounce, isNotEmpty);
        expect(derived.tonRaw, raw);
        expect(derived.displayAddress('ton-testnet'), isNull);
      }
      final testInfo = detectWatchAddress(testnet);
      expect(testInfo?.chain, 'ton-testnet');
      expect(derivedForWatchAddress(testInfo!).displayAddress('ton-testnet'),
          isNotEmpty);
    });

    test('非法/空输入返回 null', () {
      for (final raw in [
        '',
        '  ',
        'not-an-address',
        '0x123',
        '1not-a-valid-btc-address',
      ]) {
        expect(detectWatchAddress(raw), isNull, reason: raw);
      }
    });
  });

  group('isWatchChainVisible', () {
    test('EVM 共用地址族，BTC/TON 主测网严格隔离', () {
      expect(isWatchChainVisible('polygon', 'ethereum'), isTrue);
      expect(isWatchChainVisible('sepolia', 'ethereum'), isTrue);
      expect(isWatchChainVisible('bitcoin', 'ethereum'), isFalse);
      expect(isWatchChainVisible('bitcoin', 'bitcoin'), isTrue);
      expect(isWatchChainVisible('bitcoin-testnet', 'bitcoin'), isFalse);
      expect(isWatchChainVisible('ton', 'ton-testnet'), isFalse);
      expect(isWatchChainVisible('ton', ''), isFalse);
    });
  });

  group('WalletAccount 观察账户序列化', () {
    test('watchOnly 字段与公开地址完整往返，助记词为空', () {
      const address = '0x1234567890AbcdEF1234567890aBcdef12345678';
      final account = WalletAccount(
        id: 'w1',
        name: 'Watch',
        mnemonic: '',
        nextIndex: 1,
        credentialType: credentialTypeWatchOnly,
        watchAddress: address,
        watchChain: 'ethereum',
      );
      expect(isWatchOnlyAccount(account), isTrue);
      final restored = WalletAccount.fromJson(account.toJson());
      expect(restored.watchAddress, address);
      expect(restored.watchChain, 'ethereum');
      expect(restored.mnemonic, '');
      expect(isWatchOnlyAccount(restored), isTrue);
    });
  });
}

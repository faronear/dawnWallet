// 收款地址合法性校验（老板 2026-12-25）：与发送路径共用解析，
// 纯本地 CPU；供转账表单实时联动 _canSend 与延迟标红。
import 'package:flutter_test/flutter_test.dart';
import 'package:ton_dart/ton_dart.dart';

import 'package:dawn_wallet/wallet/recipient_address.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';

const _eth = WalletCoin(
  chain: 'ethereum',
  symbol: 'ETH',
  name: 'Ethereum',
  custom: false,
);
const _btc = WalletCoin(
  chain: 'bitcoin',
  symbol: 'BTC',
  name: 'Bitcoin',
  custom: false,
  decimals: 8,
);
const _btcTestnet = WalletCoin(
  chain: 'bitcoin-testnet',
  symbol: 'TBTC',
  name: 'Bitcoin Testnet',
  custom: false,
  decimals: 8,
);
const _ton = WalletCoin(
  chain: 'ton',
  symbol: 'GRAM',
  name: 'Gram',
  custom: false,
  decimals: 9,
);

void main() {
  group('EVM', () {
    test('0x + 40 hex 合法', () {
      expect(
        isValidRecipientAddress(
          '0x1234567890abcdef1234567890ABCDEF12345678',
          _eth,
        ),
        isTrue,
      );
    });
    test('省略 0x 的 40 hex 同样合法（老板 2026-12-28）', () {
      expect(
        isValidRecipientAddress(
          '1234567890abcdef1234567890ABCDEF12345678',
          _eth,
        ),
        isTrue,
      );
    });
    test('空/长度不对/非 hex 均非法', () {
      for (final raw in [
        '',
        '0xabc',
        'abc',
        '0x1234567890abcdef1234567890abcdef1234567g',
        '1234567890abcdef1234567890abcdef1234567g',
      ]) {
        expect(isValidRecipientAddress(raw, _eth), isFalse, reason: raw);
      }
    });
  });

  group('TON', () {
    test('friendly 与 raw 均合法', () {
      const raw =
          '0:ff5dd59ebce46d61c64132c863d994e141789485f5577f9c4301f319021d0c3b';
      final friendly = TonAddress(raw)
          .toFriendly(bounceable: true, testOnly: false)
          .toString();
      expect(isValidRecipientAddress(friendly, _ton), isTrue);
      expect(isValidRecipientAddress(raw, _ton), isTrue);
    });
    test('乱码非法', () {
      expect(isValidRecipientAddress('not-a-ton-address', _ton), isFalse);
    });
  });

  group('BTC', () {
    test('主网 P2PKH / Bech32 合法', () {
      expect(
        isValidRecipientAddress('1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa', _btc),
        isTrue,
      );
      expect(
        isValidRecipientAddress(
          'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
          _btc,
        ),
        isTrue,
      );
    });
    test('主网地址填进测试网（网络不匹配）视为非法', () {
      expect(
        isValidRecipientAddress('1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa', _btcTestnet),
        isFalse,
      );
    });
    test('乱码非法', () {
      expect(isValidRecipientAddress('1not-a-valid-btc-address', _btc), isFalse);
    });
  });
}

// WalletConnect M1 归一化模型与纯函数单测（老板 2026-12-24）。
import 'package:flutter_test/flutter_test.dart';
import 'package:reown_walletkit/reown_walletkit.dart' show RequiredNamespace;

import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/walletconnect/wc_models.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

WalletAccount _account() => WalletAccount(
      id: 'acc-1',
      name: 'T',
      mnemonic: _mnemonic,
      nextIndex: 1,
      order: 0,
    );

void main() {
  group('parseWcUri', () {
    test('合法 wc: 配对 URI', () {
      const raw = 'wc:abc123@2?relay-protocol=irn&symKey=deadbeef';
      expect(parseWcUri(raw)?.scheme, 'wc');
      expect(parseWcUri(raw)?.queryParameters['symKey'], 'deadbeef');
    });

    test('非法 scheme / 缺 key 返回 null', () {
      expect(parseWcUri('https://example.com'), isNull);
      expect(parseWcUri('wc:abc123@2?relay-protocol=irn'), isNull);
      expect(parseWcUri(''), isNull);
    });
  });

  group('buildWcApproveNamespaces', () {
    test('只授予双方交集内的链/方法/事件与当前账户地址', () {
      final ns = buildWcApproveNamespaces(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1', 'eip155:999999'],
            methods: ['personal_sign', 'eth_sign', 'eth_sendTransaction'],
            events: ['chainChanged', 'unknownEvent'],
          ),
        },
        account: _account(),
      );
      expect(ns.containsKey('eip155'), isTrue);
      final eip155 = ns['eip155']!;
      expect(eip155.chains, ['eip155:1']);
      expect(eip155.methods, ['personal_sign', 'eth_sendTransaction']);
      expect(eip155.events, ['chainChanged']);
      expect(eip155.accounts, [
        'eip155:1:${wcEvmAddress(_account())}',
      ]);
    });

    test('没有支持的链或非 eip155 时不授予任何命名空间', () {
      final none = buildWcApproveNamespaces(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:999999'],
            methods: ['personal_sign'],
            events: ['chainChanged'],
          ),
        },
        account: _account(),
      );
      expect(none, isEmpty);

      final solana = buildWcApproveNamespaces(
        requiredNamespaces: {
          'solana': RequiredNamespace(
            chains: ['solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp'],
            methods: ['solana_signMessage'],
            events: [],
          ),
        },
        account: _account(),
      );
      expect(solana, isEmpty);
    });
  });

  test('wcChainForCoin 与支持链对齐', () {
    expect(wcChainForCoin(const WalletCoin(
      chain: 'ethereum', symbol: 'ETH', name: 'Ethereum', custom: false,
    ))?.caip2, 'eip155:1');
    expect(wcChainForCoin(const WalletCoin(
      chain: 'ton', symbol: 'GRAM', name: 'Gram', custom: false, decimals: 9,
    )), isNull);
  });
}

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

  group('wcParseProposalNamespaces', () {
    test('required 为空、请求全在 optional 时（demo.reown.com）仍能解析出链与方法', () {
      final parsed = wcParseProposalNamespaces(
        requiredNamespaces: const {},
        optionalNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1', 'eip155:137', 'eip155:42161'],
            methods: ['personal_sign', 'eth_sign', 'eth_sendTransaction'],
            events: ['chainChanged', 'accountsChanged'],
          ),
        },
      );
      expect(parsed.requiredChains, isEmpty);
      expect(parsed.chains, ['eip155:1', 'eip155:137', 'eip155:42161']);
      expect(parsed.methods, ['personal_sign', 'eth_sign', 'eth_sendTransaction']);
      expect(parsed.events, ['chainChanged', 'accountsChanged']);
      expect(parsed.hasNonEvmRequired, isFalse);
    });

    test('兼容 CAIP-25 链级 key 并识别非 eip155 required', () {
      final parsed = wcParseProposalNamespaces(
        requiredNamespaces: {
          'eip155:1': RequiredNamespace(methods: ['personal_sign'], events: []),
          'solana': RequiredNamespace(methods: [], events: []),
        },
      );
      expect(parsed.requiredChains, ['eip155:1']);
      expect(parsed.hasNonEvmRequired, isTrue);
    });
  });

  group('buildWcApproveNamespaces', () {
    test('required 为空时按 optional 交集授予链/方法/事件与当前账户地址', () {
      final ns = buildWcApproveNamespaces(
        requiredNamespaces: const {},
        optionalNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1', 'eip155:999999', 'eip155:137'],
            methods: ['personal_sign', 'eth_sign', 'eth_sendTransaction'],
            events: ['chainChanged', 'unknownEvent', 'accountsChanged'],
          ),
        },
        account: _account(),
      );
      expect(ns.containsKey('eip155'), isTrue);
      final eip155 = ns['eip155']!;
      expect(eip155.chains, ['eip155:1', 'eip155:137']);
      expect(eip155.methods, ['personal_sign', 'eth_sendTransaction']);
      expect(eip155.events, ['chainChanged', 'accountsChanged']);
      expect(eip155.accounts, [
        'eip155:1:${wcEvmAddress(_account())}',
        'eip155:137:${wcEvmAddress(_account())}',
      ]);
    });

    test('required 与 optional 取并集后交集，且 required 必须全部支持', () {
      final ns = buildWcApproveNamespaces(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1'],
            methods: ['personal_sign'],
            events: ['chainChanged'],
          ),
        },
        optionalNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1', 'eip155:137'],
            methods: ['personal_sign', 'eth_sendTransaction'],
            events: ['chainChanged', 'accountsChanged'],
          ),
        },
        account: _account(),
      );
      expect(ns['eip155']?.chains, ['eip155:1', 'eip155:137']);
      expect(ns['eip155']?.methods, ['personal_sign', 'eth_sendTransaction']);
      expect(ns['eip155']?.events, ['chainChanged', 'accountsChanged']);
    });

    test('required 含不支持的链/方法/事件或非 eip155 时不授予任何命名空间', () {
      final unsupportedChain = buildWcApproveNamespaces(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1', 'eip155:999999'],
            methods: ['personal_sign'],
            events: ['chainChanged'],
          ),
        },
        account: _account(),
      );
      expect(unsupportedChain, isEmpty);

      final unsupportedMethod = buildWcApproveNamespaces(
        requiredNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:1'],
            methods: ['personal_sign', 'eth_sign'],
            events: ['chainChanged'],
          ),
        },
        account: _account(),
      );
      expect(unsupportedMethod, isEmpty);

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

      final noSupportedChain = buildWcApproveNamespaces(
        requiredNamespaces: const {},
        optionalNamespaces: {
          'eip155': RequiredNamespace(
            chains: ['eip155:999999'],
            methods: ['personal_sign'],
            events: ['chainChanged'],
          ),
        },
        account: _account(),
      );
      expect(noSupportedChain, isEmpty);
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

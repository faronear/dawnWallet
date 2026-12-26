// WalletConnect M1 归一化模型与纯函数单测（老板 2026-12-24）。
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:reown_walletkit/reown_walletkit.dart' show RequiredNamespace;

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/walletconnect/wc_models.dart';
import 'package:dawn_wallet/walletconnect/wc_request_models.dart';
import 'package:dawn_wallet/walletconnect/wc_service.dart';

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

  group('wcSessionEvmAddresses', () {
    test('按会话 CAIP-10 账户去重 EVM 地址，保留大小写与顺序', () {
      expect(
        wcSessionEvmAddresses([
          'eip155:1:0xAbCd000000000000000000000000000000000001',
          'eip155:137:0xAbCd000000000000000000000000000000000001',
          'eip155:1:0x1234000000000000000000000000000000000002',
          'solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp:So111',
        ]),
        [
          '0xAbCd000000000000000000000000000000000001',
          '0x1234000000000000000000000000000000000002',
        ],
      );
    });
  });

  group('wcCurrentAccount', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'faronear.dawn.test',
        version: '0.0.0',
        buildNumber: '1',
        buildSignature: 'test',
      );
      FlutterSecureStorage.setMockInitialValues({});
      WalletStore.clearInMemory();
      LocalDatabase.shared = LocalDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async => LocalDatabase.shared.close());

    test('切到另一个钱包后返回当前钱包，而非固定账户列表第一个', () async {
      final second = WalletAccount(
        id: 'acc-2',
        name: 'B',
        mnemonic:
            'legal winner thank year wave sausage worth useful legal winner thank yellow',
        nextIndex: 1,
        order: 1,
      );
      await WalletStore.saveAccount(_account());
      await WalletStore.saveAccount(second);

      await WalletCoinStore.saveLastAccountId('acc-2');
      expect((await wcCurrentAccount())?.id, 'acc-2');

      await WalletCoinStore.saveLastAccountId('acc-1');
      expect((await wcCurrentAccount())?.id, 'acc-1');
    });

    test('上次钱包 id 不存在时回退第一个账户', () async {
      await WalletStore.saveAccount(_account());
      await WalletCoinStore.saveLastAccountId('deleted-acc');
      expect((await wcCurrentAccount())?.id, 'acc-1');
    });

    test('请求按所属会话绑定地址自动选账户，不受当前所选钱包影响', () async {
      final second = WalletAccount(
        id: 'acc-2',
        name: 'B',
        mnemonic:
            'legal winner thank year wave sausage worth useful legal winner thank yellow',
        nextIndex: 1,
        order: 1,
      );
      await WalletStore.saveAccount(_account());
      await WalletStore.saveAccount(second);
      await WalletCoinStore.saveLastAccountId('acc-1');

      WcService.instance.sessions.value = [
        WcSessionInfo(
          topic: 'topic-dapp2',
          name: 'Dapp2',
          url: '',
          icons: const [],
          chains: const ['eip155:1'],
          accounts: ['eip155:1:${wcEvmAddress(second)}'],
          expiry: 0,
        ),
      ];
      addTearDown(() => WcService.instance.sessions.value = const []);

      WcRequestInfo request(String topic) => WcRequestInfo(
            id: 1,
            topic: topic,
            chainId: 'eip155:1',
            method: 'personal_sign',
            dappName: 'Demo',
            dappUrl: '',
            messageHex: '6869',
          );

      expect((await WcService.instance.resolveRequestAccount(request('topic-dapp2')))?.id,
          'acc-2');
      // 会话已失效时回退当前钱包
      expect((await WcService.instance.resolveRequestAccount(request('stale-topic')))?.id,
          'acc-1');
      // 地址反查大小写不敏感；未知地址返回 null
      expect(
          (await wcAccountForAddress(wcEvmAddress(second).toUpperCase()))?.id,
          'acc-2');
      expect(await wcAccountForAddress('0x${'0' * 40}'), isNull);
    });

    test('观察账户被排除在 WalletConnect 签名路径之外', () async {
      const watchAddress = '0x1234567890AbcdEF1234567890aBcdef12345678';
      final watch = WalletAccount(
        id: 'watch-1',
        name: 'Watch',
        mnemonic: '',
        nextIndex: 1,
        credentialType: credentialTypeWatchOnly,
        watchAddress: watchAddress,
        watchChain: 'ethereum',
      );
      await WalletStore.saveAccount(_account());
      await WalletStore.saveAccount(watch);
      await WalletCoinStore.saveLastAccountId('watch-1');

      // 当前停在观察账户时，WC 回退到可签名账户
      expect((await wcCurrentAccount())?.id, 'acc-1');
      // 即使按观察地址反查，也不会把它当成可签名账户
      expect(await wcAccountForAddress(watchAddress), isNull);
      expect(() => wcEvmWallet(watch), throwsStateError);
    });
  });

  test('wcChainForCoin 与支持链对齐', () {
    expect(wcChainForCoin(const WalletCoin(
      chain: 'ethereum', symbol: 'ETH', name: 'Ethereum', custom: false,
    ))?.caip2, 'eip155:1');
    expect(wcChainForCoin(const WalletCoin(
      chain: 'bsc', symbol: 'BNB', name: 'BNB Smart Chain', custom: false,
    ))?.caip2, 'eip155:56');
    expect(wcChainForCaip2('eip155:56')?.coinKey, 'bsc');
    expect(wcChainForCoin(const WalletCoin(
      chain: 'ton', symbol: 'GRAM', name: 'Gram', custom: false, decimals: 9,
    )), isNull);
  });
}

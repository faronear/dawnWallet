// 链→网络唯一真相的守门测试（2026-12-13）：所有内置币种的链都必须在
// chainNetwork 表里登记，新增测试链漏登记时要在这里爆掉，而不是悄悄按主网跑。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/cmc_price_provider.dart' show cmcIdFor;
import 'package:dawn_wallet/wallet/coingecko_price_provider.dart'
    show coinGeckoIdFor;
import 'package:dawn_wallet/wallet/coin_sheet.dart'
    show explorerAddressUrl, explorerTxUrl;
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart' show DerivedAddressSet;
import 'package:dawn_wallet/walletconnect/wc_models.dart' show wcChainForCoin;

void main() {
  test('内置币种的链都在 chainNetwork 表里（不漏登记）', () {
    for (final coin in WalletCoinStore.builtinCoins) {
      expect(
        chainNetworkOrNull(coin.chain),
        isNotNull,
        reason: '链 ${coin.chain} 未登记网络',
      );
    }
  });

  test('测试网判定与 UI 徽标同源', () {
    expect(isTestnetChain('sepolia'), isTrue);
    expect(isTestnetChain('polygon-amoy'), isTrue);
    expect(isTestnetChain('ton-testnet'), isTrue);
    expect(isTestnetChain('bitcoin-testnet'), isTrue);
    expect(isTestnetChain('ethereum'), isFalse);
    expect(isTestnetChain('bitcoin'), isFalse);
    expect(isTestnetChain('polygon'), isFalse);
    expect(isTestnetChain('bsc'), isFalse);
    expect(isTestnetChain('ton'), isFalse);
    expect(isEvmChain('bsc'), isTrue);
    expect(chainDisplayName('bsc'), 'BNB Smart Chain');
    expect(nativeFeeSymbolForChain('bsc'), 'BNB');
    for (final coin in WalletCoinStore.builtinCoins) {
      expect(coin.isTestnet, isTestnetChain(coin.chain), reason: coin.chain);
    }
  });

  test('每个内置主网原生币都有取价/地址/浏览器/WC 映射（新增链守门）', () {
    for (final coin in WalletCoinStore.builtinCoins.where(
      (c) => c.contractAddress == null && !c.isTestnet,
    )) {
      expect(cmcIdFor(coin), isNotNull, reason: '${coin.chain} 缺 CMC 映射');
      expect(coinGeckoIdFor(coin), isNotNull,
          reason: '${coin.chain} 缺 CoinGecko 映射');
      expect(DerivedAddressSet.supportsChain(coin.chain), isTrue,
          reason: '${coin.chain} 缺展示地址');
      expect(explorerTxUrl(coin.chain, '0xabc'), isNotNull,
          reason: '${coin.chain} 缺浏览器交易页');
      expect(explorerAddressUrl(coin.chain, '0xabc'), isNotNull,
          reason: '${coin.chain} 缺浏览器地址页');
      if (isEvmChain(coin.chain)) {
        expect(wcChainForCoin(coin), isNotNull,
            reason: '${coin.chain} 缺 WC 链映射');
      }
    }
  });

  test('未登记的链按主网（与 rpcClientForChain 默认一致）', () {
    expect(chainNetwork('unknown-chain'), ChainNetwork.mainnet);
    expect(isTestnetChain('unknown-chain'), isFalse);
    expect(chainNetworkOrNull('unknown-chain'), isNull);
  });
}

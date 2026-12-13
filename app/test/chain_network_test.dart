// 链→网络唯一真相的守门测试（2026-12-13）：所有内置币种的链都必须在
// chainNetwork 表里登记，新增测试链漏登记时要在这里爆掉，而不是悄悄按主网跑。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/wallet_coin_store.dart';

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
    expect(isTestnetChain('ton'), isFalse);
    for (final coin in WalletCoinStore.builtinCoins) {
      expect(coin.isTestnet, isTestnetChain(coin.chain), reason: coin.chain);
    }
  });

  test('未登记的链按主网（与 rpcClientForChain 默认一致）', () {
    expect(chainNetwork('unknown-chain'), ChainNetwork.mainnet);
    expect(isTestnetChain('unknown-chain'), isFalse);
    expect(chainNetworkOrNull('unknown-chain'), isNull);
  });
}

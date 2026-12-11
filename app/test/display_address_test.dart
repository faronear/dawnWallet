import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

/// 币种卡片地址行（deriveDisplayAddress）：每链只取一种最通用写法。
/// 期望值一律与底层派生函数对齐，避免重复维护已知向量（向量本身在
/// wallet_core_test / btc_derive_test / ton_derive_test 里钉死）。
void main() {
  const mnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  test('EVM 系（含测试网/合约代币宿主链）→ EIP-55 0x 地址', () {
    final eth = deriveEthereumAddress(mnemonic, index: 0);
    expect(eth, startsWith('0x'));
    for (final chain in ['ethereum', 'sepolia', 'polygon', 'polygon-amoy']) {
      expect(deriveDisplayAddress(chain, mnemonic), eth, reason: chain);
    }
  });

  test('BTC → legacy 1... 地址', () {
    final btc = deriveBtcAddress(mnemonic, index: 0);
    expect(deriveDisplayAddress('bitcoin', mnemonic), btc.legacyAddress);
    expect(deriveDisplayAddress('bitcoin', mnemonic), startsWith('1'));
  });

  test('TON → V5R1 raw 0:<64 hex>（主网/测试网各自哈希）', () {
    final ton = deriveTonAddress(mnemonic, index: 0);
    final mainnet = deriveDisplayAddress('ton', mnemonic);
    final testnet = deriveDisplayAddress('ton-testnet', mnemonic);
    expect(mainnet, ton.v5.rawAddress);
    expect(testnet, ton.v5.testnetRawAddress);
    expect(mainnet, matches(r'^0:[0-9a-f]{64}$'));
    expect(testnet, matches(r'^0:[0-9a-f]{64}$'));
    // V5 的 networkGlobalId 进 StateInit：主网/测试网是不同账户哈希
    expect(mainnet, isNot(testnet));
  });

  test('未上线的链 → null（卡片不显示地址行）', () {
    expect(deriveDisplayAddress('solana', mnemonic), isNull);
    expect(deriveDisplayAddress('', mnemonic), isNull);
  });
}

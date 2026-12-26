import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';

/// 币种卡片地址行（DerivedAddressSet.displayAddress）：每链只取一种最通用写法。
/// 期望值一律与底层派生函数对齐，避免重复维护已知向量（向量本身在
/// wallet_core_test / btc_derive_test / ton_derive_test 里钉死）。
void main() {
  const mnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
  late final DerivedAddressSet set = deriveAllAddresses(mnemonic);

  test('EVM 系（含测试网/合约代币宿主链）→ EIP-55 0x 地址', () {
    final eth = deriveEthereumAddress(mnemonic, index: 0);
    expect(eth, startsWith('0x'));
    for (final chain in ['ethereum', 'sepolia', 'polygon', 'polygon-amoy', 'bsc']) {
      expect(set.displayAddress(chain), eth, reason: chain);
    }
  });

  test('BTC → 默认显示 SegWit bc1...（legacy 仍在弹层标签可查）', () {
    final btc = deriveBtcAddress(mnemonic, index: 0);
    expect(set.displayAddress('bitcoin'), btc.segwitAddress);
    expect(set.displayAddress('bitcoin'), startsWith('bc1'));
  });

  test('BTC 测试网 → 显示 tb1...（主网地址不可拿去查测试网）', () {
    final btc = deriveBtcAddress(mnemonic, index: 0);
    expect(set.displayAddress('bitcoin-testnet'), btc.testnetSegwitAddress);
    expect(set.displayAddress('bitcoin-testnet'), startsWith('tb1'));
    expect(
      set.displayAddress('bitcoin-testnet'),
      isNot(set.displayAddress('bitcoin')),
    );
  });

  test('TON → friendly non-bounceable UQ...（主网/测试网各自哈希）', () {
    final ton = deriveTonAddress(mnemonic, index: 0);
    final mainnet = set.displayAddress('ton');
    final testnet = set.displayAddress('ton-testnet');
    // 老板 2026-12-17：displayAddress 从 raw 0:<hex> 统一成 friendly
    // non-bounceable（与币种弹层默认选中写法一致）
    expect(mainnet, ton.v5.mainnetAddress);
    expect(testnet, ton.v5.testnetAddress);
    expect(mainnet, matches(r'^UQ[0-9A-Za-z_-]+$'));
    expect(testnet, matches(r'^0Q[0-9A-Za-z_-]+$'));
    // V5 的 networkGlobalId 进 StateInit：主网/测试网是不同账户哈希
    expect(mainnet, isNot(testnet));
  });

  test('Solana 主网/Devnet → 同一个 base58 Ed25519 公钥地址', () {
    final solana = deriveSolanaAddress(mnemonic);
    expect(solana, matches(r'^[1-9A-HJ-NP-Za-km-z]{32,44}$'));
    expect(set.displayAddress('solana'), solana);
    expect(set.displayAddress('solana-devnet'), solana);
  });

  test('未上线的链 → null（卡片不显示地址行）', () {
    expect(set.displayAddress('unknown-chain'), isNull);
    expect(set.displayAddress(''), isNull);
    expect(DerivedAddressSet.supportsChain('unknown-chain'), isFalse);
    for (final chain in [
      'ethereum',
      'bitcoin',
      'ton',
      'ton-testnet',
      'solana',
      'solana-devnet',
    ]) {
      expect(DerivedAddressSet.supportsChain(chain), isTrue, reason: chain);
    }
  });

  test('私钥账户：EVM/BTC 正常展示，TON 一律 null', () {
    final keyHex = '11' * 32;
    final privateSet = deriveAllAddresses(keyHex, privateKey: true);
    expect(privateSet.evm, startsWith('0x'));
    expect(privateSet.btcSegwit, startsWith('bc1'));
    for (final chain in ['ethereum', 'sepolia', 'polygon', 'polygon-amoy', 'bsc']) {
      expect(privateSet.displayAddress(chain), privateSet.evm, reason: chain);
    }
    expect(privateSet.displayAddress('bitcoin'), privateSet.btcSegwit);
    expect(privateSet.displayAddress('ton'), isNull);
    expect(privateSet.displayAddress('ton-testnet'), isNull);
    expect(privateSet.displayAddress('solana'), isNull);
    expect(privateSet.displayAddress('solana-devnet'), isNull);
  });
}

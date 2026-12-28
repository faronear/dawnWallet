/// 观察地址（只读账户）的识别与地址集构造（2026-12-25）。
///
/// 纯本地解析，不碰密钥与网络：把用户粘贴的公开地址自动识别为
/// EVM / BTC / TON 及主测网，构造与派生账户同形的 [DerivedAddressSet]，
/// 让余额、历史、取价与 USD 估值完全复用既有地址驱动链路。
library;

import 'package:ton_dart/ton_dart.dart' show TonAddress;
import 'package:wallet/wallet.dart' show EthereumAddress;

import 'btc_client.dart' show isValidBtcRecipient;
import 'solana_core.dart' show isValidSolanaAddress;
import 'wallet_core.dart'
    show BtcWallet, DerivedAddressSet, TonAddressSet, TonWallet;

/// 一条已识别的观察地址。
typedef WatchAddressInfo = ({String address, String chain, int btcType});

/// 自动识别观察地址；无法识别返回 null。
///
/// - EVM：40 位 hex（`0x` 前缀可选，老板 2026-12-28），归一化为带 `0x`
///   的 EIP-55，可见全部 EVM 链；
/// - BTC：按主网/测试网分别校验，确定网络与地址格式（0=SegWit 1=Legacy
///   2=P2SH 3=Taproot），只跟踪所属那条链；
/// - TON：friendly（UQ/EQ/0Q/kQ）或 raw（`0:<hex>`），由 `isTestOnly` 判主测网。
WatchAddressInfo? detectWatchAddress(String raw) {
  final address = raw.trim();
  if (address.isEmpty) return null;
  if (RegExp(r'^(?:0x)?[0-9a-fA-F]{40}$').hasMatch(address)) {
    try {
      // wallet 包 toString() 返回 EIP-55 但不带 0x（与 wallet_core.dart 同口径）
      final prefixed = address.startsWith('0x') ? address : '0x$address';
      final hex = EthereumAddress.fromHex(prefixed).toString();
      return (
        address: hex.startsWith('0x') ? hex : '0x$hex',
        chain: 'ethereum',
        btcType: -1,
      );
    } catch (_) {
      return null;
    }
  }
  for (final (chain, testnet) in const [
    ('bitcoin', false),
    ('bitcoin-testnet', true),
  ]) {
    if (!isValidBtcRecipient(address, testnet: testnet)) continue;
    final btcType = _detectBtcAddressType(address, testnet: testnet);
    if (btcType >= 0) {
      return (
        // bech32（bc1/tb1）大小写不敏感：统一小写归一，重复检测与持久化同形
        address: isBech32Address(address) ? address.toLowerCase() : address,
        chain: chain,
        btcType: btcType,
      );
    }
    // BTC 校验通过但格式未知（如未覆盖的 witness 版本）：直接判不可识别，
    // 不落入 TON 解析分支依赖其抛错兜底（评审 2026-12-26）
    return null;
  }
  try {
    final parsed = TonAddress(address);
    return (
      address: address,
      chain: parsed.isTestOnly ? 'ton-testnet' : 'ton',
      btcType: -1,
    );
  } catch (_) {
    // Solana：base58 解码恰好 32 字节（与 BTC 25 字节 base58check 不冲突）。
    // 与 EVM 观察地址同理，主网/Devnet 公钥同形，统一归到主网 solana。
    return isValidSolanaAddress(address)
        ? (address: address, chain: 'solana', btcType: -1)
        : null;
  }
}

/// 是否 bech32 地址（bc1/tb1 前缀，大小写不敏感；bech32 标准允许全大写）。
bool isBech32Address(String address) {
  final lower = address.toLowerCase();
  return lower.startsWith('bc1') || lower.startsWith('tb1');
}

/// 已通过 [isValidBtcRecipient] 校验后，按前缀判定具体地址格式。
int _detectBtcAddressType(String address, {required bool testnet}) {
  final lower = address.toLowerCase();
  if (lower.startsWith('bc1p') || lower.startsWith('tb1p')) return 3;
  if (lower.startsWith('bc1q') || lower.startsWith('tb1q')) return 0;
  if (testnet) {
    if (lower.startsWith('m') || lower.startsWith('n')) return 1;
    if (lower.startsWith('2')) return 2;
  } else {
    if (lower.startsWith('1')) return 1;
    if (lower.startsWith('3')) return 2;
  }
  return -1;
}

/// 由识别结果构造观察账户的派生地址集：只填导入地址对应的字段，
/// 其余留空串；[DerivedAddressSet.displayAddress] 按 watchChain 过滤。
DerivedAddressSet derivedForWatchAddress(WatchAddressInfo info) {
  final address = info.address;
  final chain = info.chain;
  final btcType = info.btcType;
  if (btcType >= 0) {
    final testnet = chain == 'bitcoin-testnet';
    return DerivedAddressSet(
      evm: '',
      btcLegacy: !testnet && btcType == 1 ? address : '',
      btcSegwit: !testnet && btcType == 0 ? address : '',
      btcP2sh: !testnet && btcType == 2 ? address : '',
      btcTaproot: !testnet && btcType == 3 ? address : '',
      btcTestnetLegacy: testnet && btcType == 1 ? address : '',
      btcTestnetSegwit: testnet && btcType == 0 ? address : '',
      btcTestnetP2sh: testnet && btcType == 2 ? address : '',
      btcTestnetTaproot: testnet && btcType == 3 ? address : '',
      tonRaw: '',
      tonTestnetRaw: '',
      tonMainnetFriendly: '',
      tonTestnetFriendly: '',
      watchOnly: true,
      watchChain: chain,
      watchAddress: address,
      watchBtcType: btcType,
      solana: chain == 'solana' ? address : '',
    );
  }
  if (chain == 'ton' || chain == 'ton-testnet') {
    final parsed = TonAddress(address);
    final raw = parsed.toRawAddress();
    final nonBounce = parsed.isFriendly
        ? TonAddress(address, ovverideBounceable: false).toString()
        : TonAddress(raw, ovverideBounceableOnRawAddress: false).toString();
    final bounce = parsed.isFriendly
        ? TonAddress(address, ovverideBounceable: true).toString()
        : TonAddress(raw, ovverideBounceableOnRawAddress: true).toString();
    final testnet = chain == 'ton-testnet';
    return DerivedAddressSet(
      evm: '',
      btcLegacy: '',
      btcSegwit: '',
      btcTestnetLegacy: '',
      btcTestnetSegwit: '',
      tonRaw: testnet ? '' : raw,
      tonTestnetRaw: testnet ? raw : '',
      tonMainnetFriendly: testnet ? '' : nonBounce,
      tonTestnetFriendly: testnet ? nonBounce : '',
      tonV5Mainnet: testnet ? '' : nonBounce,
      tonV5MainnetBounce: testnet ? '' : bounce,
      tonV5Testnet: testnet ? nonBounce : '',
      tonV5TestnetBounce: testnet ? bounce : '',
      tonV4Mainnet: testnet ? '' : nonBounce,
      tonV4MainnetBounce: testnet ? '' : bounce,
      tonV4Testnet: testnet ? nonBounce : '',
      tonV4TestnetBounce: testnet ? bounce : '',
      watchOnly: true,
      watchChain: chain,
      watchAddress: nonBounce,
      solana: chain == 'solana' ? address : '',
    );
  }
  return DerivedAddressSet(
    evm: address,
    btcLegacy: '',
    btcSegwit: '',
    btcTestnetLegacy: '',
    btcTestnetSegwit: '',
    tonRaw: '',
    tonTestnetRaw: '',
    tonMainnetFriendly: '',
    tonTestnetFriendly: '',
    watchOnly: true,
    watchChain: chain,
    watchAddress: address,
    solana: chain == 'solana' ? address : '',
  );
}

/// 观察账户在币种弹层里复用的 BTC 地址组：所有格式都指向同一个导入地址
/// （格式选择器对观察账户隐藏，不会真的切到另一种脚本类型）。
BtcWallet btcWalletForWatch(String address) => BtcWallet(
      legacyAddress: address,
      segwitAddress: address,
      p2shAddress: address,
      taprootAddress: address,
      testnetLegacyAddress: address,
      testnetSegwitAddress: address,
      testnetP2shAddress: address,
      testnetTaprootAddress: address,
      index: 0,
    );

/// 观察账户在币种弹层里复用的 TON 地址组：V5/V4 都指向同一个导入地址
/// （版本选择器对观察账户隐藏）。
TonWallet tonWalletForWatch(
  String nonBounce,
  String bounce,
  String raw,
) {
  final set = TonAddressSet(
    rawAddress: raw,
    testnetRawAddress: raw,
    mainnetAddress: nonBounce,
    mainnetBounceableAddress: bounce,
    testnetAddress: nonBounce,
    testnetBounceableAddress: bounce,
  );
  return TonWallet(v5: set, v4: set, index: 0);
}

// WalletStore 账户持久化回归：单字段更新（copyWith 改名/排序）必须保留其余
// 字段（order/助记词/派生缓存等）——曾因手写整包漏 order 把排序重置成 0
// （设置弹层 _saveHidden 漏字段，老板 2026-12-08）。
// 2026-12-12：hiddenCoins 已全局化（见 wallet_coin_store），不再随账户走，
// 本测试改盯 copyWith 的保字段语义——正是改名/排序路径依赖的行为。
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
  const mnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  setUp(() {
    // SecureStore 前缀取自 PackageInfo（bundle id）——普通 test 里连 binding
    // 都没初始化，先 ensureInitialized 再给 mock，否则 fromPlatform 直接抛错。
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
  });

  test('copyWith 改名保留 order / 助记词 / 派生缓存等其余字段', () async {
    const derived = DerivedAddressSet(
      evm: '0xevm',
      btcLegacy: '1legacy',
      btcSegwit: 'bc1segwit',
    btcTestnetLegacy: 'mtestnetlegacy',
    btcTestnetSegwit: 'tb1testnetsegwit',
      tonRaw: '0:tonraw',
      tonTestnetRaw: '0:tonrawtest',
      tonMainnetFriendly: 'UQmain',
      tonTestnetFriendly: 'UQtest',
    );
    await WalletStore.saveAccount(WalletAccount(
      id: 'acc-1',
      name: '主账户',
      mnemonic: mnemonic,
      nextIndex: 2,
      order: 5,
      derivedAddresses: derived,
      derivedFingerprint: WalletStore.derivedFingerprint(mnemonic, ''),
    ));

    // 改名路径（资产页 _renameAccount）：只覆盖 name，其余原样带上
    final account = (await WalletStore.loadAccounts())['acc-1']!;
    await WalletStore.saveAccount(account.copyWith(name: '新名'));

    final saved = (await WalletStore.loadAccounts())['acc-1']!;
    expect(saved.name, '新名');
    expect(saved.order, 5);
    expect(saved.nextIndex, 2);
    expect(saved.mnemonic, mnemonic);
    expect(saved.derivedAddresses?.evm, '0xevm');
    expect(saved.derivedFingerprint, WalletStore.derivedFingerprint(mnemonic, ''));
  });

  test('私钥账户格式随账户 round-trip，copyWith 不丢', () async {
    final keyHex = '11' * 32;
    await WalletStore.saveAccount(WalletAccount(
      id: 'pk-1',
      name: '私钥账户',
      mnemonic: keyHex,
      nextIndex: 1,
      credentialType: credentialTypePrivateKey,
    ));
    final loaded = (await WalletStore.loadAccounts())['pk-1']!;
    expect(isPrivateKeyAccount(loaded), isTrue);
    expect(loaded.mnemonic, keyHex);
    final renamed = loaded.copyWith(name: '改名');
    expect(isPrivateKeyAccount(renamed), isTrue);
    expect(renamed.mnemonic, keyHex);
  });

  test('旧 JSON 键 mnemonicFormat 可无损读为新 credentialType', () {
    final legacy = WalletAccount.fromJson({
      'id': 'legacy-1',
      'name': '老账户',
      'mnemonic': mnemonic,
      'nextIndex': 0,
      'mnemonicFormat': credentialTypeTonNative,
    });
    expect(legacy.credentialType, credentialTypeTonNative);
    expect(legacy.toJson()['credentialType'], credentialTypeTonNative);
    expect(legacy.toJson().containsKey('mnemonicFormat'), isFalse);
  });
}

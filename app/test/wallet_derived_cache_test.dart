// 派生地址缓存持久化回归（2026-12-12）：地址算一次后长期存进账户 JSON，
// 每次开 app 不再重算；指纹变化即作废；copyWith 不得丢缓存（改名/排序路径）。
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
  const mnemonic =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  final set = DerivedAddressSet(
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
  });

  test('派生地址随账户落库，清内存后重载仍在', () async {
    await WalletStore.saveAccount(WalletAccount(
      id: 'acc-1',
      name: '主账户',
      mnemonic: mnemonic,
      nextIndex: 0,
      derivedAddresses: set,
      derivedFingerprint: WalletStore.derivedFingerprint(mnemonic, ''),
    ));

    WalletStore.clearInMemory(); // 模拟重开 app：内存缓存全丢
    final loaded = (await WalletStore.loadAccounts())['acc-1']!;
    expect(loaded.derivedAddresses?.evm, '0xevm');
    expect(loaded.derivedAddresses?.btcSegwit, 'bc1segwit');
    expect(loaded.derivedAddresses?.tonTestnetFriendly, 'UQtest');
    expect(
      loaded.derivedFingerprint,
      WalletStore.derivedFingerprint(mnemonic, ''),
    );
  });

  test('指纹随助记词/passphrase 变化，旧缓存可被识别为失效', () async {
    final base = WalletStore.derivedFingerprint(mnemonic, '');
    expect(WalletStore.derivedFingerprint(mnemonic, ''), base);
    expect(
      WalletStore.derivedFingerprint(mnemonic, 'passphrase'),
      isNot(base),
    );
    expect(
      WalletStore.derivedFingerprint('$mnemonic extra', ''),
      isNot(base),
    );
  });

  test('copyWith 改 name / order 不丢派生缓存', () async {
    final account = WalletAccount(
      id: 'acc-2',
      name: '旧名',
      mnemonic: mnemonic,
      nextIndex: 0,
      derivedAddresses: set,
      derivedFingerprint: WalletStore.derivedFingerprint(mnemonic, ''),
    );
    final renamed = account.copyWith(name: '新名');
    final reordered = account.copyWith(order: 3);
    expect(renamed.derivedAddresses?.evm, '0xevm');
    expect(reordered.derivedAddresses?.evm, '0xevm');
    expect(renamed.derivedFingerprint, account.derivedFingerprint);
  });

  test('私钥账户标志随 JSON round-trip；老缓存缺省 false', () {
    final privateSet = DerivedAddressSet(
      evm: '0xevm',
      btcLegacy: '1legacy',
      btcSegwit: 'bc1segwit',
      btcTestnetLegacy: 'mtestnetlegacy',
      btcTestnetSegwit: 'tb1testnetsegwit',
      tonRaw: '',
      tonTestnetRaw: '',
      tonMainnetFriendly: '',
      tonTestnetFriendly: '',
      privateKey: true,
    );
    final restored = DerivedAddressSet.fromJson(privateSet.toJson());
    expect(restored.privateKey, isTrue);
    expect(restored.displayAddress('ton'), isNull);
    final legacy = Map<String, dynamic>.from(privateSet.toJson())
      ..remove('privateKey');
    expect(DerivedAddressSet.fromJson(legacy).privateKey, isFalse);
  });
}

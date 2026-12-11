// WalletStore 账户持久化回归（2026-12-08）：显示开关只改 hiddenCoins 时，
// 必须保留账户的 order，否则排序被重置成 0（设置弹层 _saveHidden 漏字段）。
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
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

  test('保存 hiddenCoins 时保留 order / 助记词等其余字段', () async {
    await WalletStore.saveAccount(const WalletAccount(
      id: 'acc-1',
      name: '主账户',
      mnemonic:
          'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
      nextIndex: 2,
      order: 5,
    ));

    // 模拟设置弹层：只改 hiddenCoins，order 原样带上
    final account = (await WalletStore.loadAccounts())['acc-1']!;
    await WalletStore.saveAccount(WalletAccount(
      id: account.id,
      name: account.name,
      mnemonic: account.mnemonic,
      nextIndex: account.nextIndex,
      passphrase: account.passphrase,
      hiddenCoins: const ['ethereum:ETH'],
      order: account.order,
      createdAt: account.createdAt,
    ));

    final saved = (await WalletStore.loadAccounts())['acc-1']!;
    expect(saved.hiddenCoins, ['ethereum:ETH']);
    expect(saved.order, 5);
    expect(saved.nextIndex, 2);
    expect(saved.name, '主账户');
  });
}

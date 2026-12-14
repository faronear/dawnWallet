// 币种弹层草稿 store（2026-12-14 评审）：
//
// - 抽屉选择器的默认值必须由弹层与资产页共用一处：原生 TON 助记词账户的
//   默认抽屉是 V4R2，资产页曾硬编码 V5，导致这类账户的卡片去查空地址、
//   余额恒显示 0（打开一次弹层把 1 落进草稿才自愈）。
// - 选择器持久化：写回是「读整表 → 改自己那份 → 写回整表」，必须串行化，
//   否则相邻页接连 dispose 时互相覆盖丢写；选择器都为空的币不留空条目。
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/wallet/coin_sheet_draft_store.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
  group('tonVersionFor：默认值与资产页/弹层共用', () {
    const key = 'acc-1|ton';

    setUp(CoinSheetDraftStore.clearAll);

    test('没存过：原生助记词账户默认 V4(1)，多链 BIP39 账户默认 V5(0)', () {
      expect(CoinSheetDraftStore.tonVersionFor(key, tonNative: true), 1);
      expect(CoinSheetDraftStore.tonVersionFor(key, tonNative: false), 0);
    });

    test('存过就以草稿为准，助记词格式不再参与', () {
      CoinSheetDraftStore.ensure(key).tonContractVersion = 0;
      expect(CoinSheetDraftStore.tonVersionFor(key, tonNative: true), 0);
      CoinSheetDraftStore.ensure(key).tonContractVersion = 1;
      expect(CoinSheetDraftStore.tonVersionFor(key, tonNative: false), 1);
    });
  });

  group('选择器持久化', () {
    late LocalDatabase db;

    setUp(() {
      db = LocalDatabase.forTesting(NativeDatabase.memory());
      LocalDatabase.shared = db;
      // 内存草稿与写回队列一起清空：用例之间不留旧账户键
      CoinSheetDraftStore.clearAll();
    });
    tearDown(() async => db.close());

    test('persist → load 往返：抽屉选择器能跨启动恢复', () async {
      const key = 'acc-1|ton';
      CoinSheetDraftStore.ensure(key).tonContractVersion = 1;
      CoinSheetDraftStore.ensure(key).btcAddressType = 3;
      await CoinSheetDraftStore.persistSelector(key);

      // 模拟重启：内存清空后从库里读回
      CoinSheetDraftStore.clearAll();
      await CoinSheetDraftStore.load();

      expect(CoinSheetDraftStore.get(key)?.tonContractVersion, 1);
      expect(CoinSheetDraftStore.get(key)?.btcAddressType, 3);
    });

    test('两笔写回并发发起也不互相覆盖（串行化）', () async {
      const tonKey = 'acc-1|ton';
      const btcKey = 'acc-1|bitcoin';
      CoinSheetDraftStore.ensure(tonKey).tonContractVersion = 1;
      CoinSheetDraftStore.ensure(btcKey).btcAddressType = 2;

      await Future.wait([
        CoinSheetDraftStore.persistSelector(tonKey),
        CoinSheetDraftStore.persistSelector(btcKey),
      ]);

      CoinSheetDraftStore.clearAll();
      await CoinSheetDraftStore.load();

      expect(CoinSheetDraftStore.get(tonKey)?.tonContractVersion, 1);
      expect(CoinSheetDraftStore.get(btcKey)?.btcAddressType, 2);
    });

    test('选择器都为空的币不留空条目（EVM 也会走 dispose 落盘）', () async {
      const evmKey = 'acc-1|ethereum';
      CoinSheetDraftStore.ensure(evmKey); // 没有任何选择器
      await CoinSheetDraftStore.persistSelector(evmKey);

      CoinSheetDraftStore.clearAll();
      await CoinSheetDraftStore.load();

      expect(CoinSheetDraftStore.get(evmKey), isNull);
    });

    test('clearAccount 同时清内存与持久化层', () async {
      const keep = 'acc-2|ton';
      const drop = 'acc-1|ton';
      CoinSheetDraftStore.ensure(keep).tonContractVersion = 0;
      CoinSheetDraftStore.ensure(drop).tonContractVersion = 1;
      await CoinSheetDraftStore.persistSelector(keep);
      await CoinSheetDraftStore.persistSelector(drop);

      await CoinSheetDraftStore.clearAccount('acc-1');

      CoinSheetDraftStore.clearAll();
      await CoinSheetDraftStore.load();

      expect(CoinSheetDraftStore.get(drop), isNull);
      expect(CoinSheetDraftStore.get(keep)?.tonContractVersion, isNotNull);
    });
  });

  // 默认值收敛到 WalletStore.tonVersionFor 一处（2026-12-14 老板拍板）：
  // 弹层、资产页原生卡、jetton 卡都走它，调用点不再各写一份三元表达式。
  group('WalletStore.tonVersionFor：默认值只看账户格式，草稿优先', () {
    const bip39 = WalletAccount(
      id: 'acc-1',
      name: 'B',
      mnemonic: 'm',
      nextIndex: 1,
    );
    const native = WalletAccount(
      id: 'acc-1',
      name: 'N',
      mnemonic: 'm',
      nextIndex: 0,
      mnemonicFormat: mnemonicFormatTonNative,
    );

    setUp(CoinSheetDraftStore.clearAll);

    test('没落过选择器：多链默认 V5(0)、原生默认 V4(1)', () {
      expect(WalletStore.tonVersionFor(bip39, 'ton'), 0);
      expect(WalletStore.tonVersionFor(native, 'ton'), 1);
      // jetton 用 coin.key 当币种段，默认值口径相同
      expect(WalletStore.tonVersionFor(native, 'ton:EQjetton'), 1);
    });

    test('用户改选后以草稿为准：原生账户也能固定用 V5', () {
      CoinSheetDraftStore.ensure('acc-1|ton').tonContractVersion = 0;
      expect(WalletStore.tonVersionFor(native, 'ton'), 0);
      CoinSheetDraftStore.ensure('acc-1|ton').tonContractVersion = 1;
      expect(WalletStore.tonVersionFor(bip39, 'ton'), 1);
    });
  });
}
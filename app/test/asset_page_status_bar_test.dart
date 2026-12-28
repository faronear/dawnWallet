// 资产页顶栏布局回归（老板 2026-12-12 立，2026-12-21 新布局调整）：
// 顶栏＝Logo + 名字胶囊 + 刷新 + 锁屏 + 主菜单；Settings 行与设置弹层已删，
// 其四个操作并入账户切换弹层，备份入口仍在主菜单保留一份。三条硬约束：
//   1) 胶囊箭头与刷新图标在任何窗口宽度下都完整可见（不被压缩、不被裁掉）；
//   2) 名称胶囊按名字自己的宽度走——短名不撑满整行，长名只长到可用空间为止；
//   3) 窗口压窄时名称先收，胶囊不会被压到看不见名字——产品层面的兜底是
//      窗口最小宽度 360（macOS contentMinSize / Windows ptMinTrackSize /
//      Linux size request）。
//
// 测试字体是 Ahem（每个字符的宽度 = fontSize），所以名字的自然宽度可以精确算。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/asset_page.dart';
import 'package:dawn_wallet/wallet/ton_api_gate.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/walletconnect/wc_service.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

/// 名字「完整显示时需要的宽度」：按现场 Text 实际生效的样式（DefaultTextStyle
/// 叠上自身 style）量全文——不受布局约束影响，所以能判断有没有被截断。
double _naturalNameWidth(WidgetTester tester, String name) {
  final finder = find.text(name).first;
  final element = tester.element(finder);
  final style = DefaultTextStyle.of(element).style
      .merge(tester.widget<Text>(finder).style);
  final painter = TextPainter(
    text: TextSpan(text: name, style: style),
    maxLines: 1,
    textDirection: Directionality.of(element),
    textScaler: MediaQuery.textScalerOf(element),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

Future<void> _pumpAssetPage(
  WidgetTester tester, {
  required double width,
  required String name,
  bool watchOnly = false,
  bool privateKey = false,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = LocalDatabase.forTesting(NativeDatabase.memory());
  LocalDatabase.shared = db;
  addTearDown(db.close);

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
  const watchEvm = '0x1111111111111111111111111111111111111111';
  await WalletStore.saveAccount(
    watchOnly
        ? WalletAccount(
            id: 'acc-1',
            name: name,
            mnemonic: '',
            nextIndex: 0,
            order: 0,
            credentialType: credentialTypeWatchOnly,
            watchAddress: watchEvm,
            watchChain: 'ethereum',
          )
        : privateKey
            ? WalletAccount(
                id: 'acc-1',
                name: name,
                mnemonic: '11' * 32,
                nextIndex: 1,
                order: 0,
                credentialType: credentialTypePrivateKey,
              )
            : WalletAccount(
                id: 'acc-1',
                name: name,
                mnemonic: _mnemonic,
                nextIndex: 1,
                order: 0,
                derivedAddresses: derived,
                derivedFingerprint: WalletStore.derivedFingerprint(_mnemonic, ''),
              ),
  );

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: const AssetPage(initialAccountId: 'acc-1'),
    ),
  );
  // 真实异步（drift + 安全存储 + 余额查询失败回填）走有限轮 pump
  for (var round = 0; round < 6; round++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// 顶栏胶囊箭头与刷新图标都必须完整落在窗口内；刷新钮恒为 34×34
/// （压缩的是名字，不是图标）。
void _expectStatusIconsVisible(WidgetTester tester, double width) {
  for (final icon in [
    Icons.expand_more,
    Icons.refresh,
  ]) {
    final finder = find.byIcon(icon).first;
    expect(finder, findsOneWidget, reason: '图标 ${icon.codePoint} 应存在');
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(
      rect.right,
      lessThanOrEqualTo(width),
      reason: '图标 ${icon.codePoint} 被挤出窗口',
    );
  }

  // 刷新钮在顶栏，固定 34×34 纯图标（压缩的是名字，不是图标）
  final refreshButton = tester.getSize(
    find
        .ancestor(
          of: find.byIcon(Icons.refresh).first,
          matching: find.byType(IconButton),
        )
        .first,
  );
  expect(refreshButton, const Size(34, 34));
}

double _nameTextWidth(WidgetTester tester, String name) =>
    tester.getSize(find.text(name).first).width;

/// 胶囊宽度必须 = 文字宽度 + 内边距 24 + 类型角标 18 + 两处间距 6+6 + 箭头 20。
/// 胶囊被拉伸时（Container 带 alignment 会铺满可用宽度）就会大出很多
/// ——老板 2026-12-12 实测到的 bug，这条断言盯着它。
void _expectCapsuleHugsName(WidgetTester tester, String name) {
  final capsule = find
      .ancestor(of: find.text(name).first, matching: find.byType(Container))
      .first;
  expect(
    tester.getSize(capsule).width,
    closeTo(_nameTextWidth(tester, name) + 74, 0.5),
    reason: '胶囊应贴合名字（内边距 24 + 角标 18 + 间距 12 + 箭头 20），不该被拉伸',
  );
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'test',
      packageName: 'faronear.dawn.test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: 'test',
    );
    FlutterSecureStorage.setMockInitialValues({});
    // 上一用例的 FakeAsync zone 销毁后，闸门队列里可能挂着永不完成的
    // future；不重置会让本用例的 TON 查询永久挂起（刷新钮卡在转圈态）
    TonApiGate.instance.resetForTest();
    WalletStore.clearInMemory();
  });

  testWidgets('短名：胶囊贴合文字，不撑满整行', (tester) async {
    const name = 'ab';
    await _pumpAssetPage(tester, width: 900, name: name);
    _expectStatusIconsVisible(tester, 900);
    _expectCapsuleHugsName(tester, name);
    expect(
      _nameTextWidth(tester, name),
      _naturalNameWidth(tester, name),
      reason: '短名不该被拉伸到整行宽度',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('长名：宽窗口下按名字自身宽度铺开（不再有 180 上限）', (tester) async {
    final name = 'a' * 30; // 自然宽度远大于旧的 180 上限
    await _pumpAssetPage(tester, width: 900, name: name);
    _expectStatusIconsVisible(tester, 900);
    _expectCapsuleHugsName(tester, name);
    final natural = _naturalNameWidth(tester, name);
    expect(natural, greaterThan(180), reason: '前提：长过旧上限');
    expect(
      _nameTextWidth(tester, name),
      natural,
      reason: '名字放得下就该完整显示（旧版卡在 180）',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('中等窗口：长名占满可用宽度后截断，图标仍完整', (tester) async {
    const width = 420.0;
    final name = 'a' * 30;
    await _pumpAssetPage(tester, width: width, name: name);
    _expectStatusIconsVisible(tester, width);
    _expectCapsuleHugsName(tester, name);
    expect(tester.takeException(), isNull, reason: '状态条不该溢出');
    final textWidth = _nameTextWidth(tester, name);
    expect(
      textWidth,
      lessThan(_naturalNameWidth(tester, name)),
      reason: '放不下应截断',
    );
    // 类型角标（18）+ 间距（6）占去 24px，截断后留给名字的下限同比下调
    expect(textWidth, greaterThan(125), reason: '截断也要尽量占满可用宽度');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('窄窗口：胶囊不被压没，刷新钮与胶囊同处顶栏', (tester) async {
    // 360 是产品最小窗口宽（macOS contentMinSize / Windows ptMinTrackSize /
    // Linux size request）；新布局下顶栏要挤进 Logo + 胶囊 + 刷新 + 锁屏 +
    // 主菜单，名称在这里被压到最窄。
    const width = 360.0;
    final name = 'a' * 30;
    await _pumpAssetPage(tester, width: width, name: name);
    _expectStatusIconsVisible(tester, width);
    _expectCapsuleHugsName(tester, name);
    expect(tester.takeException(), isNull, reason: '顶栏不该溢出');

    // 胶囊至少要能读出名字：3 个图标钮的宽度（老板 2026-12-12 的口径）
    final capsule = find
        .ancestor(of: find.text(name).first, matching: find.byType(Container))
        .first;
    expect(
      tester.getSize(capsule).width,
      greaterThanOrEqualTo(3 * 34),
      reason: '名称胶囊不能被压到 3 个图标钮的宽度以下',
    );

    // 刷新钮与名称胶囊同处顶栏同一行（顶边对齐），紧随胶囊右侧
    final capsuleRect = tester.getRect(capsule);
    final refreshRect = tester.getRect(
      find
          .ancestor(
            of: find.byIcon(Icons.refresh).first,
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(
      refreshRect.top,
      closeTo(capsuleRect.top, 0.5),
      reason: '刷新钮应与名称胶囊同处顶栏',
    );
    expect(
      refreshRect.left,
      greaterThanOrEqualTo(capsuleRect.right),
      reason: '刷新钮应在胶囊右侧',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('观察账户：顶栏名称胶囊带眼睛图标与语义标签', (tester) async {
    const name = 'watch';
    await _pumpAssetPage(tester, width: 900, name: name, watchOnly: true);
    _expectStatusIconsVisible(tester, 900);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '观察钱包',
      ),
      findsOneWidget,
    );
    final capsule = find
        .ancestor(of: find.text(name).first, matching: find.byType(Container))
        .first;
    final capsuleRect = tester.getRect(capsule);
    final iconRect = tester.getRect(find.byIcon(Icons.visibility_outlined));
    expect(
      iconRect.left,
      greaterThanOrEqualTo(capsuleRect.left),
      reason: '眼睛图标应位于名称胶囊内',
    );
    expect(iconRect.right, lessThanOrEqualTo(capsuleRect.right));
    expect(iconRect.top, greaterThanOrEqualTo(capsuleRect.top));
    expect(iconRect.bottom, lessThanOrEqualTo(capsuleRect.bottom));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('助记词钱包卡角标是钥匙串', (tester) async {
    await _pumpAssetPage(tester, width: 900, name: 'mnem');
    await tester.tap(find.byIcon(Icons.expand_more).first);
    for (var round = 0; round < 6; round++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // 顶栏与钱包卡各有一个「助记词钱包」角标，最后一个是卡片上的
    final badge = find
        .byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == '助记词钱包',
        )
        .last;
    expect(badge, findsOneWidget);
    expect(
      find.descendant(
        of: badge,
        matching: find.image(const AssetImage('assets/key_chain.png')),
      ),
      findsOneWidget,
      reason: '助记词钱包卡应显示 MDI key-chain 钥匙串角标',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('助记词钱包：顶栏名称前也放钥匙串图标', (tester) async {
    await _pumpAssetPage(tester, width: 900, name: 'mnem');
    final l10n = AppLocalizations.of(tester.element(find.byType(AssetPage)))!;
    final badge = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == l10n.accountBadgeMnemonic,
    );
    expect(badge, findsOneWidget);
    expect(
      find.descendant(
        of: badge,
        matching: find.image(const AssetImage('assets/key_chain.png')),
      ),
      findsOneWidget,
      reason: '顶栏助记词钱包应显示钥匙串图标',
    );
    // 角标应在名称左侧、且在胶囊范围内
    final capsuleRect = tester.getRect(
      find
          .ancestor(of: find.text('mnem').first, matching: find.byType(Container))
          .first,
    );
    final iconRect = tester.getRect(
      find.image(const AssetImage('assets/key_chain.png')).first,
    );
    expect(iconRect.right, lessThan(tester.getRect(find.text('mnem').first).left));
    expect(iconRect.left, greaterThanOrEqualTo(capsuleRect.left));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('私钥钱包卡角标是一把钥匙', (tester) async {
    await _pumpAssetPage(tester, width: 900, name: 'pk', privateKey: true);
    await tester.tap(find.byIcon(Icons.expand_more).first);
    for (var round = 0; round < 6; round++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final pkBadge = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == '私钥钱包',
    );
    expect(pkBadge, findsWidgets);
    expect(
      find.descendant(of: pkBadge.first, matching: find.byIcon(Icons.key)),
      findsOneWidget,
      reason: '私钥钱包应显示单把钥匙角标',
    );
    expect(find.image(const AssetImage('assets/key_chain.png')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('钱包切换弹层底部有删除钱包圆按钮，点击进删除流程', (tester) async {
    await _pumpAssetPage(tester, width: 900, name: 'mnem');
    final l10n = AppLocalizations.of(tester.element(find.byType(AssetPage)))!;
    await tester.tap(find.byIcon(Icons.expand_more).first);
    for (var round = 0; round < 6; round++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text(l10n.walletDeleteAction), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);

    // 底部圆按钮顺序（老板 2026-12-28：Delete wallet 先与 Add token 互换，
    // 再与 Reveal secret 互换）
    final expectedOrder = <String>[
      l10n.assetPageMenuAddWallet,
      l10n.assetPageRenameTitle,
      l10n.walletBackupRevealAction,
      l10n.walletDeleteAction,
      if (WcService.instance.isAvailable) l10n.wcTitle,
      l10n.assetPageAddCoin,
    ];
    final ordered = <MapEntry<String, Offset>>[
      for (final label in expectedOrder)
        MapEntry(label, tester.getCenter(find.text(label).first)),
    ]..sort((a, b) {
        final rowDelta = a.value.dy - b.value.dy;
        if (rowDelta.abs() > 20) return rowDelta.compareTo(0);
        return a.value.dx.compareTo(b.value.dx);
      });
    expect(
      ordered.map((entry) => entry.key).toList(),
      expectedOrder,
      reason: '底部按钮应按指定顺序排布',
    );

    await tester.tap(find.text(l10n.walletDeleteAction));
    for (var round = 0; round < 8; round++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // 无安全码先弹知情警告；走完整删除确认流程（不直接删钱包）
    expect(find.text(l10n.walletDeleteNoPinTitle), findsOneWidget);
    expect((await WalletStore.loadAccounts()).containsKey('acc-1'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}

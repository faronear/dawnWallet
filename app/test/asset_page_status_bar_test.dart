// 资产页状态条布局回归（老板 2026-12-12）：
// 左＝钱包相关（名字胶囊 + 设置），右＝币种相关（添加币种 + 刷新），
// 并且三条硬约束：
//   1) 四个图标在任何窗口宽度下都完整可见（不被压缩、不被裁掉）；
//   2) 名称胶囊按名字自己的宽度走——短名不撑满整行，长名不再卡在旧的
//      180 硬上限，只长到可用空间为止；
//   3) 窗口压窄时名称先收，胶囊不会被压到看不见名字——产品层面的兜底是
//      窗口最小宽度 360（macOS contentMinSize / Windows ptMinTrackSize /
//      Linux size request），最窄时胶囊仍有 218。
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
  await WalletStore.saveAccount(
    WalletAccount(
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

/// 状态条四个图标都必须完整落在窗口内；三个图标钮还要保持 34×34
/// （压缩的是名字，不是图标）。
void _expectStatusIconsVisible(WidgetTester tester, double width) {
  // 添加钮现在是下拉菜单（图标换成不带圆环的加号）：顶栏和列表里也有
  // Icons.add，用专属 key 定位，别再用 find.byIcon 取 .first
  final addButton = find.byKey(const Key('assetPageAddMenuButton'));
  expect(addButton, findsOneWidget, reason: '状态条添加钮应存在');

  for (final icon in [
    Icons.expand_more,
    Icons.settings,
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
  final addRect = tester.getRect(addButton);
  expect(addRect.left, greaterThanOrEqualTo(0));
  expect(addRect.right, lessThanOrEqualTo(width), reason: '添加钮被挤出窗口');

  // 设置钮恒为 34×34（胶囊里的箭头不是钮）
  final settingsButton = tester.getSize(
    find
        .ancestor(
          of: find.byIcon(Icons.settings).first,
          matching: find.byType(IconButton),
        )
        .first,
  );
  expect(settingsButton, const Size(34, 34));

  // 刷新钮：窄窗口纯图标 34×34；宽窗口带「Refresh」文字，高仍 34
  final refreshSized = find.ancestor(
    of: find.byIcon(Icons.refresh).first,
    matching: find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == 34,
    ),
  );
  expect(refreshSized, findsOneWidget);
  final refreshSize = tester.getSize(refreshSized);
  expect(refreshSize.height, 34, reason: '刷新钮高度不随宽度变化');
  if (width >= 540) {
    expect(refreshSize.width, greaterThan(34), reason: '宽窗口刷新带文字');
  } else {
    expect(refreshSize.width, 34, reason: '窄窗口刷新缩成单独图标');
  }
  // 宽窗口加号带「Add token」文字，高仍 34、宽大于 34；窄窗口才是纯 34×34
  final addSize = tester.getSize(addButton);
  expect(addSize.height, 34, reason: '添加钮高度不随宽度变化');
  if (width >= 540) {
    expect(addSize.width, greaterThan(34), reason: '宽窗口应在圆加旁显示文字');
  } else {
    expect(addSize, const Size(34, 34), reason: '窄窗口缩成单独圆加号');
  }
}

double _nameTextWidth(WidgetTester tester, String name) =>
    tester.getSize(find.text(name).first).width;

/// 胶囊宽度必须 = 文字宽度 + 内边距 24 + 间距 6 + 箭头 20。
/// 胶囊被拉伸时（Container 带 alignment 会铺满可用宽度）就会大出很多
/// ——老板 2026-12-12 实测到的 bug，这条断言盯着它。
void _expectCapsuleHugsName(WidgetTester tester, String name) {
  final capsule = find
      .ancestor(of: find.text(name).first, matching: find.byType(Container))
      .first;
  expect(
    tester.getSize(capsule).width,
    closeTo(_nameTextWidth(tester, name) + 50, 0.5),
    reason: '胶囊应贴合名字（内边距 24 + 间距 6 + 箭头 20），不该被拉伸',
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
    expect(textWidth, greaterThan(150), reason: '截断也要尽量占满可用宽度');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('窄窗口：胶囊不被压没，左右两区之间仍有间距', (tester) async {
    // 300 已低于产品最小窗口宽 360，用它验证「再窄也不塌」的余量
    const width = 300.0;
    final name = 'a' * 30;
    await _pumpAssetPage(tester, width: width, name: name);
    _expectStatusIconsVisible(tester, width);
    _expectCapsuleHugsName(tester, name);
    expect(tester.takeException(), isNull, reason: '状态条不该溢出');

    // 胶囊至少要能读出名字：3 个图标钮的宽度（老板 2026-12-12 的口径）
    final capsule = find
        .ancestor(of: find.text(name).first, matching: find.byType(Container))
        .first;
    expect(
      tester.getSize(capsule).width,
      greaterThanOrEqualTo(3 * 34),
      reason: '名称胶囊不能被压到 3 个图标钮的宽度以下',
    );

    // 左区顶满时，设置钮 ↔ 添加币种也要有同款 8px 间距
    Rect buttonRect(IconData icon) => tester.getRect(
      find
          .ancestor(
            of: find.byIcon(icon).first,
            matching: find.byType(IconButton),
          )
          .first,
    );
    final addRect = tester.getRect(
      find.byKey(const Key('assetPageAddMenuButton')),
    );
    expect(
      addRect.left - buttonRect(Icons.settings).right,
      closeTo(8, 0.5),
      reason: '左区与右区之间要留 8px，不能比同区内图标间距更挤',
    );
    expect(
      buttonRect(Icons.refresh).left - addRect.right,
      closeTo(8, 0.5),
      reason: '同区内两个图标钮间距 8',
    );
    await tester.pumpWidget(const SizedBox());
  });
}

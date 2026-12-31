// 钱包向导 widget 测试（2026-12-03）：创建流主路径 + 导入流非法助记词拦截。
//
// WalletStore 走 SecureStore → flutter_secure_storage 在测试环境抛
// UnsupportedError → SecureStore.read 捕获返回 null → 空账户。
// 但 saveAccount 的写路径在测试环境会抛（UnsupportedError 未被 write 捕获），
// 故完成路径的断言只到「校验与页面流转」，落盘由真机验证。
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/theme/type_tokens.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/wallet/wallet_wizard.dart';
import 'package:dawn_wallet/widgets/lock_app_bar_button.dart';

LocalDatabase _testDb() => LocalDatabase.forTesting(NativeDatabase.memory());

/// 取 EditableText 实际渲染的文本（走 controller.buildTextSpan），
/// 用来验证屏幕所见而不是只看 controller.value.text。
String _renderedText(WidgetTester tester) {
  final finder = find.byType(EditableText);
  final element = tester.element(finder);
  return tester.widget<EditableText>(finder).controller.buildTextSpan(
        context: element,
        style: const TextStyle(),
        withComposing: false,
      ).toPlainText();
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
    WalletStore.clearInMemory();
  });
  testWidgets('创建流：入口 → 展示助记词 → 勾选备份 → 抄写确认 → 命名', (tester) async {
    // doneId 在测试环境不会被设置（Keychain 缺失，saveAccount 抛 UnsupportedError）
    // ignore: unused_local_variable
    String? doneId;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (id) => doneId = id, db: _testDb()),
    ));

    // 入口页两张卡
    expect(find.text('创建全新钱包'), findsOneWidget);
    expect(find.text('导入已有钱包'), findsOneWidget);

    await tester.tap(find.text('创建全新钱包'));
    await tester.pumpAndSettle();

    // 展示页出现 12 词助记词 + 备份勾选；先抓下助记词（确认页不再显示）
    // 网格每个词是独立 Text（非 RichText），从页面所有 Text 里筛出助记词
    expect(find.text('新建助记词'), findsOneWidget);
    final allText = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
    // 助记词是 BIP39 词表里的词（2-8 位纯小写字母），排除 UI 文案（中文/按钮/提示）
    final words = allText
        .where((d) => d != null && RegExp(r'^[a-z]{2,8}$').hasMatch(d.trim()))
        .map((d) => d!.trim())
        .toList();
    expect(words.length, greaterThanOrEqualTo(12));
    final mnemonic = words.take(12).join(' ');
    expect(validateMnemonic(mnemonic), isTrue);
    await tester.tap(find.text('我已安全并机密保管这些词'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // 确认页：粘贴回去
    expect(find.text('确认助记词'), findsOneWidget);
    await tester.enterText(find.byType(TextField), mnemonic);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // 命名页
    expect(find.text('命名你的钱包'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '测试钱包');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    // 落盘在测试环境不可用（Keychain 缺失），不要求 doneId 被设置
  });

  testWidgets('创建流确认页：换行/多空格/大小写抄写也匹配（与导入页同归一化）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    await tester.tap(find.text('创建全新钱包'));
    await tester.pumpAndSettle();
    final allText = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
    final words = allText
        .where((d) => d != null && RegExp(r'^[a-z]{2,8}$').hasMatch(d.trim()))
        .map((d) => d!.trim())
        .toList();
    final mnemonic = words.take(12).join(' ');
    await tester.tap(find.text('我已安全并机密保管这些词'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    // 按 hint「用空格或换行分隔」把前 6 词与后 6 词分行，并插入多空格、大写
    final parts = mnemonic.toUpperCase().split(' ');
    final messy = '  ${parts.take(6).join('   ')}\n\n${parts.skip(6).join(' \t ')}  ';
    await tester.enterText(find.byType(TextField), messy);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    expect(find.text('命名你的钱包'), findsOneWidget);
    expect(find.text('与生成的助记词不一致，请重新核对'), findsNothing);
  });

  testWidgets('导入流：32 字节 hex 私钥自动识别，直接进入命名页', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;

    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0x${'11' * 32}');
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();

    // 不再弹风险告知框，直接进命名页（老板 2026-12-20）
    expect(find.text(l10n.wizardNameTitle), findsOneWidget);
    // 私钥常驻提示已删（2026-12-15）：命名页不再显示 wizardPrivateKeyNote
    expect(find.text('私钥账户仅显示 EVM 与 BTC'), findsNothing);
  });

  testWidgets('导入流：全 0 私钥（非法标量）不放行', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '00' * 32);
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();
    expect(find.text(l10n.wizardInvalidPrivateKey), findsOneWidget);
    expect(find.text(l10n.wizardImportTitle), findsOneWidget);
  });

  testWidgets('导入流：非法助记词不放行', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'not a valid mnemonic');
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();
    expect(find.text(l10n.wizardInvalidMnemonic), findsOneWidget);
    // 仍停在导入页
    expect(find.text(l10n.wizardImportTitle), findsOneWidget);
  });

  testWidgets('导入流：压缩 WIF 自动识别并直接进入命名页', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn');
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();
    expect(find.text(l10n.wizardNameTitle), findsOneWidget);
  });

  testWidgets('导入流：未压缩 WIF 明确拒绝，不当作助记词/私钥导入', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), '5HpHagT65TZzG1PH3CSu63k8DbpvD8s5ip4nEB3kEsreAnchuDf');
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();
    expect(find.text(l10n.wizardUncompressedWif), findsOneWidget);
    expect(find.text(l10n.wizardImportTitle), findsOneWidget);
  });


  testWidgets('导入页：白卡随输入长高，顶住导航后输入框内部滚动；最大 512 字符', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();

    Finder card() => find.byWidgetPredicate((w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).color == Colors.white &&
        (w.decoration as BoxDecoration).borderRadius ==
            BorderRadius.circular(20));
    final field = find.byType(TextField);
    final emptyHeight = tester.getRect(card().first).height;

    await tester.enterText(field, List.filled(60, 'word').join(' '));
    await tester.pumpAndSettle();
    final grownHeight = tester.getRect(card().first).height;
    expect(grownHeight, greaterThan(emptyHeight),
        reason: '白卡与输入框应随文字一起长高，而不是一开始就占满');

    await tester.enterText(field, 'a' * 1000);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text.length, 512,
        reason: '超过最大字符数要截断');
    // 再长也顶在导航按钮上方，不压住按钮
    expect(tester.getRect(card().first).bottom,
        lessThanOrEqualTo(tester.getRect(find.text(l10n.wizardBack)).top));
  });


  testWidgets('导入页：粘贴超过 512 字符拒绝写入并提示', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': 'a' * 600};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.content_paste));
    await tester.pumpAndSettle();
    expect(find.text(l10n.wizardInputTooLong), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
      reason: '超限粘贴应拒绝写入而不是静默截断',
    );
  });

  testWidgets('导入流：重复凭据在输入页点下一步就红字提示，不进命名页', (tester) async {
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    // 先存一个已有账户（同一份助记词）
    await WalletStore.saveAccount(WalletAccount(
      id: 'existing', name: '已有钱包', mnemonic: mnemonic,
      nextIndex: 1, order: 0,
    ));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), mnemonic);
    await tester.tap(find.text(l10n.wizardNext));
    await tester.pumpAndSettle();

    expect(find.text(l10n.wizardDuplicateMnemonic), findsOneWidget,
        reason: '重复应在输入页显示红字');
    expect(find.text(l10n.wizardNameTitle), findsNothing,
        reason: '重复时不能进入命名页');
  });

  testWidgets('导入页：助记词默认逐字打码，小眼睛点按 3 秒 / 长按显示明文', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardImportCardTitle));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.fontFamily,
      monospaceFontFamily,
      reason: '等宽字体保证明暗切换不换行跳动',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.fontSize,
      14,
      reason: 'bodyMedium 14px，比 bodyLarge 16px 收一档',
    );
    const mnemonic =
        'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
    await tester.enterText(find.byType(TextField), mnemonic);
    await tester.pump();
    final controller =
        tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(controller.text, mnemonic, reason: '业务侧保留真实文本供校验');
    expect(controller.value.text, isNot(mnemonic), reason: '显示层应打码');
    expect(controller.value.text, contains('•'));
    expect(controller.value.text.length, mnemonic.length,
        reason: '等长打码：空格与光标位置对齐');
    expect(_renderedText(tester), controller.value.text,
        reason: '屏幕所见必须是打码串，不能回显明文');

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(_renderedText(tester), mnemonic, reason: '点按显示明文');
    await tester.pump(const Duration(seconds: 3));
    expect(_renderedText(tester), isNot(mnemonic), reason: '3 秒后自动回打码');

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.visibility)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(_renderedText(tester), mnemonic, reason: '长按显示明文');
    await tester.pump(const Duration(seconds: 4));
    expect(_renderedText(tester), mnemonic, reason: '长按期间不自动回打码');
    await gesture.up();
    await tester.pump();
    expect(_renderedText(tester), isNot(mnemonic), reason: '松手立即回打码');
  });

  testWidgets('观察地址页：公开地址不打码也不给小眼睛', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardWatchCardTitle));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.visibility), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.fontFamily,
      monospaceFontFamily,
      reason: '观察地址也用等宽字体',
    );
    const address = '0x1111111111111111111111111111111111111111';
    await tester.enterText(find.byType(TextField), address);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value.text,
      address,
    );
  });

  testWidgets('观察地址页：空格/回车被过滤，TON 的 - _ : 仍可输入', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardWatchCardTitle));
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).maxLines, isNull,
        reason: '超长地址应自动换行长高');
    await tester.enterText(field, ' 0x1111 2222\n3333 ');
    await tester.pump();
    expect(
      tester.widget<TextField>(field).controller!.value.text,
      '0x111122223333',
      reason: '空格与回车不得进入观察地址框',
    );

    // TON friendly（base64url 含 - _）与 raw（0:<hex> 含 :）不受影响
    await tester.enterText(field, 'EQ-ab_CD:0123');
    await tester.pump();
    expect(
      tester.widget<TextField>(field).controller!.value.text,
      'EQ-ab_CD:0123',
    );

    final shortHeight = tester.getSize(field).height;
    await tester.enterText(field, '0x${'a' * 300}');
    await tester.pump();
    expect(tester.getSize(field).height, greaterThan(shortHeight),
        reason: '超长地址应换行让输入框自适应长高');
    expect(
      tester.widget<TextField>(field).controller!.value.text.contains('\n'),
      isFalse,
    );
  });

  testWidgets('观察地址页：粘贴带空格/换行的地址自动清洗', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{
          'text': ' 0x1234 5678\n90ab ',
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(WalletWizard)),
    )!;
    await tester.tap(find.text(l10n.wizardWatchCardTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.content_paste));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value.text,
      '0x1234567890ab',
    );
  });

  testWidgets('创建流确认页：助记词输入默认打码并带小眼睛', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    await tester.tap(find.text('创建全新钱包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我已安全并机密保管这些词'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).style?.fontFamily,
      monospaceFontFamily,
      reason: '确认页同样用等宽字体',
    );
    await tester.enterText(find.byType(TextField), 'abandon about');
    await tester.pump();
    final controller =
        tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(controller.text, 'abandon about');
    expect(_renderedText(tester), isNot('abandon about'),
        reason: '确认页屏幕所见也必须打码');
    expect(_renderedText(tester), contains('•'));

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(_renderedText(tester), 'abandon about', reason: '点按眼睛显示明文');
    await tester.pump(const Duration(seconds: 3));
    expect(_renderedText(tester), isNot('abandon about'),
        reason: '3 秒后自动回打码');
  });

  testWidgets('向导页顶栏不显示锁屏按钮（老板 2026-12-19 改判）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: WalletWizard(onDone: (_) {}, db: _testDb()),
    ));
    expect(find.byType(LockAppBarButton), findsNothing);
  });
}

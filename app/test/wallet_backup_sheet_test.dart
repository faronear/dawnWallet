// 助记词复现弹层回归测试（2026-12-09）：
// 窗口高度不够时，助记词网格区必须被约束在屏高内、内部可滚动，
// 不得 Bottom overflowed。防 Flexible 被误塞进内层 Column(mainAxisSize.min)
// 而拿不到有界高度约束的反复踩坑。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/l10n/app_localizations.dart';
import 'package:dawn_wallet/wallet/wallet_backup_sheet.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';

void main() {
  testWidgets('矮窗口下助记词弹层不 overflow、网格可滚动', (tester) async {
    // 模拟 320x400 的矮窗口
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final oldHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) {
        errors.add(details);
      } else {
        oldHandler?.call(details);
      }
    };
    addTearDown(() => FlutterError.onError = oldHandler);

    final mnemonic = List.generate(24, (i) => 'word$i').join(' ');
    final account = WalletAccount(
      id: 'test',
      name: 'test',
      mnemonic: mnemonic,
      nextIndex: 0,
    );

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showMnemonicBackupSheet(
                tester.element(find.byType(ElevatedButton)),
                account: account),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget,
        reason: '助记词网格应包在滚动视图里');
    // 滚动视图应有界（高度 <= 窗口高），否则内容会撑爆屏幕
    final size = tester.getSize(find.byType(SingleChildScrollView));
    debugPrint('SCROLL VIEW SIZE: $size (窗口高 400)');
    expect(size.height, lessThan(400),
        reason: '滚动区高度必须受窗口约束，不能等于内容全高');
    expect(errors, isEmpty,
        reason: '不应出现 Bottom overflowed: ${errors.map((e) => e.exceptionAsString())}');
  });

  testWidgets('私钥账户：备份页显示整段 key 与专属说明，不走 12 词网格', (tester) async {
    final keyHex = 'ab' * 32;
    final account = WalletAccount(
      id: 'pk-test',
      name: '私钥账户',
      mnemonic: keyHex,
      nextIndex: 1,
      credentialType: credentialTypePrivateKey,
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showMnemonicBackupSheet(
                tester.element(find.byType(ElevatedButton)), account: account),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.byType(ElevatedButton)))!;
    expect(find.text(l10n.walletBackupPrivateKeyTitle), findsOneWidget);
    // 私钥常驻提示已删（老板 2026-12-15）：backupPrivateKeyNote 不再显示
    expect(find.text('这是私钥原文而非助记词'), findsNothing);
    expect(find.text(keyHex), findsOneWidget);
    expect(find.byType(MnemonicWordsGrid), findsNothing,
        reason: '64 位 hex 不是 12/24 词，不能塞进编号网格');
  });
}

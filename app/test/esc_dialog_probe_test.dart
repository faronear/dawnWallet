// 探针测试：复现「Esc 在 PopScope(canPop:false) 弹窗里不生效」的根因。
// 复现路径：showDialog + PopScope(onPopInvokedWithResult 补 pop(false))，
// autofocus 按钮，然后模拟按下 Esc，看弹窗是否关闭、回调是否触发。
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/widgets/dialog_keyboard.dart';

void main() {
  testWidgets('escCloses:false：Esc 不应关闭弹窗（欢迎弹窗/冻结升级窗语义）',
      (tester) async {
    bool? dialogResult;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return Center(
            child: TextButton(
              onPressed: () async {
                dialogResult = await showEscDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  escCloses: false, // 显性声明：唯一出口是弹窗内按钮
                  builder: (ctx) => PopScope(
                    canPop: false,
                    child: AlertDialog(
                      actions: [
                        FilledButton(
                          autofocus: true,
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          );
        }),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(dialogResult, isNull, reason: 'escCloses:false 时 Esc 不应关闭弹窗');
    expect(find.byType(AlertDialog), findsOneWidget, reason: '弹窗应仍在屏上');
  });

  testWidgets('Esc on PopScope dialog with onPopInvokedWithResult',
      (tester) async {
    bool? dialogResult;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return Center(
            child: TextButton(
              onPressed: () async {
                dialogResult = await showEscDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) => PopScope(
                    canPop: false,
                    // 真实用法对齐：Esc=取消的弹窗在 PopScope 里补 pop(false)
                    // （maybePop 被 canPop:false 拦下后由这里放行，见
                    // dialog_keyboard.dart 的 2026-12-10 修改）。
                    onPopInvokedWithResult: (didPop, result) {
                      if (!didPop) Navigator.of(ctx).pop(false);
                    },
                    child: AlertDialog(
                      actions: [
                        FilledButton(
                          autofocus: true,
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          );
        }),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Esc 事件走真实按键派发（跟桌面按 Esc 同路径）
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // showEscDialog：Esc → 子树 DismissIntent → pop(false)，直接关闭
    expect(dialogResult, false, reason: 'Esc 应关闭弹窗并返回 false');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('macOS：输入框持有焦点时 Esc 也应关闭弹窗', (tester) async {
    // macOS 的 DefaultTextEditingShortcuts 把 Esc 映射成
    // DoNothingAndStopPropagationTextIntent（屏蔽系统 Esc），正是真机失守的场景。
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    bool? dialogResult;
    try {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            return Center(
              child: TextButton(
                onPressed: () async {
                  dialogResult = await showEscDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (ctx) => PopScope(
                      canPop: false,
                      onPopInvokedWithResult: (didPop, result) {
                        if (!didPop) Navigator.of(ctx).pop(false);
                      },
                      child: AlertDialog(
                        title: TextField(autofocus: true),
                        actions: [
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialogResult, false, reason: '焦点在输入框里时 Esc 也应关闭弹窗');
      expect(find.byType(AlertDialog), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('焦点离开输入框后 Esc 仍应关闭弹窗', (tester) async {
    bool? dialogResult;
    late FocusNode fieldFocus;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return Center(
            child: TextButton(
              onPressed: () async {
                dialogResult = await showEscDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (ctx) {
                    fieldFocus = FocusNode();
                    return PopScope(
                      canPop: false,
                      onPopInvokedWithResult: (didPop, result) {
                        if (!didPop) Navigator.of(ctx).pop(false);
                      },
                      child: AlertDialog(
                        title: TextField(focusNode: fieldFocus, autofocus: true),
                        actions: [
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
              child: const Text('open'),
            ),
          );
        }),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    // 模拟：点「Set new PIN」又离开、或点标签页——焦点退回根 FocusScope
    fieldFocus.unfocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialogResult, false, reason: '焦点离开输入框后 Esc 也应关闭弹窗');
    expect(find.byType(AlertDialog), findsNothing);
  });
}

/// 助记词备份展示弹层（老板 2026-12-09）：锁屏码验证通过后的两步流程。
///
/// 第一步风险提示：讲清「拿到这 12 个词 = 拿到全部资产」，要求纸面抄写；
/// 第二步按住显示：12 词编号网格默认模糊遮罩，按住按钮才短暂显示——
/// 防旁窥、防截屏误留。**刻意不提供复制按钮**：一键复制等于鼓励把助记词
/// 存进剪贴板/备忘录，违背备份流程的安全初衷。
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sheet_close_button.dart';
import 'wallet_store.dart';

/// 弹出助记词备份展示弹层（调用前必须已通过锁屏码验证门）。
Future<void> showMnemonicBackupSheet(
  BuildContext context, {
  required WalletAccount account,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: _BackupSheetBody(
        mnemonic: account.mnemonic,
        tonNative: account.mnemonicFormat == mnemonicFormatTonNative,
      ),
    ),
  );
}

/// 流程状态机：0 = 风险提示页，1 = 按住显示页。
class _BackupSheetBody extends StatefulWidget {
  const _BackupSheetBody({required this.mnemonic, this.tonNative = false});

  final String mnemonic;

  /// TON 原生助记词账户（2026-12-13 并列账户方案）：该词只恢复 TON 链资产。
  final bool tonNative;

  @override
  State<_BackupSheetBody> createState() => _BackupSheetBodyState();
}

class _BackupSheetBodyState extends State<_BackupSheetBody> {
  /// 按住显示的当前状态。
  bool _revealed = false;

  /// 助记词按空格拆词；BIP39 英文助记词固定 12/24 个，这里按实际数量展示。
  late final List<String> _words = widget.mnemonic.trim().split(RegExp(r'\s+'));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SheetFrame(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 标题行居中；关闭钮由 SheetFrame 统一钉在弹层左上角
            Center(
              child: Text(
                l10n.walletBackupRiskTitle,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ),
            // 标题下备注（常驻风险说明，不随长按变化）；标题-备注间距 4
            // （老板 2026-12-11：与其他弹层标题组统一，原 8 减半）
            const SizedBox(height: 4),
            Text(
              l10n.walletBackupRiskHint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Colors.grey,
              ),
            ),
            // TON 原生助记词账户：明确该词只恢复 TON 链资产（并列账户方案）
            if (widget.tonNative) ...[
              const SizedBox(height: 6),
              Text(
                l10n.backupTonNativeNote,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: Colors.orange,
                ),
              ),
            ],
            const SizedBox(height: 8),
            // 网格上方操作提示：常驻「长按显示助记词」，长按中换红字警示
            Text(
              _revealed ? l10n.walletBackupWarning : l10n.walletBackupShowHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: _revealed
                    ? Colors.red
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            // 12/24 词编号网格：未按住时套模糊+透明度双层遮罩（单层 blur 挡不住
            // 大字号轮廓）。长按网格任意处显示，松手回模糊。
            //
            // ✅ 关键：Flexible 必须是**本 Column 的直接子节点**。本 Column 从
            // showModalBottomSheet 拿到有界的 loose 高度约束（maxHeight = 屏高），
            // Flexible 才能分到剩余空间；窗口矮时网格被钳到剩余空间、内部滚动，
            // 标题/备注/提示固定不动。
            // ❌ 不能把 Flexible 塞进另一个 Column(mainAxisSize.min)：非 flex
            // 子节点拿到的是无界垂直约束，Flexible 拿不到剩余空间，SingleChildScrollView
            // 会按内容全高展开 → Column 撑爆屏高 → Bottom overflowed（反复踩坑）。
            // ❌ 也不能硬编码 maxHeight：不跟弹层实际可用空间联动，窗口矮时滚动区
            // 自身仍会被压到屏幕底线下。
            Flexible(
              child: GestureDetector(
                onLongPressStart: (_) => setState(() => _revealed = true),
                onLongPressEnd: (_) => setState(() => _revealed = false),
                onLongPressCancel: () => setState(() => _revealed = false),
                child: SingleChildScrollView(child: _wordsGrid()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 助记词网格：默认模糊 + 半透明，长按时清晰显示（网格为公共组件
  /// [MnemonicWordsGrid]，模糊与手势都归本弹层控制）。
  Widget _wordsGrid() {
    return MnemonicWordsGrid(words: _words, revealed: _revealed);
  }
}

/// 助记词编号网格（公共组件）：3 列格子、每格「序号 + 单词」，供备份弹层与
/// 新建钱包向导共用（老板 2026-12-09）。模糊/半透明由外部按 [revealed] 控制
/// ——网格自身不持有手势，长按/按住的交互时机归调用方（两处不同）。
class MnemonicWordsGrid extends StatelessWidget {
  const MnemonicWordsGrid({
    super.key,
    required this.words,
    required this.revealed,
  });

  final List<String> words;

  /// true = 清晰显示；false = 模糊 + 半透明（防旁窥、防截屏误留）。
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: revealed ? 1.0 : 0.55,
      duration: const Duration(milliseconds: 120),
      child: ImageFiltered(
        imageFilter: revealed
            ? ImageFilter.blur(sigmaX: 0, sigmaY: 0)
            : ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: words.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            childAspectRatio: 2.6,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemBuilder: (context, i) => Row(
            // 序号在格子外左侧、单词在灰格里居中（老板 2026-12-09：
            // 序号移出格子，格内长单词不会被挤）
            children: [
              SizedBox(
                width: 16,
                child: Text(
                  '${i + 1}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F5F7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    words[i],
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

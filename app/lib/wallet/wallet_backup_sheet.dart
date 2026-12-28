/// 助记词备份展示弹层（老板 2026-12-09）：安全码验证通过后的两步流程。
///
/// 第一步风险提示：讲清「拿到这 12 个词 = 拿到全部资产」，要求纸面抄写；
/// 第二步按住显示：12 词编号网格默认模糊遮罩，按住按钮才短暂显示——
/// 防旁窥、防截屏误留。**刻意不提供复制按钮**：一键复制等于鼓励把助记词
/// 存进剪贴板/备忘录，违背备份流程的安全初衷。
library;

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../widgets/main_menu.dart' show walletPlaceholderPayload;
import '../widgets/pin_prompt.dart';
import '../widgets/set_lock_dialog.dart' show showWalletSetLockDialog;
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import 'wallet_store.dart';

/// 弹出助记词备份展示弹层（调用前必须已通过安全码验证门）。
Future<void> showMnemonicBackupSheet(
  BuildContext context, {
  required WalletAccount account,
}) {
  return showDawnBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    builder: (context) => SafeArea(
      child: _BackupSheetBody(
        mnemonic: account.mnemonic,
        privateKey: isPrivateKeyAccount(account),
      ),
    ),
  );
}

/// 无安全码时知情选择弹窗的选项：null（关闭弹窗）= 什么也不做。
enum _NoPinChoice { setup, view }

/// 弹出助记词备份（带安全码验证门）。
///
/// 原在账户设置弹层里，老板 2026-12-21 下架设置按钮后挪到主菜单直连。
/// 已设安全码 → 弹验证门 → 通过后进两步展示；未设 → 知情选择弹窗
/// （「设置安全码 / 继续复现」），关闭则什么也不做。安全码挡不住攻击者
/// （他自己设一个就能看），是否设置留给用户根据环境安全自行决定。
///
/// 所有后续弹窗/通知都用**根 Navigator 的 context**（常驻不销毁）——此前
/// 在原 context 上判 `mounted`，弹层一关就全部短路，「输完 PIN 后没有
/// 任何页面出来」即此因。
Future<void> showMnemonicBackupWithGate(
  BuildContext context, {
  required WalletAccount account,
}) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final db = LocalDatabase.shared;
  final l10n = AppLocalizations.of(root)!;
  final lock = AppLockService(db);
  final hasPin = await lock.hasConfig && await lock.isSetup;
  if (!hasPin) {
    if (!root.mounted) return;
    // 底部弹层而不是 AlertDialog（老板 2026-12-14）：与其他选择弹层同形态
    final choice = await showDawnBottomSheet<_NoPinChoice>(
      context: root,
      backgroundColor: Colors.white,
      builder: (context) => SheetFrame(
        child: SafeArea(
          child: Padding(
            // 标题上距 14 与其他弹层统一（老板 2026-12-15）
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Text(
                    l10n.walletBackupNoPinTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.walletBackupNoPinWarning,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 20),
                // 两个按钮左右横排、等宽等高（老板 2026-12-14）
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, _NoPinChoice.setup),
                        child: Text(
                          l10n.walletBackupSetupPin,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        // 红色警示：无 PIN 复现助记词是高风险动作
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () =>
                            Navigator.pop(context, _NoPinChoice.view),
                        child: Text(
                          l10n.walletBackupContinueView,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == _NoPinChoice.view) {
      if (!root.mounted) return;
      await showMnemonicBackupSheet(root, account: account);
      return;
    }
    if (choice != _NoPinChoice.setup || !root.mounted) return;
    // 设置安全码；关闭弹窗后若确实设好了，顺势走验证门，省一次重复点击
    await showWalletSetLockDialog(
      root,
      payload: walletPlaceholderPayload(),
      db: db,
    );
    if (!root.mounted) return;
    if (!await lock.hasConfig || !await lock.isSetup) return;
  }
  if (!root.mounted) return;
  final pin = await promptLockCode(
    root,
    db: db,
    title: l10n.walletBackupGateTitle,
    hint: l10n.walletBackupGateHint,
  );
  if (pin == null || !root.mounted) return;
  await showMnemonicBackupSheet(root, account: account);
}

/// 从弹层里点备份的入口：先关弹层（einz「弹层不叠弹窗」），再走验证门。
/// pop 前抓根 Navigator 的 context——弹层一关原 context 就失效，后续弹窗
/// 一律用它（老板 2026-12-21）。设置弹层与账户切换弹层共用。
Future<void> backupFromSheet(BuildContext context, WalletAccount account) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  Navigator.pop(context);
  await showMnemonicBackupWithGate(root, account: account);
}

/// 流程状态机：0 = 风险提示页，1 = 按住显示页。
class _BackupSheetBody extends StatefulWidget {
  const _BackupSheetBody({
    required this.mnemonic,
    this.privateKey = false,
  });

  final String mnemonic;

  /// 私钥导入账户（2026-12-15）：[mnemonic] 实际是 64 位 hex 私钥，
  /// 展示为整段文字（不按空格拆成「一个词」），标题/副标题用专属文案。
  final bool privateKey;

  @override
  State<_BackupSheetBody> createState() => _BackupSheetBodyState();
}

class _BackupSheetBodyState extends State<_BackupSheetBody> {
  /// 按住显示的当前状态（文字页 / 二维码页各自独立）。
  bool _revealed = false;

  /// 当前是否显示二维码页（老板 2026-12-14：底部文字按钮切换，方便另一台
  /// 手机扫码导入；两种视图都默认模糊、长按显示）。
  bool _showQr = false;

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
                widget.privateKey
                    ? l10n.walletBackupPrivateKeyTitle
                    : l10n.walletBackupRiskTitle,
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
              widget.privateKey
                  ? l10n.walletBackupPrivateKeyHint
                  : l10n.walletBackupMnemonicHint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Colors.grey,
              ),
            ),
            // 常驻提示已删（老板 2026-12-15）：私钥/TON 风险说明不再单独成段，
            // 只保留标题下副标题（walletBackupPrivateKeyHint）
            const SizedBox(height: 8),
            // 12/24 词编号网格 / 二维码（老板 2026-12-14）：按下方文字按钮
            // 切换，不再用 PageView——它没有固有高度会撑满屏高把弹层顶到
            // 窗口最高。两页都默认套模糊+透明度双层遮罩（单层 blur 挡不住
            // 大字号轮廓），长按任意处显示、松手回模糊。
            //
            // Flexible 必须是**本 Column 的直接子节点**（isScrollControlled
            // 弹层拿到有界高度约束）：窗口被压矮时此区收缩并内部滚动，
            // 标题/提示/切换按钮固定不动，不再 BOTTOM OVERFLOWED
            //（老板 2026-12-14）。切换按钮与提示文字不进滚动区。
            Flexible(
              child: GestureDetector(
                onLongPressStart: (_) => setState(() => _revealed = true),
                onLongPressEnd: (_) => setState(() => _revealed = false),
                onLongPressCancel: () => setState(() => _revealed = false),
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      child: _showQr
                          ? _BlurredQr(data: widget.mnemonic, revealed: _revealed)
                          : widget.privateKey
                              ? _BlurredPrivateKey(
                                  keyHex: widget.mnemonic,
                                  revealed: _revealed,
                                )
                              : MnemonicWordsGrid(
                                  words: _words,
                                  revealed: _revealed,
                                ),
                    ),
                    // 模糊背景上的清晰提示浮层（老板 2026-12-14）：提示直接
                    // 写在模糊内容上，不用去别处找「怎么显示」；长按后随
                    // 模糊一起消失，露出清晰内容。IgnorePointer 不挡长按手势。
                    // 必须用 Positioned.fill 定位——非定位的 Center 会把
                    // Stack 撑满剩余高度，弹层又顶到窗口最高。
                    if (!_revealed)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _showQr
                                      ? l10n.walletBackupQrShowHint
                                      : l10n.walletBackupShowHint,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1E2A44),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 切换入口（老板 2026-12-14）：文字网格 ↔ 二维码；品牌蓝暗示
            // 可点击。切换后回到模糊态，不会停留在显露状态
            Center(
              child: TextButton(
                onPressed: () => setState(() {
                  _showQr = !_showQr;
                  _revealed = false;
                }),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF2271F7),
                ),
                child: Text(_showQr
                    ? l10n.walletBackupSwitchToWords
                    : l10n.walletBackupSwitchToQr),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 助记词二维码（老板 2026-12-14）：内容为**空格分隔的助记词原文**——
/// 多数移动钱包扫码后可直接识别导入；专用编码标准（UR/BCR）是二期的事。
/// 默认模糊 + 半透明防旁窥，长按由调用方的 GestureDetector 控制清晰显示。
class _BlurredQr extends StatelessWidget {
  const _BlurredQr({required this.data, required this.revealed});

  final String data;

  /// true = 清晰显示；false = 模糊 + 半透明（防旁窥、防截屏误留）。
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedOpacity(
        opacity: revealed ? 1.0 : 0.55,
        duration: const Duration(milliseconds: 120),
        child: ImageFiltered(
          imageFilter: revealed
              ? ImageFilter.blur(sigmaX: 0, sigmaY: 0)
              : ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: QrImageView(
            data: data,
            size: 240,
            backgroundColor: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// 私钥原文（私钥导入账户）：64 位 hex 是**一整串**而不是 24 个「词」，
/// 用等宽字体整段展示（可换行），同样默认模糊+半透明，长按才清晰。
class _BlurredPrivateKey extends StatelessWidget {
  const _BlurredPrivateKey({required this.keyHex, required this.revealed});

  final String keyHex;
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
        child: Center(
          // 限宽到二维码同尺寸（老板 2026-12-15）：64 位 hex 不再拉满弹层
          // 宽度，自然多分几行，视觉与旁边二维码区一致
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                keyHex,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 16,
                  height: 1.6,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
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

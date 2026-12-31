/// 钱包向导：创建 / 导入助记词账户（2026-12-03，阶段2；2026-12-04 布局复刻
/// einz SetupPage：左上 Logo+「DAWN Wallet」、右上常驻主菜单、步骤页白卡
/// 内容区 + 底部「上一步/下一步」+ 进度圆点）。
///
/// 流程（对应 todo.md 的 wizard 页）：
///   0. 入口页：创建 / 导入两张左右并排卡片（einz 空间入口页同款布局）
///   1. 备份确认（创建流）：抄写助记词 → 确认页逐词校验
///   2. 命名：给账户起名（默认「我的钱包」）
///
/// 完成后把账户写入 WalletStore 并回调 [onDone]（启动门据此进资产页）。
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../brand_logo.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../theme/brand_tokens.dart';
import '../theme/type_tokens.dart';
import '../widgets/address_scan_dialog.dart';
import '../widgets/brand_gradient_background.dart';
import '../widgets/clickable.dart';
import '../widgets/main_menu.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import '../widgets/menu_scrim.dart';
import '../widgets/reveal_eye_button.dart';
import 'wallet_core.dart';
import 'private_key.dart';
import 'ton_native.dart';
import 'wallet_backup_sheet.dart' show MnemonicWordsGrid;
import 'wallet_store.dart';
import 'watch_address.dart'
    show derivedForWatchAddress, detectWatchAddress, isBech32Address;

/// 流程页页码从 1 起（0 = 入口页）；创建流 3 页、导入流 2 页。

class WalletWizard extends StatefulWidget {
  const WalletWizard({super.key, required this.onDone, this.db});

  /// 完成回调（参数 = 新账户 id）。由启动门接住并切到资产页。
  final ValueChanged<String> onDone;

  /// 测试注入用本地库；生产由 StartupGate / 资产页传共享实例。
  final LocalDatabase? db;

  @override
  State<WalletWizard> createState() => _WalletWizardState();
}

class _WalletWizardState extends State<WalletWizard> {
  /// 多语言文案（各步骤页共用）。
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  /// 当前页：0 = 入口页，1.. = 流程页（创建流与导入流各自编号）。
  int _page = 0;

  /// 创建 = 先展示助记词再校验；导入 = 直接输入。null = 停在入口页。
  _Flow? _flow;

  /// 导入/确认页共用输入：等长打码控制器（多行暗码，见 [_MaskedTextController]）。
  final _importController = _MaskedTextController();

  /// 导入的助记词是否 TON 原生格式（2026-12-13 并列账户方案）：
  /// 导入页校验时识别，_finish 建账户时写进 credentialType。
  bool _importedTonNative = false;

  /// 导入的是 32 字节 hex 私钥（2026-12-15 自动识别）：新建账户时
  /// credentialType 写 privateKey，mnemonic 存规范化后的 key hex。
  bool _importedPrivateKey = false;

  final _nameController = TextEditingController();
  bool _ackedBackup = false;
  String? _error;

  /// 备份步骤页：助记词网格当前是否处于「长按显示」状态。
  bool _showMnemonicRevealed = false;

  /// 导入/确认页输入框的明文查看态（共用 _importController，合并一处）：
  /// 助记词/私钥默认暗码，右侧小眼睛点按看 3 秒、长按持续显示（老板 2026-12-31）。
  bool _importRevealed = false;

  /// 小眼睛焦点节点：skipTraversal → 桌面 TAB 不打断输入框切换（同 PassphraseField）。
  late final FocusNode _importRevealFocusNode =
      FocusNode(skipTraversal: true, debugLabel: 'wizard-mnemonic-reveal');

  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;

  @override
  void dispose() {
    _importController.dispose();
    _nameController.dispose();
    _importRevealFocusNode.dispose();
    super.dispose();
  }

  void _startFlow(_Flow flow) {
    setState(() {
      _flow = flow;
      _page = 1;
      _error = null;
      _ackedBackup = false;
      // 上一轮导入识别出的格式必须归零：导入 TON 原生词 → 返回 → 改点
      // 「创建新钱包」时，生成的 BIP39 词会被 TON 校验判为无效而卡在
      // 命名页（2026-12-13 评审 P1）。
      _importedTonNative = false;
      _importedPrivateKey = false;
      _importRevealed = false;
      _importController.clear();
      _updateImportMask();
      if (flow.isCreate) flow.generated = generateMnemonic();
    });
  }

  /// 同步输入框打码态：观察地址是公开地址不遮，其余凭据默认打码，
  /// 仅在 [_importRevealed] 为真时显明文。
  void _updateImportMask() {
    _importController.masked = !(_flow?.isWatchOnly ?? false) && !_importRevealed;
  }

  void _setImportRevealed(bool value) {
    setState(() {
      _importRevealed = value;
      _updateImportMask();
    });
  }

  void _back() {
    // 第一步回入口页：流程与页码一起归零（漏归 _page 会对 null 的 _flow 解引用）
    if (_page <= 1) {
      setState(() {
        _flow = null;
        _page = 0;
      });
    } else {
      setState(() {
        _page -= 1;
        _importRevealed = false;
      });
    }
    _updateImportMask();
    _error = null;
  }

  Future<void> _finish() async {
    final flow = _flow!;
    final existing = await WalletStore.loadAccounts();
    // 账户 id：8 位随机（非助记词哈希——避免同助记词可关联）
    final id = List.generate(
        8, (_) => '0123456789abcdef'[Random.secure().nextInt(16)]).join();
    final name = _nameController.text.trim().isEmpty
        ? l10n.wizardDefaultAccountName
        : _nameController.text.trim();
    if (flow.isWatchOnly) {
      final info = detectWatchAddress(flow.generated);
      if (info == null) {
        setState(() => _error = l10n.wizardInvalidWatchAddress);
        return;
      }
      final derived = derivedForWatchAddress(info);
      final account = WalletAccount(
        id: id,
        name: name,
        mnemonic: '', // 观察账户无任何签名凭据
        nextIndex: 1,
        credentialType: credentialTypeWatchOnly,
        watchAddress: derived.watchAddress,
        watchChain: info.chain,
        derivedAddresses: derived,
        derivedFingerprint: WalletStore.watchDerivedFingerprint(
          derived.watchAddress,
          info.chain,
        ),
        order: existing.length,
        createdAt: DateTime.now(),
      );
      await WalletStore.saveAccount(account);
      if (mounted) {
        widget.onDone(account.id);
        if (Navigator.of(context).canPop()) Navigator.pop(context);
      }
      return;
    }
    // 兜底校验按格式分流：BIP39 走 validateMnemonic，TON 原生走
    // isTonNativeMnemonic（两套词表/校验和互斥，2026-12-13 并列账户方案）。
    // 创建流新生成的词一定是 BIP39：即使 flag 因任何路径残留也不认（防御）。
    final privateKey = !flow.isCreate && _importedPrivateKey;
    final tonNative = !flow.isCreate && _importedTonNative;
    final valid = privateKey
        ? isValidPrivateKeyScalar(flow.generated)
        : tonNative
            ? isTonNativeMnemonic(flow.generated)
            : validateMnemonic(flow.generated);
    if (!valid) {
      setState(() => _error = privateKey
          ? l10n.wizardInvalidPrivateKey
          : l10n.wizardInvalidMnemonic);
      return;
    }
    // 防重复已前置到导入输入页「下一步」（老板 2026-12-20）：那时就弹
    // 对话框拦截，不再等到命名页才报。
    final account = WalletAccount(
      id: id,
      name: name,
      mnemonic: flow.generated,
      nextIndex: 1, // index 0 立即派生为默认卡号
      credentialType: privateKey
          ? credentialTypePrivateKey
          : tonNative
              ? credentialTypeTonNative
              : credentialTypeBip39,
      // 新账户排到末尾（老板 2026-12-12）：order 默认 0 会和第一个账户撞号，
      // 拖过一次之后（order 0..n-1）新钱包会被 _sortedAccounts 插到第 2 位。
      // 取现有账户数 = 最后一名 + 1，与币种「最新加的排最下方」同口径。
      order: existing.length,
      createdAt: DateTime.now(),
    );
    await WalletStore.saveAccount(account);
    if (mounted) {
      widget.onDone(account.id);
      // 路由推入的向导（资产页「添加账户」）完成后自动退出回资产页；
      // 冷启动内嵌的向导没有可弹路由（canPop=false），由 onDone 切换页面
      if (Navigator.of(context).canPop()) Navigator.pop(context);
    }
  }

  /// 助记词同时符合 BIP39 与 TON 原生格式时，让用户选语义（2026-12-13 P1）。
  /// 返回 true = TON 原生，false = BIP39，null = 取消（留在导入页）。
  /// 2026-12-15 重设计：改底部弹层（SheetFrame 同款外框，关闭钮/下滑即取消）；
  /// 去掉取消钮，两个格式做成**完全平等**的等宽同款按钮——不暗示优先级。
  Future<bool?> _askImportFormat() {
    return showDawnBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      builder: (dialogContext) => SheetFrame(
        child: SafeArea(
          child: Padding(
            // 顶部 14（与其他 SheetFrame 弹层同口径，老板 2026-12-28）
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.wizardMnemonicFormatTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.wizardMnemonicFormatHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 20),
                // 两个格式左右并列（老板 2026-12-15）：等宽同款，平等不暗示。
                // 不用 stretch——弹层主轴高度不受限，会把 infinite 高度传给按钮
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: Text(
                          l10n.wizardMnemonicFormatBip39,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: Text(
                          l10n.wizardMnemonicFormatTon,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
  }

  /// 凭据是否已被导入过（老板 2026-12-20：前置到输入页拦截）。
  /// 私钥按规范化 hex 比且只在私钥账户之间比，避免与助记词误判。
  Future<bool> _isDuplicateCredential({
    required bool privateKey,
    required String normalized,
  }) async {
    final existing = await WalletStore.loadAccounts();
    return existing.values.any((a) {
      if (privateKey) {
        return isPrivateKeyAccount(a) &&
            normalizePrivateKeyHex(a.mnemonic) == normalized;
      }
      if (isPrivateKeyAccount(a)) return false;
      return a.mnemonic.trim().toLowerCase() == normalized;
    });
  }

  Future<void> _next() async {
    final flow = _flow!;
    // 每轮「下一步」先清红字，再按当前页校验（einz 同款：校验失败红字停留本页）
    setState(() => _error = null);
    // 导入输入页：校验通过进命名页（输入写入 flow.generated，_finish 统一从这里取）。
    // 先按 BIP39 校验（dawn 多链主格式），失败再按 TON 原生助记词识别
    // （2026-12-13 并列账户方案：tonNative 账户仅 TON 链）。
    // 粘贴的助记词常见多行（wallet.ton.org 按行导出）：先归一化所有空白
    // （换行/制表/连续空格 → 单空格），否则校验和必失败。
    if (!flow.isCreate && _page == 1) {
      if (flow.isWatchOnly) {
        final info = detectWatchAddress(_importController.text);
        if (info == null) {
          setState(() => _error = l10n.wizardInvalidWatchAddress);
          return;
        }
        final canonical = derivedForWatchAddress(info).watchAddress;
        final existing = await WalletStore.loadAccounts();
        final duplicate = existing.values.any(
          (a) {
            if (!isWatchOnlyAccount(a)) return false;
            // bech32 大小写不敏感（评审 2026-12-26 补修）：兼容大写粘贴与
            // 存量大写地址，防止绕过重复检测建出第二个观察账户；
            // EVM/TON 地址已由各自解析器归一，走精确比较
            if (isBech32Address(canonical) ||
                isBech32Address(a.watchAddress)) {
              return a.watchAddress.toLowerCase() == canonical.toLowerCase();
            }
            return a.watchAddress == canonical;
          },
        );
        if (duplicate) {
          setState(() => _error = l10n.wizardDuplicateWatchAddress);
          return;
        }
        setState(() {
          flow.generated = canonical;
          _page = 2;
        });
        return;
      }
      // 私钥自动识别（老板 2026-12-15）：先用**原始 trim 文本**判 hex 形状，
      // 不能先做空白归一化——带空格的 hex 不该被悄悄修正成合法私钥。
      // BIP39 词之间有空格，不可能匹配 64 位 hex 正则，回落原助记词流程。
      final rawKeyInput = _importController.text.trim();
      if (isRawPrivateKey(rawKeyInput)) {
        if (!isValidPrivateKeyScalar(rawKeyInput)) {
          setState(() => _error = l10n.wizardInvalidPrivateKey);
          return;
        }
        // 私钥风险告知弹窗已删（老板 2026-12-20：多此一举），识别为合法
        // 私钥后直接进入命名页；重复私钥在当前页就弹框拦截
        final normalized = normalizePrivateKeyHex(rawKeyInput);
        if (await _isDuplicateCredential(
            privateKey: true, normalized: normalized)) {
          // 不弹窗，红字直接提示在输入框下方（老板 2026-12-20）
          setState(() => _error = l10n.wizardDuplicatePrivateKey);
          return;
        }
        setState(() {
          flow.generated = normalized;
          _importedPrivateKey = true;
          _importedTonNative = false;
          _page = 2;
        });
        return;
      }
      // 压缩 WIF（2026-12-15 补）：解出 32 字节标量后与 hex 同一路径；
      // 未压缩 WIF 拒绝——Legacy 地址用非压缩公钥，本项目派生是压缩口径。
      final wif = decodeWifPrivateKey(rawKeyInput);
      if (wif != null || isWifLike(rawKeyInput)) {
        if (wif == null) {
          setState(() => _error = l10n.wizardInvalidPrivateKey);
          return;
        }
        if (!wif.compressed) {
          setState(() => _error = l10n.wizardUncompressedWif);
          return;
        }
        // 同上：重复私钥在当前页就弹框拦截
        if (await _isDuplicateCredential(
            privateKey: true, normalized: wif.hex)) {
          // 不弹窗，红字直接提示在输入框下方（老板 2026-12-20）
          setState(() => _error = l10n.wizardDuplicatePrivateKey);
          return;
        }
        setState(() {
          flow.generated = wif.hex;
          _importedPrivateKey = true;
          _importedTonNative = false;
          _page = 2;
        });
        return;
      }
      final text = normalizeMnemonic(_importController.text);
      final bip39Valid = validateMnemonic(text);
      final tonValid = isTonNativeMnemonic(text);
      // 重复助记词在输入页就弹框拦截，不再等命名页（老板 2026-12-20）
      if (bip39Valid || tonValid) {
        if (await _isDuplicateCredential(
            privateKey: false, normalized: text)) {
          setState(() => _error = l10n.wizardDuplicateMnemonic);
          return;
        }
      }
      // 两种格式都能解读（TON 用 BIP39 词表，24 词短语约有 1/256 概率也
      // 过 BIP39 校验和）：此时静默挑一个就是导错钱包——TON 词当成 BIP39
      // 会派生出一整套空地址。让用户选语义（2026-12-13 评审 P1）。
      if (bip39Valid && tonValid) {
        final tonNative = await _askImportFormat();
        if (!mounted || tonNative == null) return; // 取消：留在本页
        setState(() {
          flow.generated = text;
          _importedTonNative = tonNative;
          _importedPrivateKey = false; // 退回本页重输助记词时清掉私钥标记
          _page = 2;
        });
        return;
      }
      if (bip39Valid || tonValid) {
        setState(() {
          flow.generated = text;
          _importedTonNative = tonValid;
          _importedPrivateKey = false; // 同上：私钥/助记词两种语义互斥
          _page = 2;
        });
      } else {
        setState(() => _error = l10n.wizardInvalidMnemonic);
      }
      return;
    }
    switch (_page) {
      case 1:
        // 创建流展示页：勾选确认才放行（按钮已 disable，这里兜底）
        if (_ackedBackup) setState(() => _page = 2);
      case 2 when flow.isCreate:
        // 创建流确认页：须与生成的助记词一致
        if (normalizeMnemonic(_importController.text) ==
            normalizeMnemonic(flow.generated)) {
          setState(() => _page = 3);
        } else {
          setState(() => _error = l10n.wizardMnemonicMismatch);
        }
      default:
        _finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCreate = _flow?.isCreate ?? true;
    // 整个 Scaffold 包进蒙版：菜单弹出时连 AppBar 一起变暗（einz 1e09358b 同款）
    return MenuScrim(
      visible: _menuOpen,
      child: Scaffold(
      // AppBar 透明并浮在渐变上：body 渐变容器延伸到屏幕顶部（einz 同款结构）
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // 滚动时 Flutter 会给 AppBar 套 scrolledUnderElevation 蒙版（资产页
        // 同款问题，2026-12-07 已在资产页修过）：设 0 保持常驻透明
        scrolledUnderElevation: 0,
        // 不覆盖 foregroundColor：返回箭头/主菜单用主题默认深色，与标题文字及
        // 资产页/锁屏页一致（原先写白，和深色标题撞色，老板 2026-12-07）
        // 自带 BackButton 默认带「返回」tooltip；本 app 沿用 einz 策略不要
        // tooltip（除非有特殊价值），换成空 tooltip 的显式按钮。
        // 仅当向导是被路由推入的（如资产页「添加账户」）才显示返回箭头；
        // 首次启动的向导由启动门内嵌、无可弹路由，不显示（否则按钮点了没反应）
        automaticallyImplyLeading: false,
        leading: Navigator.of(context).canPop()
            ? Padding(
                // 高亮区离窗口边缘留 8px，并垂直居中成 48×48 圆形——与右侧
                // 主菜单按钮同款（老板 2026-12-15：只加左内边距时 leading
                // 槽高 56 会把 IconButton 拉成 48×56 的竖胶囊，顶部还贴着
                // AppBar 上沿，按压背景直接顶到屏幕边角）
                padding: const EdgeInsets.only(left: 8),
                child: Center(
                  child: IconButton(
                    icon: Icon(
                      Theme.of(context).platform == TargetPlatform.iOS ||
                              Theme.of(context).platform ==
                                  TargetPlatform.macOS
                          ? Icons.arrow_back_ios_new_rounded
                          : Icons.arrow_back,
                      semanticLabel: AppLocalizations.of(context)?.back,
                    ),
                    tooltip: '',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              )
            : null,
        // titleSpacing:0 去掉框架默认 16px，让 Logo 左边距与资产页一致
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 与资产页/锁屏页同款：Logo 可点开「关于」，高亮区离窗口 8px
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Clickable(
                onTap: () => showWalletAboutSheet(context),
                // 高亮：42×42 圆角正方形，高度与标题高亮一致（28 Logo + 四周 7 留白）
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.all(7),
                  child: BrandLogo(
                    size: 28,
                    background: BrandLogo.navyBackground,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // 与资产页同款标题字体（20 是主题默认值，资产页显式 17/w700）
            // 与资产页/锁屏页同款：全局共用 l10n 标题（arb 改一处全 app 生效）
            Text(l10n.appPageTitle,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ],
        ),
        // 右上角常驻主菜单（语言/关于/退出，资产页同款）
        actions: [
          // 向导页不显示锁屏按钮（老板 2026-12-19 改判，撤回 2026-12-07 的
          // 「向导页也接入」决策）：首次进向导就能点锁钮进 PIN 设置不合理；
          // 设 PIN 改由资产页入口承担。已设 PIN 后的自动锁屏不依赖此按钮——
          // 根部执法器（AppLockEnforcer）盖在任何页面/弹窗之上照锁。
          WalletMainMenuButton(
            onOpened: () => setState(() => _menuOpen = true),
            onCanceled: () => setState(() => _menuOpen = false),
          ),
        ],
      ),
      body: Container(
        // 品牌渐变：电蓝 → 薰衣草紫 → 玫粉（共享组件，老板 2026-12-06 调色）
        decoration: BrandGradientBackground.decoration,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
            child: _constrainWizardWidth(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // AppBar 浮于渐变上：内容从工具栏高度下方开始
                const SizedBox(height: kToolbarHeight),
              // 进度圆点：仅流程页显示（入口页无步骤概念）
              if (_page >= 1) _buildProgressDots(),
              const SizedBox(height: 24),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  // 顶部锚定：表单贴着进度条，键盘弹出只收缩底部空白
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey('$_flow-$_page'),
                    child: _page == 0
                        ? _buildEntryPage()
                        : Align(
                            // 卡片按内容自适应高度：窗口高时白卡不拉满到底边
                            // （勾选行下方留渐变底，老板 2026-12-09）；窗口矮时
                            // Align 给的 loose 高度约束配合页内 Flexible 网格
                            // 内部滚动
                            alignment: Alignment.topCenter,
                            child: Container(
                              // 渐变背景上的白色内容卡（einz 同款：柔和投影浮起）
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x1A000000),
                                    blurRadius: 24,
                                    offset: Offset(0, 10),
                                  ),
                                ],
                              ),
                              padding: EdgeInsets.fromLTRB(
                                20,
                                20,
                                20,
                                // 导入页 paste/scan 到卡片下边缘 20→10（老板
                                // 2026-12-20），其余步骤页保持 20
                                !_flow!.isCreate && _page == 1 ? 10 : 20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                // 卡片按内容自适应高度，不预先拉长（einz 同款）
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    // 各步骤页自管滚动（备份页：网格内部滚动、
                                    // 勾选行常驻——整页滚动会让小窗口下勾选行
                                    // 沉到屏外，老板 2026-12-09）
                                    child: _buildStep(isCreate),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 底部导航：仅流程页显示（入口页无上一页，点卡片即进下一页）
              if (_page >= 1)
                Row(
                  children: [
                    TextButton(
                      onPressed: _back,
                      // 渐变上白字（不可用时白色半透明）
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white54,
                        // 悬浮/点击高亮背景与右侧「下一步」同尺寸：FilledButton
                        // 全局主题是 96x50 + StadiumBorder，TextButton 默认只有
                        // 64x40，不齐会明显小一圈（老板 2026-12-04）。只对齐
                        // 几何，配色仍保持低强调的白字。
                        minimumSize: const Size(96, 50),
                        shape: const StadiumBorder(),
                      ).copyWith(
                        // 默认悬浮色是 primary 蓝 8%，叠在蓝渐变上几乎看不见：
                        // 改用白色半透明，悬浮/按下时高亮清晰可见
                        overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
                          if (states.contains(WidgetState.pressed)) return Colors.white24;
                          if (states.contains(WidgetState.hovered) ||
                              states.contains(WidgetState.focused)) {
                            return Colors.white12;
                          }
                          return null;
                        }),
                      ),
                      child: Text(l10n.wizardBack),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _isNextBlocked ? null : _next,
                      // 深色电蓝底上白字（默认 onPrimary 在渐变背景上对比不足）
                      style: FilledButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white54,
                      ),
                      child: Text(_isDonePage ? l10n.wizardDone : l10n.wizardNext),
                    ),
                  ],
                ),
            ],
            )),
          ),
        ),
      ),
      ),
    );
  }

  /// 桌面宽窗口下把向导内容（进度点 + 白卡 + 上一步/下一步）一起限宽并横向居中
  ///（einz 同款，老板 2026-12-07）。只限白卡的话，宽屏上底部按钮会留在窗口
  /// 两端、与卡片脱节。窄屏（<640）不受影响，照旧吃满。
  Widget _constrainWizardWidth(Widget child) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: child,
      ),
    );
  }

  bool get _isDonePage =>
      _page >= 1 && _flow != null && (_flow!.isCreate ? _page == 3 : _page == 2);

  /// 展示页未勾选确认时，下一步暂不可用。
  bool get _isNextBlocked =>
      _flow != null && _flow!.isCreate && _page == 1 && !_ackedBackup;

  /// 进度圆点指示器：不计入口页——流程页第 1 页点亮第 1 点（老板 2026-12-04）。
  /// 创建流 3 点（展示/确认/命名），导入流 2 点（输入/命名）。
  Widget _buildProgressDots() {
    final total = _flow!.isCreate ? 3 : 2;
    final current = _page - 1; // 流程页页码从 1 起，圆点从 0 起
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < total; i++)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // 渐变背景上的白色圆点（已到达纯白，未到白色半透明）
              color: i <= current ? Colors.white : Colors.white54,
            ),
          ),
      ],
    );
  }

  /// 步骤页标题 + 说明（einz _stepHeader 同款：居中大标题 + 灰色说明）。
  /// hint 传 null 则不渲染小标题（导入页 2026-12-19：腾空间给输入框）。
  /// bottomGap：标题/说明到下方内容的间距，导入页要收紧（老板 2026-12-19）。
  Widget _stepHeader(String title, {String? hint, double bottomGap = 20}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.2),
        ),
        if (hint != null) ...[
          const SizedBox(height: 8),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        SizedBox(height: bottomGap),
      ],
    );
  }

  /// 入口页：标题/说明 + 左右两张卡片（创建/导入，einz 空间入口页同款布局）。
  Widget _buildEntryPage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepHeader(l10n.wizardWelcomeTitle, hint: l10n.wizardWelcomeHint),
        const SizedBox(height: 12),
        // 左右两张卡片：创建（品牌电蓝 + 加号）/ 导入（薰衣草 + 下载）。
        // 不能用 crossAxisAlignment.stretch——入口页在无界高度容器里
        //（einz 2026-09-11 真机报告）；等高由 _EntryCard 固定高度保证
        Row(
          children: [
            Expanded(
              child: _EntryCard(
                icon: const Icon(Icons.add_circle_outline,
                    size: 44, color: BrandTokens.activeColor),
                label: l10n.wizardCreateCardTitle,
                subtitle: l10n.wizardCreateCardSubtitle,
                backgroundColor: const Color(0xFFE8F0FF),
                accentColor: BrandTokens.activeColor,
                onTap: () => _startFlow(_Flow.create()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _EntryCard(
                icon: const Icon(Icons.download_outlined,
                    size: 44, color: Color(0xFF8B7CF6)),
                label: l10n.wizardImportCardTitle,
                subtitle: l10n.wizardImportCardSubtitle,
                backgroundColor: const Color(0xFFF0EDFF),
                accentColor: const Color(0xFF8B7CF6),
                onTap: () => _startFlow(_Flow.import()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // 观察地址（只读账户）：只跟踪余额与历史，不持私钥、不能交易
        _EntryCard(
          icon: const Icon(Icons.visibility_outlined,
              size: 36, color: Color(0xFF2E9E8F)),
          label: l10n.wizardWatchCardTitle,
          subtitle: l10n.wizardWatchCardSubtitle,
          backgroundColor: const Color(0xFFE9F7F4),
          accentColor: const Color(0xFF2E9E8F),
          height: 104,
          onTap: () => _startFlow(_Flow.watchOnly()),
        ),
      ],
    );
  }

  /// 当前流程页内容（入口页之外）。
  Widget _buildStep(bool isCreate) {
    if (!isCreate) {
      // 导入/观察流：输入（1）→ 命名（2）
      return _page == 1 ? _buildImportPage() : _buildNamePage();
    }
    // 创建流：展示（1）→ 确认（2）→ 命名（3）
    return switch (_page) {
      1 => _buildShowMnemonicPage(),
      2 => _buildConfirmPage(),
      _ => _buildNamePage(),
    };
  }

  Widget _buildShowMnemonicPage() {
    final words = _flow!.generated.trim().split(RegExp(r'\s+'));
    return Column(
      // mainAxisSize.min：白卡外层 Align 给的是 loose 高度约束，缺了这个
      // Column 会贪满全部可用高度，白卡仍被拉到卡片底边（老板 2026-12-09）
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepHeader(l10n.wizardBackupTitle, hint: l10n.wizardBackupHint),
        const SizedBox(height: 8),
        // 网格用 loose Flexible：窗口高时按内容自然高度、勾选行紧跟其下；
        // 窗口矮时被压缩、内部滚动，勾选行仍留在屏内（老板 2026-12-09）。
        // 长按手势包在滚动视图外层，滚动/长按互不干扰。
        // 「长按显示助记词」提示直接以清晰胶囊浮在模糊网格上（老板
        // 2026-12-14，与复现弹层同款）：长按后浮层消失、露出清晰内容，
        // 不再有红字警示切换。必须用 Positioned.fill 定位——非定位的
        // Center 会把 Stack 撑满剩余高度把页面顶到最高（复现弹层实测）。
        Flexible(
          child: GestureDetector(
            onLongPressStart: (_) =>
                setState(() => _showMnemonicRevealed = true),
            onLongPressEnd: (_) =>
                setState(() => _showMnemonicRevealed = false),
            onLongPressCancel: () =>
                setState(() => _showMnemonicRevealed = false),
            child: Stack(
              children: [
                SingleChildScrollView(
                  child: MnemonicWordsGrid(
                    words: words,
                    revealed: _showMnemonicRevealed,
                  ),
                ),
                if (!_showMnemonicRevealed)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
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
                              l10n.walletBackupShowHint,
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
        const SizedBox(height: 16),
        // 白卡是 DecoratedBox：ListTile 的选中底色/ink 画在最近 Material 上，
        // 不自带 Material 会被卡片背景盖掉（Flutter debug 断言也会报）
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              setState(() => _ackedBackup = !_ackedBackup);
              _error = null;
            },
            // 悬停手型（InkWell 默认箭头，入口卡 _EntryCard 同款写法）
            mouseCursor: SystemMouseCursors.click,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              // 底部留白：大窗口时勾选行不紧贴卡片底边（即上一步/下一步
              // 按钮上方，老板 2026-12-09）
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
              // Center 保证「勾选框+文字」整体居中（外层 Column stretch 拉满宽）
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _ackedBackup,
                      onChanged: (v) {
                        setState(() => _ackedBackup = v ?? false);
                        _error = null;
                      },
                    ),
                    // Flexible 让长文案（英文）自动折行，避免 Row 溢出报错
                    Flexible(
                      child: Text(l10n.wizardBackupAck,
                          textAlign: TextAlign.center),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmPage() {
    // 与导入页同款：输入框随内容自动长高/缩短（老板 2026-12-20），起步
    // 3 行，顶端最多长到白卡底部、顶住 Back/Next 才转内部滚动。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 不显示小标题（老板 2026-12-20）：腾空间给输入框
        _stepHeader(l10n.wizardConfirmTitle),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _importController,
                  // 等宽字体（老板 2026-12-31）：• 与字母/数字同宽，
                  // 明暗切换不换行跳动、宽度不变
                  style: monospaceStyle(Theme.of(context).textTheme.bodyMedium),
                  // 打码由 _MaskedTextController 等长替换实现（Flutter 原生
                  // obscureText 强制单行，不能用于多行助记词框）
                  // minLines 起步 3 行，maxLines null = 随内容生长；
                  // 滚动视图给无界高度，输入框永不被压缩
                  minLines: 3,
                  maxLines: null,
                  decoration: InputDecoration(
                    // 创建流只接受助记词，不用导入页的「Mnemonic or private key」
                    // （老板 2026-12-20）
                    labelText: l10n.wizardConfirmMnemonicLabel,
                    // 背景 hint（老板 2026-12-20）：提示 12 词、空格或换行分隔
                    hintText: l10n.wizardConfirmMnemonicHint,
                    suffixIcon: RevealEyeButton(
                      revealed: _importRevealed,
                      onRevealChanged: _setImportRevealed,
                      focusNode: _importRevealFocusNode,
                      semanticLabel: l10n.revealPassword,
                    ),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
                // 同导入页：红字独立多行显示，不被 errorText 截断
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 单次导入输入的最大字符数（2026-12-15）：24 词助记词最长约 215 字符，
  /// 私钥 hex/WIF 约 52–66 字符；512 留足余量又能挡住误贴整篇文章。
  static const int _maxImportChars = 512;

  /// 观察地址允许的字符集（老板 2026-12-31）：禁止空格与回车，只保留
  /// detectWatchAddress 目前支持的所有链地址字符——
  /// EVM / BTC(base58, bech32) / Solana 为 [0-9A-Za-z]，
  /// TON friendly 为 base64url（额外 - _），TON raw 为 `0:<hex>`（额外 :）。
  static final RegExp _watchAddressAllowed = RegExp(r'[0-9A-Za-z_:-]');
  static final RegExp _watchAddressDisallowed = RegExp(r'[^0-9A-Za-z_:-]');

  /// 整串覆盖写入导入输入框（粘贴/扫码共用）。超过最大字符数拒绝写入并
  /// 返回 false（手动输入由 TextField.maxLength 的格式化器即时截断，直接赋
  /// text 会绕过去；粘贴/扫码超限不静默截断，由调用方提示用户）。
  /// 2026-12-30：撤回 2026-12-29 的粘贴追加——体验后老板拍板改回全覆盖。
  bool _setImportText(String value) {
    // 粘贴/扫码绕过 inputFormatters，观察地址需同口径剔除空白与非法字符
    if (_flow?.isWatchOnly ?? false) {
      value = value.replaceAll(_watchAddressDisallowed, '');
    }
    if (value.length > _maxImportChars) return false;
    _importController.text = value;
    _importController.selection =
        TextSelection.collapsed(offset: value.length); // 光标移到末尾
    return true;
  }

  Widget _buildImportPage() {
    final watchOnly = _flow?.isWatchOnly ?? false;
    // 输入框 + 红字 + 粘贴/扫码整组可滚动（老板 2026-12-19）：原先只有
    // TextField 套 Flexible，键盘弹出时它被压到一两行甚至看不见，而下面的
    // 按钮还钉在原地。现在 Flexible 给整组一个有界高度，组内部滚动；
    // 输入框拿到的是无界高度，按 minLines:3 起步、随内容自然长高，不再被压扁。
    // mainAxisSize.min 让白卡先按内容收起，长高到顶住 Back/Next 才转内部滚动。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 说明到输入框总间距 20+12=32 → 8+8=16，减半（老板 2026-12-19）。
        // 其中 8 放滚动视图内：全局 OutlineInputBorder 的浮动标签有一半画在
        // 输入框顶边之上，这块 padding 让它在滚动视口内完整显示；不能改用
        // Clip.none——那会让滚动内容溢出视口、盖住标题和主菜单。
        _stepHeader(
          watchOnly ? l10n.wizardWatchTitle : l10n.wizardImportTitle,
          bottomGap: 8,
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _importController,
                  // 等宽字体（老板 2026-12-31）：明暗切换宽度不变，地址也逐字符对齐
                  style: monospaceStyle(Theme.of(context).textTheme.bodyMedium),
                  // 打码由 _MaskedTextController 接管（观察地址不打码）
                  // 2 行起步、随内容生长（老板 2026-12-20；2026-12-31：观察
                  // 地址虽禁空格/回车，超长地址仍靠自动换行让输入框长高）
                  minLines: 2,
                  maxLines: null,
                  maxLength: _maxImportChars,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  // 输入层过滤：粘贴/扫码在 _setImportText 里同口径清洗
                  inputFormatters: watchOnly
                      ? [FilteringTextInputFormatter.allow(_watchAddressAllowed)]
                      : null,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: watchOnly
                        ? l10n.wizardWatchAddressLabel
                        : l10n.wizardMnemonicLabel,
                    // 背景 hint（老板 2026-12-19）：明示三种可导入格式
                    hintText: watchOnly
                        ? l10n.wizardWatchHint
                        : l10n.wizardImportHint,
                    counterText: '', // 不显示字数计数器
                    // 仅凭据输入给小眼睛（点按 3 秒 / 长按持续显示）
                    suffixIcon: watchOnly
                        ? null
                        : RevealEyeButton(
                            revealed: _importRevealed,
                            onRevealChanged: _setImportRevealed,
                            focusNode: _importRevealFocusNode,
                            semanticLabel: l10n.revealPassword,
                          ),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
                // 校验失败红字（老板 2026-12-15）：errorText 显示空间受限会
                // 截断长文案（如私钥格式说明），改为独立多行红字块自动换行
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                // 粘贴/扫码快捷入口（老板 2026-12-15）：图标下带小字标注，
                // 与转账弹层的动作钮同款——省去切系统输入法长按粘贴的步骤
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _wizardAction(
                      context,
                      icon: Icons.content_paste,
                      label: l10n.assetPagePasteAction,
                      onTap: _pasteMnemonic,
                    ),
                    const SizedBox(width: 24),
                    _wizardAction(
                      context,
                      icon: Icons.qr_code_scanner,
                      label: l10n.assetPageScanAction,
                      onTap: _scanMnemonicQr,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 从剪贴板读助记词整串**覆盖**写入输入框（2026-12-30 撤回追加方案，
  /// 老板体验后拍板改回全覆盖）；剪贴板为空静默返回。
  Future<void> _pasteMnemonic() async {
    final text = await Clipboard.getData(Clipboard.kTextPlain);
    final value = text?.text?.trim();
    if (value == null || value.isEmpty || !mounted) return;
    if (!_setImportText(value)) {
      setState(() => _error = l10n.wizardInputTooLong);
      return;
    }
    setState(() => _error = null); // 与 onChanged 同款：内容变了就清红字
  }

  /// 扫助记词二维码（老板 2026-12-15）：另一台钱包的助记词二维码直接扫入；
  /// 识别内容整串写入输入框，格式校验交给既有的下一步校验。标题用专用
  /// 键——扫的是助记词不是地址（code review 2026-12-15）。
  Future<void> _scanMnemonicQr() async {
    final code = await showDialog<String>(
      context: context,
      builder: (context) =>
          AddressScanDialog(title: l10n.wizardScanQrTitle),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    if (!_setImportText(code.trim())) {
      setState(() => _error = l10n.wizardInputTooLong);
      return;
    }
    setState(() => _error = null); // 与 onChanged 同款：内容变了就清红字
  }

  Widget _buildNamePage() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _stepHeader(l10n.wizardNameTitle),
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.wizardAccountNameLabel),
          ),
          // 后台校验失败红字（如同助记词已存在），固定在卡片最下方（einz 同款）
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(
                color: Colors.red,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 向导流程状态。
class _Flow {
  _Flow.create() : isCreate = true, isWatchOnly = false;

  _Flow.import() : isCreate = false, isWatchOnly = false;

  _Flow.watchOnly() : isCreate = false, isWatchOnly = true;

  /// 创建 = 先展示助记词再校验；导入 = 直接输入。
  final bool isCreate;

  /// 观察地址 = 只导入公开地址跟踪余额/历史，不持凭据。
  final bool isWatchOnly;

  /// 生成的助记词（创建流）/ 用户输入的助记词（导入流）。
  String generated = '';
}

/// 入口页卡片（einz _EntryCard 同款：固定高度、48 高图标槽位保证两张卡
/// 标签不错位、列居中布局）。
class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.backgroundColor,
    required this.accentColor,
    required this.onTap,
    this.height = 132,
  });

  final Widget icon;
  final String label;
  final String subtitle;
  final Color backgroundColor;
  final Color accentColor;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 图标槽位固定 48 高：两张卡图标列高一致，标签不会差 1px（einz 同款）
                SizedBox(height: 48, child: Center(child: icon)),
                const SizedBox(height: 12),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: accentColor.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 多行「暗码」输入框控制器（老板 2026-12-31）：Flutter 原生 `obscureText`
/// 断言 `maxLines == 1`，与向导助记词/私钥框的多行自适应长高（2026-12-20）
/// 冲突。这里用**等长打码**：内部保留真实文本，暴露给 EditableText 的
/// `value.text` 把每个非空白 UTF-16 码元替换成一个 •（空格/换行原样保留），
/// 长度、光标 offset、换行位置与真实文本 1:1 对齐；输入/粘贴/删除按同一最小
/// 替换区间映射回真实文本。明文态由 [masked] 切换，配合 RevealEyeButton
/// 点按 3 秒 / 长按显示。
class _MaskedTextController extends TextEditingController {
  static const String _obscuringCharacter = '•';
  static const int _space = 0x20;
  static const int _tab = 0x09;
  static const int _lf = 0x0A;
  static const int _cr = 0x0D;

  String _realText = '';
  bool _masked = false;

  bool get masked => _masked;

  set masked(bool value) {
    if (_masked == value) return;
    _masked = value;
    super.value = TextEditingValue(
      text: _displayText,
      selection: super.value.selection,
      composing: TextRange.empty,
    );
  }

  /// 业务侧（校验/识别）永远读到真实文本。
  @override
  String get text => _realText;

  /// 渲染必须走 [value.text]（显示串）而不是 [text]（真实串）：
  /// TextEditingController.buildTextSpan 默认用 `text` getter 构造 TextSpan，
  /// 不覆盖这里会导致界面直接回显明文、小眼睛失去效果。
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) =>
      TextSpan(style: style, text: value.text);

  @override
  set text(String newText) {
    _realText = newText;
    super.value = TextEditingValue(
      text: _displayText,
      selection: TextSelection.collapsed(offset: newText.length),
      composing: TextRange.empty,
    );
  }

  String get _displayText => _masked ? _mask(_realText) : _realText;

  String _mask(String source) {
    final dot = _obscuringCharacter.codeUnitAt(0);
    return String.fromCharCodes(source.codeUnits.map((unit) =>
        unit == _space || unit == _tab || unit == _lf || unit == _cr
            ? unit
            : dot));
  }

  @override
  set value(TextEditingValue newValue) {
    if (!_masked) {
      _realText = newValue.text;
      super.value = newValue;
      return;
    }
    // 显示串与真实串等长：求旧显示串 → 新显示串的最小替换区间，
    // 把同一区间套到真实串上（新敲入的字符原样写入，已有 • 不动）。
    final oldDisplay = super.value.text;
    final newDisplay = newValue.text;
    final minLen = oldDisplay.length < newDisplay.length
        ? oldDisplay.length
        : newDisplay.length;
    var prefix = 0;
    while (prefix < minLen &&
        oldDisplay.codeUnitAt(prefix) == newDisplay.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < minLen - prefix &&
        oldDisplay.codeUnitAt(oldDisplay.length - 1 - suffix) ==
            newDisplay.codeUnitAt(newDisplay.length - 1 - suffix)) {
      suffix++;
    }
    final inserted = newDisplay.substring(prefix, newDisplay.length - suffix);
    _realText = _realText.substring(0, prefix) +
        inserted +
        _realText.substring(oldDisplay.length - suffix);
    super.value = TextEditingValue(
      text: _displayText,
      selection: newValue.selection,
      composing: newValue.composing,
    );
  }
}

/// 图标 + 图标下小字标注的动作钮（老板 2026-12-15）：向导导入流的
/// 粘贴/扫码入口，与转账弹层的动作钮同款样式。反馈收编 [Clickable]
/// （老板 2026-12-29：不再自维护 hover/press 状态机），图标文字保持
/// primary 色；反馈遮罩在白卡上用黑系统一档。
Widget _wizardAction(
  BuildContext context, {
  required IconData icon,
  required String label,
  required VoidCallback? onTap,
}) {
  final colors = Theme.of(context).colorScheme;
  return Clickable(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22, color: colors.primary),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colors.primary),
          ),
        ],
      ),
    ),
  );
}

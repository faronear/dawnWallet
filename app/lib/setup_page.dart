import 'dart:async';
import 'widgets/menu_metrics.dart';
import 'dart:convert';
import 'dart:io' show exit, Platform;
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:einz_shared/einz_shared.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'widgets/about_sheet.dart';
import 'widgets/cancel_button.dart';
import 'widgets/dialog_keyboard.dart';
import 'brand_logo.dart';
import 'chat_page.dart';
import 'data/app_lock.dart';
import 'data/demo_space.dart';
import 'data/local_database.dart';
import 'data/locale_settings.dart';
import 'data/server_config.dart';
import 'data/vault_session.dart';
import 'error_text.dart';
import 'l10n/app_localizations.dart';
import 'widgets/top_notice.dart';
import 'widgets/passphrase_field.dart';
import 'widgets/cute_house_icon.dart';

/// 向导角色（第 0 步选择）：创建新空间 / 加入现有空间。
/// （密保信封导入线 2026-10-19 整条删除——信封页自 2026-09-09 起只剩回头路，
///  粘贴内容不被消费，见 worklog；Space Key 接入现仅邀请链接 + 共享口令两路径。）
enum _WizardRole { create, join }

/// 设置页：一次性配置（生成通道凭证 → 建立/加入空间 → 获得 Space Key → 设置启动锁）。
///
/// 全部走 Multiverse（v2）闭环，**不再有 v1 的通道登记与邀请码**（2026-09-15 P1 收敛）：
/// - create（第一个使用者）：`POST /spaces` 一步完成通道登记 + 签发空间会话 →
///   设接入口令托管 Space Key → 进聊天页（邀请由聊天页顶栏调 `/spaces/{id}/join-tokens`
///   生成链接/二维码；口令由加入方另行输入）；
/// - join：邀请链接/token → preflight → 口令取钥 → `POST /spaces/join` 登记通道 + 发会话。
/// 会话由 create/join 直接签发（绑定该 Space），无需再单独登记。
class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    this.db,
    this.probeServer,
    this.preflightOverride,
    this.joinOverride,
    this.createOverride,
    this.authOverride,
    this.keyPairOverride,
    this.existingPin,
    this.onCompleted,
    this.escrowOverride,
  });

  /// 测试注入用；默认新建（生产路径）。
  final LocalDatabase? db;

  /// 服务器探测回调（测试注入 fake 保 golden 稳定）；默认用真实 probeServer。
  /// Multiverse：返回 /health 的探测结果（协议版本、能力清单，以及"最低 App
  /// 版本"——后者由 main.dart 的版本闸消费）；/health 不再返回 member 表，
  /// 角色改由空间入口页让用户选择。
  final Future<ServerHealth> Function(String server)? probeServer;

  /// Multiverse join preflight 注入（测试用；默认真实 ApiClient.preflightJoin）。
  final Future<SpaceJoinPreflight> Function(String token)? preflightOverride;

  /// Multiverse join 提交注入（测试用；默认真实 ApiClient.joinSpace）。
  final Future<SpaceJoinResult> Function(String token)? joinOverride;

  /// Multiverse create 提交注入（测试用；默认真实 ApiClient.createSpace）。
  final Future<SpaceCreateResult> Function()? createOverride;

  /// 测试注入：challenge-response 认证（生产走真实 ApiClient.challenge/verify；
  /// 注入后不发起网络请求，供 golden 走 PIN/跳过路径）。
  final Future<SessionResult> Function(EntranceKeyPair kp, String enrolledEntranceId)? authOverride;

  /// 测试注入：固定通道密钥对（登记/认证需要确定性密钥；生产传 null 则自动生成。
  /// 名字步骤的密钥信息卡已移除——技术细节不展示给用户）。
  final EntranceKeyPair? keyPairOverride;

  /// 测试注入：替换 escrow 服务（join 口令验证；fake 可模拟口令对/错/未托管）。
  final KeyEscrowService Function(String server)? escrowOverride;

  /// 多空间「再加一个空间」：非空 = 本机已设锁屏码（新空间沿用它，向导不再问一次）。
  /// 单空间首次配置时传 null（照旧在向导里设/跳过）。
  final String? existingPin;

  /// 多空间：完成回调——把新空间的凭证交给调用方（由它 addSpace + 决定去哪），
  /// 取代原先"完成即 pushReplacement 进聊天页"的硬编码。null = 旧行为。
  final Future<void> Function(AppLockPayload payload)? onCompleted;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  String? _autoEntranceNameCache; // 登记用设备型号缓存（避免重复走平台通道）
  final _creatorName = TextEditingController(); // 首条通道：第一个用户的名字
  String? _myGender; // create 步骤 1：我的性别（'male'/'female'，登记时随 creator_name 同步服务端）
  String? _genderError; // 性别未选提醒（红字显示在选项卡下方；选中即清除）
  // 群聊一期（2026-10-03）：create 不再预置伴侣（v3）——原 _peerNameCtrl/
  // _peerGender/_peerGenderError/_buildStepPeer 已删；partner 加入时自填名字
  // 2026-10-03/04：join 按 purpose 分流——'invite' = 开**新身份**（步骤 2 填
  // 自己的名字/性别，复用 _creatorName/_myGender）；'attach' = 进**已有身份**
  // （身份由 token 的 target 决定、服务端自动解析，无名字页）。身份选择页已删。
  String? _joinPurpose; // preflight 返回的 token 类型（'invite'|'attach'；null=未验证）
  // 群聊一期（2026-10-04 老板拍板「不支持升格」）：create 第 2 步选秘境类型
  // （'duo' 双人 | 'group' 群组）——**创建时定死、之后永不改变**，所以这一页
  // 是单向的、必须在建空间之前问。null = 还没选（必选，拦住不让继续）。
  String? _spaceKind;
  String? _spaceKindError;
  // 群聊一期（2026-10-03）：preflight 带回的"谁发的链接 / 空间现在几个人"——
  // 替代被删掉的「选择身份（对方是谁）」页，是加入者唯一的知情入口。
  String? _joinInviterName;
  int _joinMemberCount = 0;
  /// attach 流：要进入的那个身份的显示名 + 是不是签发者自己（决定文案：
  /// "我在另一台设备接入" vs "别人帮我找回"）。名字不能靠字符串比——允许同名。
  String? _joinTargetName;
  bool _joinTargetIsIssuer = false;
  /// 目标空间的类型（preflight 下发；'duo'|'group'）。加入完成后落进 per-space
  /// 资料，供「切换我的秘境」卡片配色——不必等聊天页拉一次 /space。
  String? _joinSpaceMode;
  final _spaceId = TextEditingController(); // 真实 spaceId（enroll/扫码/托管返回后填入）
  final _escrowPassphrase = TextEditingController();
  // create 首条通道：口令二次确认（避免设错口令后无法再入）。join 是验证已有
  // 口令，无需确认，故仅 create 用。
  final _escrowPassphraseConfirm = TextEditingController();
  // 接入口令强度（仅 create 设置时校验；join 是验证已有口令不限制，避免历史短口令
  // 被新规则挡在门外）。策略唯一来源：shared 的 passphrase_policy.dart。

  final _joinTokenCtrl = TextEditingController(); // 加入通道时填的一次性通道码（或整条邀请链接）
  // 键盘遮挡处理：
  // 方案 1（聚焦即滚出性别卡）：名字/伴侣名输入框聚焦时把性别卡滚入可见区；
  // 方案 2（点下一步收键盘并滚到警告）：_nextStep 先收键盘再把红字警告滚入可见区。
  // 均 iOS/Android 通用：仅用 Flutter 框架 API Scrollable.ensureVisible /
  // FocusScope.unfocus，依赖 Scaffold 的 resizeToAvoidBottomInset——
  // Android 已配 adjustResize，行为同 iOS。
  final _nameFocus = FocusNode();
  // 其余步骤的「首框」节点：切步骤后由 [_focusFirstFieldOfStep] 显式 requestFocus
  final _passphraseFocus = FocusNode(); // create 第 2 步 / join 第 3 步（共享口令）
  final _inviteFocus = FocusNode(); // join 第 1 步（通道码）
  final _myGenderRevealKey = GlobalKey();
  // Multiverse join：preflight 验证通过的 token（后续步骤/最终提交用）与
  // 空间显示名（进入聊天页的对方名字）
  String _joinToken = '';
  // preflight 返回的 spaceId：**验口令用**（POST /spaces/{id}/key-escrow 不消费
  // token，故可在 joinSpace 之前反复试口令；joinSpace 才消费一次性 token——
  // 老板 2026-09-12：输错口令不该烧 token，也不该导致重输正确口令仍被拒）
  String? _joinSpaceId;
  // 已成功 join 的 token（用于跳过重复 joinSpace——一次性 token 不能消费两次）。
  // 群聊一期（2026-10-03）：身份选择删除，join 身份由 purpose 决定，无需记录 slot
  String? _joinedToken;
  // 通道码（join token）是否已通过 preflight。通过后置 true：输入框锁为只读，
  // 且再点「下一步」不再重复校验——token 已被 joinSpace 消费，重校验必然失败
  // （老板 2026-09-12）
  bool _joinTokenVerified = false;



  bool _probeFailed = false;
  bool _probeDone = false; // 探测已成功（区分"探测中"与"已就绪"——入口页显示条件）
  bool _probeSlow = false; // 持续失败（超过静默期）→ splash 显示"正在连接 <地址>"小字（排障用，非报错）
  int _probeFailCount = 0;
  // 静默期：前 N 次探测失败不显示任何文字（与"在连"无区别，老板 2026-09-18）；
  // 超过后 splash 底部浮现"正在连接 <地址>"小字。探测 4s/次 × 5 ≈ 20s。
  static const int _probeSlowAfter = 5;
  bool _legacyServer = false; // Multiverse：服务器协议版本不支持 spaces（旧 v1 服务器）
  Timer? _probeRetryTimer; // 探测失败后的自动重试定时器（连上即停止并自动进入）

  // 向导状态：角色分流 + 步骤索引 + 跨步骤共享数据
  _WizardRole? _role;
  int _step = 0;
  /// 已做过"切步骤后交还焦点"的 (角色, 步骤) 标记，避免每帧重复处理。
  String _focusedStepKey = '';
  EntranceKeyPair? _keyPair;
  Uint8List? _spaceKey;
  String? _sessionToken;
  int _joinKeyVersion = 1; // join 口令验证时记录的 Space Key 版本（_verifyJoinPassphrase 填充）
  String? _status; // 后台报告的错误提示（红字，显示在底部按钮下方）
  String? _localError; // 本地校验错误提示（红字，显示在输入框下方）
  bool _busy = false;

  /// 通道登记结果（服务端分配的真实 entranceId/memberId/spaceId）。
  /// 认证（challenge）与进聊天页一律用它，不用本地临时 entranceId。
  EntranceBinding? _enroll;

  /// create 自举失败（服务器已有空间通道）时为 true → 展示改用"加入"的引导。
  bool _bootstrapFailed = false;

  @override
  void dispose() {
    _nameFocus.dispose();
    _passphraseFocus.dispose();
    _inviteFocus.dispose();
    _creatorName.dispose();
    _spaceId.dispose();
    _escrowPassphrase.dispose();
    _escrowPassphraseConfirm.dispose();
    _joinTokenCtrl.dispose();
    _probeRetryTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // 方案 1：名字输入框聚焦时，键盘升起后把性别卡滚入可见区（见 _revealGender）。
    // 群聊一期（2026-10-03）：伴侣名字页已删，不再监听 _peerNameFocus
    _nameFocus.addListener(_onNameFocusChange);
    _initServer();
    _autoGenerateKey(); // 对齐 TUI：本地无通道记录即自动生成公私钥，无需用户点按钮
  }

  /// 自动生成通道密钥（本地无记录时调用；不阻塞 UI，完成后刷新通道名步骤）。
  Future<void> _autoGenerateKey() async {
    if (_keyPair != null || _busy) return;
    final override = widget.keyPairOverride;
    if (override != null) {
      setState(() => _keyPair = override);
      return;
    }
    setState(() => _busy = true);
    try {
      final pair = await EntranceKeyPair.generate(
          entranceId: 'dev-mobile'); // 本地占位 id；登记后一律以服务端分配的真实 id 为准
      if (!mounted) return;
      setState(() => _keyPair = pair);
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = AppLocalizations.of(context)!.setupPageKeyGenFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 服务器地址初始化：读持久化值（无则默认 einz.tic.cc）→ 快速探测。
  /// Multiverse：探测成功不再按 /health member 表自动判定 create/join——停留
  /// 在空间入口页由用户选择（新建空间 / 输入邀请链接加入）；旧服务器
  /// （protocol_version 非 multiverse）标记 _legacyServer 提示升级。
  /// 无法连接 → splash 底部浮现"正在连接 <地址>"小字并自动重试（降低小白负担）。
  Future<void> _initServer() async {
    try {
      final probe = widget.probeServer ?? probeServer;
      final health = await probe(effectiveServer);
      final ok = health.ok;
      final pv = health.protocolVersion;
      if (!mounted) return;
      setState(() {
        _probeFailed = !ok;
        _probeDone = ok;
        if (!ok) _probeFailCount++;
        if (_probeFailCount >= _probeSlowAfter) _probeSlow = true;
        _legacyServer = ok && !pv.contains('multiverse');
        if (ok && _role == null) {
          _step = 0; // 入口页（角色由用户选择）
        }
      });

      // 服务端未就绪（probe 正常返回 ok=false，不抛异常）：启动自动重试，
      // 一旦就绪自动进入向导（不必等用户手动输地址）
      if (!ok) _startProbeRetry();
    } catch (e) {
      // 探测初始化异常（如 SQLite 锁竞争）→ 标记探测失败（可见），
      // 避免无限停留在检测页转环（自动重试会把它拉回来）。
      // 注意：技术细节（如 SqliteException）不展示给用户（老板要求）——
      // 本地库已配 busy_timeout/WAL 容错，此处只给友好提示 + 自动重试。
      if (!mounted) return;
      debugPrint('Einz setup init failed: $e');
      setState(() {
        _probeFailed = true;
        _status = AppLocalizations.of(context)!.setupPageInitFailed;
      });
      _startProbeRetry(); // 启动自动重试：一旦连上自动进入，不必等用户手动输地址
    }
  }

  /// 探测失败后启动自动重试：每 4 秒重新探测，一旦成功即停止并自动进入向导。
  void _startProbeRetry() {
    _probeRetryTimer?.cancel();
    _probeRetryTimer = Timer.periodic(const Duration(seconds: 4), (_) => _reprobe());
  }

  /// 周期性重试探测：成功 → 停止重试并自动进入（复用 _initServer 的角色判定）。
  ///
  /// 每轮重试**先回候选列表重选一次地址**（老板 2026-09-21）：启动那一刻若网络
  /// 没就绪，[resolveServer] 会把地址钉死在兜底主域名，此后只死磕它就再也用不上
  /// 备用入口——而"启动那一刻"恰好是网络最可能还没通的时候。重选后
  /// `正在连接 <地址>` 那行小字也随之更新（排障时能看出在试哪个入口）。
  /// 开发覆盖（`--server` / 编译期 dart-define）不动：那种情况是人为指定地址，
  /// 不该被候选列表劫持。
  Future<void> _reprobe() async {
    if (_busy || !mounted) return;
    if (!isDevServer) {
      final picked = await resolveServer(null, probe: widget.probeServer);
      if (!mounted) return;
      if (picked != effectiveServer) {
        setState(() => effectiveServer = picked); // 换入口：小字提示同步更新
      }
    }
    final probe = widget.probeServer ?? probeServer;
    final health = await probe(effectiveServer);
    final ok = health.ok;
    final pv = health.protocolVersion;
    if (!mounted) return;
    if (ok) {
      _probeRetryTimer?.cancel();
      _probeRetryTimer = null;
      setState(() {
        _probeFailed = false;
        _probeDone = true;
        _probeSlow = false;
        _legacyServer = !pv.contains('multiverse');
        if (_role == null) _step = 0; // 入口页（角色由用户选择）
      });
    } else {
      _probeFailCount++;
      // 超过静默期才提示（老板 2026-09-18：前几次失败与"在连"无区别，不打扰；
      // 持续失败则给出中性小字"正在连接 <地址>"，便于远程排障区分 app 卡死与网络问题）
      if (!_probeSlow && _probeFailCount >= _probeSlowAfter) {
        setState(() => _probeSlow = true);
      }
    }
    // 失败：保持失败提示，等待下一轮重试（不 setState，避免每 4 秒重建一次）
  }

  // 旧版四路径方法（_generateKey/_importAndAuth/_generateSpaceKeyAndAuth/
  // _escrowAccess 等）已重构为向导步骤（_buildStep* 系列，见下方各场景实现），
  // 认证/托管/二维码逻辑按步骤迁移重建。

  /// 本步骤「第一个输入框」的焦点节点（没有输入框的步骤返回 null）。
  /// PIN 步骤已移除（老板 2026-10-19）：create/join 的步骤 4 原是 PIN，现在
  /// 口令页就是最后一个输入页。
  FocusNode? _firstFieldNodeOfStep() {
    if (_role == null) return null;
    return switch (_role!) {
      _WizardRole.create => switch (_step) {
          1 => _nameFocus, // 我的名字
          // 2 = 秘境类型（只有两张卡片，没有输入框）
          3 => _passphraseFocus, // 共享口令
          _ => null,
        },
      _WizardRole.join => switch (_step) {
          1 => _inviteFocus, // 通道码
          // 2 = 名字/性别页（名字框自带 autofocus，无需显式交焦点）
          3 => _passphraseFocus,
          _ => null,
        },
    };
  }

  /// 切步骤/角色后，**显式**把焦点交给新步骤的第一个输入框。
  ///
  /// 为什么不能只靠 `autofocus`（老板 2026-09-23 实测：切到新步骤不聚焦、键盘不弹）：
  /// 步骤体外面套着 `AnimatedSwitcher`，过渡的 200ms 里**旧步骤仍在树上**——旧输入框
  /// 既持有焦点、自己又带 `autofocus`，于是新框插入时"scope 已有焦点"→ 它的 autofocus
  /// 被忽略；等旧框移除、焦点退回 scope 时已经没人再请求 → 焦点停在 scope 上。
  /// 试过"先 unfocus 再让 autofocus 生效"也不行：此时树上新旧两个框都带 autofocus，
  /// scope 会挑到正在退场的那一个。所以这里直接点名新步骤的节点。
  void _focusFirstFieldOfStep() {
    final key = '$_role-$_step';
    if (key == _focusedStepKey) return;
    _focusedStepKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _firstFieldNodeOfStep()?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    _focusFirstFieldOfStep();
    final l10n = AppLocalizations.of(context)!;
    // 探测中/失败（角色未判定）→ 品牌启动屏——全屏粉蓝渐变 + 上半部旋转 Logo
    // （无文字）；无 AppBar/菜单/服务器输入框（老板决策 2026-09-08）。
    // 探测成功但角色未选（Multiverse 入口页）不在此列——走下方 Scaffold，
    // 由 _buildStep 显示空间入口页（新建/加入选择）。
    if (_role == null && !_probeDone) return _buildSplashScreen();
    return Scaffold(
      // AppBar 透明并浮在渐变上：body 渐变容器延伸到屏幕顶部（含 AppBar 与
      // 状态栏区域），整屏共用同一个渐变矩形——修复之前 AppBar flexibleSpace
      // 与 body 各自独立渐变导致的抬头栏/正文衔接处颜色突变
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent, // 露出 body 延伸上来的渐变
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(),
            const SizedBox(width: 10),
            Flexible(
              child: Text(_appBarTitle(l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          // 右上角菜单：语言切换 + 退出（全丢恢复按老板决策已移除，仅 TUI 保留）
          PopupMenuButton<String>(
            // tooltip:'' 压掉 Material 内置默认提示"Show menu/显示菜单"
            // （老板 2026-10-24：删 tooltip 决策的漏网——不传时框架自动加默认）
            tooltip: '',
            // 菜单按钮：框架内部用 InkWell 且不接受 mouseCursor 参数，只能自己包一层
            // （覆盖视觉上的可点区＝图标本身；外圈 12px 留白仍是箭头）
            icon: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: const Icon(Icons.menu),
            ),
            onSelected: (value) {
              // 等菜单 Route 完全关闭再动作（避免 MenuRoute/DialogRoute 交叉卸载断言）
              Future<void>.delayed(const Duration(milliseconds: 300), () {
                if (!mounted) return;
                if (value == 'locale') _showLocalePicker();
                if (value == 'about') _openAboutPage();
                if (value == 'exit') _showExitAppDialog();
              });
            },
            itemBuilder: (context) {
              // 行内左侧标签用稍淡色，与右侧当前值文字（默认 onSurface 深色）区分
              final labelStyle =
                  TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
              // 语言当前值：取实际生效 locale 的语言码 → 中文/English 名
              final langCode = Localizations.localeOf(context).languageCode;
              return [
                PopupMenuItem(mouseCursor: SystemMouseCursors.click,
                  height: kMenuRowHeight,
                  value: 'locale',
                  child: Row(
                    children: [
                      Text(l10n.chatPageMenuLocaleLabel, style: labelStyle),
                      const Spacer(),
                      Text(kLocaleLabels[langCode] ?? langCode),
                    ],
                  ),
                ),
                const PopupMenuDivider(height: kMenuDividerHeight),
                // 关于与退出一组（都在分割线下方，退出垫底）
                PopupMenuItem(mouseCursor: SystemMouseCursors.click,
                  height: kMenuRowHeight,
                  value: 'about',
                  child: Text(l10n.chatPageMenuAbout, style: labelStyle),
                ),
                PopupMenuItem(mouseCursor: SystemMouseCursors.click,
                  height: kMenuRowHeight,
                  value: 'exit',
                  child: Row(
                    children: [
                      Text(l10n.chatPageMenuExit, style: labelStyle),
                      const Spacer(),
                      // 右侧退出图标：与聊天页一致（老板 2026-09-18）
                      Icon(Icons.logout, size: 18, color: labelStyle.color),
                    ],
                  ),
                ),
              ];
            },
          ),
        ],
      ),
      body: Container(
        // 与首屏启动屏同款粉蓝渐变（老板决策 2026-09-08：向导页沿用品牌渐变）
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3BAFFD), Color(0xFFD6529C)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // extendBodyBehindAppBar 下 AppBar 浮动于渐变上：内容从工具栏
                // 高度下方开始（避免与抬头 logo/标题重叠）
                const SizedBox(height: kToolbarHeight),
                // 进度圆点仅向导步骤内显示；完成页（_step == _stepCount）不算进度之一
                // （五个步骤都结束了——老板 2026-09-13）
                if (_step < _stepCount) _buildProgressDots(),
                // 进度条与输入区之间留白约等于大标题（30 号字，行高≈36px）的两倍
                // （顶部锚定：键盘弹出时 resizeToAvoidBottomInset 只收缩底部空白
                // 并把底部导航顶到键盘上方——输入区不会被覆盖/压缩）
                if (_step < _stepCount) const SizedBox(height: 72),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    // 顶部锚定：默认 AnimatedSwitcher 用 Stack alignment.center 会把
                    // 输入表单垂直居中在页面正中——改为 topCenter 让表单贴着进度条，
                    // 键盘弹出时 resizeToAvoidBottomInset 只收缩底部空白，输入区不被顶起
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.topCenter,
                      children: [...previousChildren, ?currentChild],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('$_role-$_step'),
                      // 渐变背景上的白色内容卡：表单可读性 + 品牌层次。
                      // 完成页（done 步骤）例外：不包白卡——直接呈现粉蓝渐变
                      // 背景（欢迎对话框盖住全页，老板决策 2026-09-08）
                      child: _step >= _stepCount
                          ? SingleChildScrollView(child: _buildStep())
                          : Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x33000000), // 柔和投影（渐变上浮起）
                                    blurRadius: 24,
                                    offset: Offset(0, 10),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                // 卡片按内容自适应高度，不预先拉长（老板要求 2026-09-09）：
                                // 有后台报错时卡片仅多出一行红字，Flexible 保证内容超高时
                                // 仍可滚动而不溢出
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: SingleChildScrollView(child: _buildStep()),
                                  ),
                                  // 后台报告的错误提示（红字）固定在卡片最下方：
                                  // 白底上清晰可读（渐变背景上对比不足看不清）
                                  if (_status != null) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      _status!,
                                      style: const TextStyle(
                                        color: Colors.red,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // 底部导航：角色判定后显示（含异常退到检测页 _step==0 的兜底——
                // 此时也有"下一步"可回到步骤 1，杜绝无路可走）。
                // Multiverse join 步骤 1（token 页）也显示"下一步"——触发 preflight
                // 校验（v1 身份卡点击自动前进的例外已随身份页删除而移除）。
                // 完成页（_step == _stepCount）不显示：欢迎弹窗（唯一「开始聊天」
                // 按钮）盖住全页，背后的"上一步/完成"纯属视觉干扰（老板 2026-09-13）。
                if (_role != null && _step < _stepCount)
                  Row(
                    children: [
                      // 第 1 页（选择页）无上一步；步骤 1（create=关于我 / join=通道码）
                      // 起可回退——步骤 1 回到第 1 页选择页（老板 2026-09-11）
                      TextButton(
                        onPressed: _step >= 1 ? _backStep : null,
                        // 渐变上白字（不可用时白色半透明）
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white54,
                        ),
                        child: Text(l10n.wizardBack),
                      ),
                      const Spacer(),
                      // 所有步骤显示"下一步"（create 步骤 2 的下一步触发自动自举登记），
                      // 完成页（_step == _stepCount）显示"完成"。
                      // 原 PIN 步骤的「跳过」按钮已随 PIN 步移除（老板 2026-10-19）——
                      // 跳过设锁成为唯一路径，不需要单独的按钮提示。
                      if (_step < _stepCount)
                        FilledButton(
                          onPressed: _nextStep,
                          child: Text(l10n.wizardNext),
                        )
                      else
                        FilledButton(
                            onPressed: _finish, child: Text(l10n.wizardDone)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- 向导框架 ----------

  /// 步骤总数（角色由探测自动判定：create=首条通道 / join=后续通道）。
  ///
  /// **PIN 步骤已从向导彻底删除**（老板 2026-10-19：删掉只有好处——必设时代的
  /// 遗留位置，可选时代没有拆掉；锁屏码随时能在秘境菜单里补设）。
  int get _stepCount {
    switch (_role) {
      case _WizardRole.create:
        // 名字(1) → 类型(2) → 口令(3) → 完成(4)。共 3 个输入页 + 完成页 = 4。
        return 4;
      case _WizardRole.join:
        // invite = token/名字/口令/done；attach = token/口令/done——**页码沿用
        // invite 的编号**（token=1、口令=3、done=4，attach 由 token 页直接跳到口令页、
        // 跳过 2）。stepCount 恒为 4：若按"少一页"记 3，口令步（3）会撞上 done 判定
        // （_step == _stepCount）被当成完成页——底部按钮消失、chrome 变 done 样式。
        return 4;
      case null:
        return 1;
    }
  }

  /// 本机已设锁屏码（多空间再加一个空间）：PIN 是 Vault 级的，不该每加一个空间
  /// 重设一次——页面只提示"沿用当前锁屏码"，且不再 setPin/savePlain（那会用
  /// 单空间包覆盖 Vault，把其他空间弄丢）。
  bool get _lockAlreadySet => widget.existingPin != null;

  /// 页眉标题（AppBar）：系列标题（如「Einz 秘境：认领中」；第 0 步未选角色时显示引导语）。
  String _appBarTitle(AppLocalizations l10n) {
    if (_role == null || _step == 0) return l10n.wizardStartTitle;
    switch (_role!) {
      case _WizardRole.create:
        return l10n.wizardAppBarCreate;
      case _WizardRole.join:
        return l10n.wizardAppBarJoin;
    }
  }

  /// 进度圆点指示器：共 4 点 = 第 1 页空间入口页（角色选择）+ 3 个向导内容步骤
  /// （create/join 内容步数相同；老板 2026-09-11：入口页也计为一个点，且第 2 页
  /// 可"上一步"返回选择页）。角色未选（入口页）时同样显示，仅首点亮。
  /// PIN 步骤已移除（老板 2026-10-19）：原 5 点改 4 点。
  Widget _buildProgressDots() {
    // 圆点 i 对应页面 _step == i（i=0 为入口页）：已到达（含当前）纯白，未到半透明
    final progressStep = _step;
    const total = 4;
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
              // 渐变背景上的白色圆点（已完成纯白 / 未到白色半透明）
              color: i <= progressStep ? Colors.white : Colors.white54,
            ),
          ),
      ],
    );
  }

  void _selectRole(_WizardRole role) {
    setState(() {
      _role = role;
      _step = 1;
      _localError = null;
      _genderError = null;
    });
  }

  // 方案 1：名字/伴侣名输入框聚焦（键盘升起）后，把性别卡滚入可见区。
  // alignment=1.0 让性别卡贴着可见区底部、名字框尽量留在顶部，小屏两者都可见。
  void _onNameFocusChange() {
    if (_nameFocus.hasFocus) _revealGender(_myGenderRevealKey, 1.0);
  }

  // 把指定 key 的控件滚入最近滚动视图的可见区；延迟一拍等键盘收起动画结束再算视口
  // （键盘收起后 Scaffold 视口变高，才能把红字警告完整露出来）。
  void _revealGender(GlobalKey key, [double alignment = 0.0]) {
    Future.delayed(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      final ctx = key.currentContext;
      if (ctx == null) return;
      // ctx 在延迟后才从 key.currentContext 取得（已越过键盘收起的异步间隙），
      // 且已校验 mounted，使用安全；下方 // ignore 仅为消除 lint 误报。
      // ignore: use_build_context_synchronously
      Scrollable.ensureVisible(ctx, alignment: alignment, duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
    });
  }

  // 校验失败停留本页时：把当前页的性别红字警告滚入可见区（见 _nextStep 已先收键盘）。
  void _revealCurrentGenderError() {
    GlobalKey? key;
    // 群聊一期（2026-10-03）：create 伴侣页已删 → 仅 create 第 1 步有性别卡
    if (_role == _WizardRole.create && _step == 1) {
      key = _myGenderRevealKey;
    }
    if (key != null) _revealGender(key);
  }

  /// 用户名称不合规 → 红字文案（规则见 shared member_name_policy：中英文/数字/
  /// `_`/`-`/emoji，≤32；名字一律是用户输入的，不静默改写）。
  String _nameRuleError(MemberNameViolation violation) {
    final l10n = AppLocalizations.of(context)!;
    return violation == MemberNameViolation.tooLong
        ? l10n.wizardNameTooLongError(kMemberNameMaxLength)
        : l10n.wizardNameInvalidError;
  }

  Future<void> _nextStep() async {
    final l10n = AppLocalizations.of(context)!;
    // 先收起键盘：整页（含性别卡与红字警告）完整露出，避免警告被键盘遮挡，
    // 也保证下方 _revealCurrentGenderError 能把警告滚入变高后的可见区。
    FocusScope.of(context).unfocus();
    // 每轮「下一步」：先把所有红字清空，再统一检查当前页所有输入元素——名字/性别
    // 等各自独立提示（不因第一个未过就跳过其余）；本地可检测的错误 → _localError/
    // _genderError（红字在输入框/选项卡下方）；后台/网络错误 → _status
    // （红字在按钮下方）。旧错误一律不残留（老板要求 2026-09-09）。
    setState(() {
      _localError = null;
      _genderError = null;
      _status = null;
    });
    // ---- 本地校验：收集当前页所有失败，任一失败即停留本页 ----
    String? localError;
    String? genderError;
    var invalid = false;
    // 名字+性别页：create 步骤 1 / join 步骤 2（群聊一期 2026-10-03：invite
    // token 的新成员在此自填名字/性别，复用同一组输入；attach 不经过此页）
    if ((_role == _WizardRole.create && _step == 1) ||
        (_role == _WizardRole.join && _step == 2)) {
      final mine = _creatorName.text.trim();
      if (mine.isEmpty) {
        localError = l10n.wizardNameRequired;
        invalid = true;
      } else if (checkMemberNamePolicy(mine) case final v?) {
        // 用户名称白名单（老板 2026-09-16）：中英文/数字/`_`/`-`/emoji，≤32
        localError = _nameRuleError(v);
        invalid = true;
      }
      if (_myGender == null) {
        genderError = l10n.wizardGenderRequired;
        invalid = true;
      }
    }
    // 类型页（create 步骤 2，2026-10-04）：必选——它是不可逆决定（双人秘境
    // 永远只有两个人、群组秘境永远没有语音通话），不允许空着往下走
    String? spaceKindError;
    if (_role == _WizardRole.create && _step == 2 && _spaceKind == null) {
      spaceKindError = l10n.wizardSpaceKindRequired;
      invalid = true;
    }
    // 口令页（create 步骤 3 / join 步骤 3）
    if ((_role == _WizardRole.create && _step == 3) ||
        (_role == _WizardRole.join && _step == 3)) {
      final pass = _escrowPassphrase.text.trim();
      if (pass.isEmpty) {
        // 两套错误提示：首条通道「必须设置」/ 后续通道「验证」语气（老板要求）
        localError = _role == _WizardRole.join
            ? l10n.wizardJoinPassphraseRequired
            : l10n.setupPageNeedPassphrase;
        invalid = true;
      } else if (_role == _WizardRole.create && pass.isNotEmpty) {
        // 首条通道：口令策略（只要求最短 8 位，见 shared passphrase_policy.dart）；
        // 后续通道（join）是「验证既有口令」，不套策略（老短口令也要能进来）
        if (checkPassphrasePolicy(pass) != null) {
          localError = l10n.wizardPassphraseTooShort;
          invalid = true;
        }
      }
      if (!invalid && _role == _WizardRole.create &&
          _escrowPassphraseConfirm.text.trim() != pass) {
        // 首条通道：口令需二次输入一致（老板要求 2026-09-12）
        localError = l10n.wizardPassphraseMismatch;
        invalid = true;
      }
    }
    if (invalid) {
      setState(() {
        _localError = localError;
        _genderError = genderError;
        _spaceKindError = spaceKindError;
      });
      // 性别未选等红字警告：滚入可见区（键盘已收起，整页露出，用户看得到该怎么改）
      _revealCurrentGenderError();
      return;
    }
    // ---- 后台即时校验（失败停留本页；错误走 _status 红字） ----
    // Multiverse join 第一步（token 页）：token 必须有效（preflight 不消费）
    // 才放行——通过直接进下一页，不再停留显示空间确认卡片。
    // **只校验一次**（老板 2026-09-12 改）：token 一旦通过，输入框即锁为只读，
    // 且后续再点「下一步」不再重复校验——因为进入口令页后 joinSpace 会消费这个
    // 一次性 token，回到本页再校验必然失败（旧行为：老板 2026-09-11 定的"每次
    // 都按当前输入重校验"，在 token 会被消费的前提下会把用户卡死）。
    // 注：口令页（步骤 3）不受影响——每次「下一步」都照旧发后台重新验证口令。
    if (_role == _WizardRole.join && _step == 1 && !_joinTokenVerified) {
      final ok = await _verifyJoinToken();
      if (!mounted) return;
      if (!ok) return;
      // attach token（进已有身份）身份由链接决定，
      // 无名字页——验证通过直跳口令页；invite 落到步骤 2 填自己名字
      if (_joinPurpose == 'attach') {
        setState(() {
          _step = 3; // join 口令页
          _localError = null;
        });
        return;
      }
    }
    // join 口令页（步骤 3）：输入口令必须与首条通道创建时一致（解密 escrow
    // 口令密保箱成功）才放行进 PIN 步骤——错误口令/未托管提示后停留本页
    if (_role == _WizardRole.join && _step == 3) {
      final verified = await _verifyJoinPassphrase();
      if (!mounted) return;
      if (!verified) return;
    }
    // ---- PIN 步骤已删除（老板 2026-10-19：彻底移除，简化向导）----
    // 原先各流程的 PIN 步（create/join=4）承担"设锁 or 跳过/沿用"的提交动作；
    // 现在口令页成为最后一个输入页，「下一步」在这里直接：
    //   · 已设锁（existingPin）→ 沿用现有锁，直接完成
    //   · 未设锁 → 跳过设锁，明文落盘（savePlain）
    // 锁屏码随时能在秘境菜单里补设（chatPagePinLabel）。
    // create 必须自举登记完成（_enroll != null）才触发——_runPinSetup 依赖
    // _enroll 的 entranceId。_enroll == null 时本次「下一步」先跑自举，成功后
    // **同一次点击内**继续 _runPinSetup 完成向导（见下方分支，不需要再点一次）。
    final isLastInputStep = (_role == _WizardRole.create && _step == 3 && _enroll != null) ||
        (_role == _WizardRole.join && _step == 3);
    if (isLastInputStep) {
      // 执行对应 _run*（内部完成前置：登记/认证/Space Key；未设锁则明文落盘）
      if (_role == _WizardRole.create) {
        await _runPinSetup();
      } else {
        await _runJoinAccess();
      }
      return; // _run* 内部推进 _step
    }
    // create 口令页（步骤 3）→ 自动自举登记（登记时上传本人名字/性别 + 空间类型；
    // 通道名已自动设置不再询问）。PIN 步骤已删除（老板 2026-10-19）：自举成功后
    // 口令页就是最后一个输入页，直接走完成路径——不能再落到尾部 _step++（done 页
    // 是空壳，欢迎弹窗只由 _completeWizard 弹，落空即"只有背景没有弹窗"的真机 bug）
    if (_role == _WizardRole.create && _step == 3 && _enroll == null) {
      await _runBootstrap();
      if (!mounted) return;
      if (_enroll == null) return; // 自举失败：留在本步展示错误/改用加入
      await _runPinSetup();
      return;
    }
    setState(() {
      if (_step < _stepCount) _step++; // done 页 = _stepCount（如 create/join 第 6 步）
    });
  }

  void _backStep() {
    setState(() {
      // 各角色步骤 1（create=关于我 / join=通道码）：回到第 1 页空间入口页
      // （清空角色重新选择创建/加入；join 的 token 相关状态一并重置，避免
      // 换角色/重进后残留旧 token 直接跳过校验）
      if (_step == 1) {
        _role = null;
        _step = 0;
        _joinToken = '';
        _joinSpaceId = null; // 一并清：残留旧 spaceId 会拿旧空间去验口令
        _joinedToken = null;
        _joinTokenVerified = false; // 回入口页重选角色：token 状态全部作废
        _joinPurpose = null; // 群聊一期：purpose 一并作废（步骤数随之恢复）
        _localError = null;
        _status = null;
        return;
      }
      // attach 流跳过了名字页（身份由 token 决定），
      // 口令页「上一步」应直接回 token 页——不能落到步骤 2（名字页对本流无意义，
      // 且填了名字也不会被提交）
      if (_role == _WizardRole.join && _step == 3 && _joinPurpose == 'attach') {
        _step = 1;
        _localError = null;
        _status = null;
        return;
      }
      // 步骤 2 及以上：逐级回退（create=名字 / join=名字（invite））
      if (_step > 1) _step--;
      _localError = null;
      _status = null;
    });
  }

  /// 归一化的向导输入步骤页头：大标题（大号醒目，水平居中）+ 解释说明（较小较淡，居中）。
  /// 全向导各输入页统一用此头部，保证视觉与结构一致。
  /// [hint] 是**大标题下方的备注**（可省：没有可说的就只渲染标题，不留空行）。
  /// 注意别把字段标签（如「我的名字…」「我的性别」）塞进这里——那是 [_fieldLabel]。
  Widget _stepHeader(String title, [String? hint]) {
    final note = hint?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            note,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }

  /// 本地校验错误提示（红字，显示在输入框下方、按钮上方）。
  Widget _localErrorHint(String error) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        error,
        style: const TextStyle(
          color: Colors.red,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  /// 按角色+步骤分发到对应步骤页。
  Widget _buildStep() {
    if (_role == null || _step == 0) {
      // Multiverse：探测成功后（角色未选）显示空间入口页；探测中/失败显示启动屏
      return (_probeDone && !_probeFailed) ? _buildStepEntry() : _buildProbing();
    }
    switch (_role!) {
      case _WizardRole.create:
        switch (_step) {
          case 1:
            return _buildStepName();
          case 2:
            // 2026-10-04：秘境类型（双人/群组）——创建时定死、之后不可改
            return _buildStepSpaceKind();
          case 3:
            // PIN 步骤已移除（老板 2026-10-19）：口令页是最后一个输入页，
            // 「下一步」直接完成（跳过设锁或沿用现有锁，见 _nextStep）
            return _buildStepPassphrase();
          default:
            return _buildStepDone();
        }
      case _WizardRole.join:
        switch (_step) {
          case 1:
            return _buildStepJoinToken();
          case 2:
            // 群聊一期（2026-10-03）：身份选择页删除——invite token = 填自己
            // 名字/性别（复用 create 的名字页）；attach 不经过此步（少一页）
            return _buildStepName();
          case 3:
            // PIN 步骤已移除（老板 2026-10-19）：口令页是最后一个输入页
            return _buildStepPassphrase();
          default:
            return _buildStepDone();
        }
    }
  }

  /// 空间入口页（Multiverse：探测成功且角色未选时的第一页，老板 2026-09-10
  /// 确认）：「创建秘境」/「加入秘境」左右两张卡片（2026-09-11 改左右布局）；
  /// 旧服务器（不支持 spaces）顶部显示升级提示。
  Widget _buildStepEntry() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_legacyServer)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFE8E8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              l10n.setupEntryLegacyServer,
              style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13),
            ),
          ),
        _stepHeader(l10n.setupEntryTitle, l10n.setupEntryHint),
        const SizedBox(height: 12),
        // 左右两张卡片：创建（品牌蓝 + 锤子图标）/ 加入（品牌粉 + 可爱小房子——加入后
        // 两人就组成了一个窝/家，老板 2026-09-16）；创建不用加号（易与"加入"混淆，
        // 老板 2026-09-11 改为工具/建造语义图标）
        // 注意：不能用 crossAxisAlignment.stretch——入口页包在 SingleChildScrollView
        // 里（高度无界），stretch 会抛 "BoxConstraints forces an infinite height"
        // 导致卡片不渲染（2026-09-11 真机报告）；等高由 _EntryCard 固定高度保证
        Row(
          children: [
            Expanded(
              child: _EntryCard(
                icon: const Icon(Icons.build_outlined,
                    size: 44, color: Color(0xFF2271F7)),
                label: l10n.setupEntryCreate,
                backgroundColor: const Color(0xFFE3F2FD),
                accentColor: const Color(0xFF2271F7),
                onTap: () => setState(() {
                  _role = _WizardRole.create;
                  _step = 1;
                }),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _EntryCard(
                // 自绘小房子：门窗用卡片底色挖空，所以要把底色传进去
                icon: const CuteHouseIcon(
                  color: Color(0xFFD6529C),
                  background: Color(0xFFFDD6ED),
                ),
                label: l10n.setupEntryJoin,
                backgroundColor: const Color(0xFFFDD6ED),
                accentColor: const Color(0xFFD6529C),
                onTap: () => setState(() {
                  _role = _WizardRole.join;
                  _step = 1;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // 演示秘境入口（2026-10-19，App Store 审核演示通道方案 A）：本地生成、
        // 全离线、不入 Vault——真实新用户也能先逛一圈再决定创建/加入
        Center(
          child: TextButton(
            onPressed: _enterDemo,
            child: Text(
              l10n.setupEntryDemo,
              style: const TextStyle(
                fontSize: 14,
                color: Color(0xFF2271F7), // 品牌蓝：入口页卡片是白底，白字会隐形（老板 2026-10-19）
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 进入演示秘境（DemoSpace）：首次种入演示消息（按设备语言定稿文案），
  /// 然后推一个全离线的聊天页（isDemo=true——不触网、不入 Vault/空间列表）。
  Future<void> _enterDemo() async {
    final l10n = AppLocalizations.of(context)!;
    final db = widget.db ?? LocalDatabase.shared;
    await DemoSpace.ensureSeeded(
      db,
      chinese: l10n.localeName.startsWith('zh'),
    );
    // 演示身份档案（老板 2026-10-20 定）：我=女（粉气泡）、对方 Einz=男（蓝气泡）
    // ——不入 Vault，只写 per-space profile 键，与真实空间互不影响。
    await AppLockService(db).saveProfile(
      spaceId: DemoSpace.spaceId,
      memberName: 'Me',
      peerName: 'Einz',
      entranceName: 'demo',
      myGender: 'female',
      peerGender: 'male',
      mode: 'duo',
    );
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatPage(
        spaceId: DemoSpace.spaceId,
        entranceId: DemoSpace.myEntranceId,
        spaceKey: DemoSpace.spaceKey,
        keyVersion: 1,
        token: 'demo-token', // 演示页不发任何带鉴权请求；占位满足非空参数
        memberName: 'Me',
        entranceName: 'demo',
        peerName: 'Einz',
        enableWs: false,
        isDemo: true,
      ),
    ));
  }

  /// 启动屏（角色未判定时的检测页）：全屏粉蓝品牌渐变 + 上半部旋转 Logo。
  /// 无 AppBar/菜单/服务器输入框，也不显示检测/失败文字（老板要求 2026-09-09：
  /// 保持简洁优美，位置固定在屏幕上半部分）——探测失败由自动重试兜底
  /// （每 4 秒重探，就绪即自动进入向导），全程零打扰。
  /// 例外：持续失败超过静默期（[_probeSlowAfter]）后底部浮现中性小字
  /// "正在连接 <地址>"（排障用，老板折中方案 2026-09-18）。
  Widget _buildSplashScreen() {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: Container(
        // alignment 使内部 Align 撑满全屏 → 渐变 DecoratedBox 铺满整页。
        // （Scaffold body 是宽松约束，RenderProxyBox 尺寸 = child 尺寸；若不加
        // alignment，渐变容器会缩到 Column 宽度，右侧露出背景）
        alignment: Alignment.topCenter,
        decoration: const BoxDecoration(
          // Einz 粉蓝品牌渐变：天蓝（左上）→ 粉（右下），与顶部通知/Logo 同系
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3BAFFD), Color(0xFFD6529C)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // 上半部（约 40% 高度）：旋转 Logo——品牌展示与加载指示二合一，
              // 与 main.dart StartupGate 同尺寸同位置，开屏即定格无跳变
              const Spacer(flex: 2),
              const SpinningBrandLogo(size: 96),
              const Spacer(flex: 3),
              // 持续探测失败时的中性提示（非报错）：默认不显示（前 N 次与
              // "在连"无区别，不打扰）；排障时用户能念出目标地址，区分
              // app 卡死与网络问题（老板折中方案 2026-09-18）
              if (_probeSlow)
                Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: Text(
                    l10n.wizardProbeConnecting(effectiveServer),
                    style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.75)),
                  ),
                )
              else
                const SizedBox(height: 32), // 占位保持 Logo 位置不跳变
            ],
          ),
        ),
      ),
    );
  }

  /// 第 0 步（角色未判定时）：显示探测状态。
  /// 角色由服务器探测自动判定（member 名称表空=首条通道 create，非空=后续通道 join），
  /// 不再让用户手动选择。
  Widget _buildProbing() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.wizardDetectTitle,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(_probeFailed ? l10n.wizardDetectFailed : l10n.wizardDetectHint,
            style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 12),
        if (!_probeFailed) ...[
          const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ),
          ),
        ],
      ],
    );
  }

  // ---- 辅助：认证 / PIN 设置 / 进聊天页 ----

  /// challenge-response 认证，返回 session（PROTOCOL.md §4）。
  /// [enrolledEntranceId] 用登记后服务端分配的真实 id（challenge 要求通道已入网）。
  /// [spaceId] 必填（Multiverse）：签发的 session 绑定该 Space，缺了服务端返回 400
  /// （auth.ts:40-42）。会话过期自动续期也走这里，漏传会把本可自动恢复的消息变成
  /// 永久发送失败（老板 2026-09-22 排查线上红色标签时发现）。
  Future<SessionResult> _authenticate(
    EntranceKeyPair kp,
    String enrolledEntranceId, {
    required String spaceId,
  }) async {
    // 测试注入优先（golden 走 PIN/跳过路径时避免真实网络请求）
    if (widget.authOverride != null) {
      return widget.authOverride!(kp, enrolledEntranceId);
    }
    final s = await sodium();
    final api = ApiClient(effectiveServer);
    final challenge = await api.challenge(enrolledEntranceId, spaceId: spaceId);
    final opened = await sealOpen(
      s,
      base64Decode(challenge.sealedChallenge),
      kp.publicKey,
      kp.privateKey,
    );
    return api.verify(challenge.challengeId, base64Encode(opened));
  }

  /// 打开「关于秘境」底部弹层（版本号 / 服务器地址 / 一句话说明）。
  void _openAboutPage() {
    AboutSheet.show(context);
  }

  /// 退出应用（等价 TUI /exit；向导任意页面可经 ⋯ 菜单退出）：
  /// 确认后彻底关闭应用（不再回 LockPage——未设 PIN 时锁屏不应激活）。
  Future<void> _showExitAppDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final shouldExit = await showEscDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          // Esc/系统返回 = 取消（老板 2026-11-26）：maybePop 被 canPop:false
          // 拦下时程序化补一次 pop(false)，等同点取消；点外面仍被
          // barrierDismissible:false 挡住，误触保护不变。
          if (!didPop) Navigator.of(ctx).pop(false);
        },
        child: AlertDialog(
          // 标题居中（老板 2026-09-25：弹窗标题一律居中，不居左）
          title: Center(child: Text(l10n.chatPageExitTitle)),
          content: Text(l10n.chatPageExitMessage),
          actions: [
            CancelButton(
              autofocus: true, // 销毁类弹窗：初始焦点在取消上，Enter 走安全项
              onPressed: () => Navigator.of(ctx).pop(false),
              style: dialogKeyboardFocusStyle(grayButtonStyle()),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
              child: Text(l10n.chatPageMenuExit),
            ),
          ],
        ),
      ),
    );
    if (shouldExit == true) {
      exit(0);
    }
  }

  /// 顶栏 🌐：切换界面语言（中文/English，即时生效——
  /// localeNotifier 通知 EinzApp 重建 MaterialApp，整个向导刷新）。
  Future<void> _showLocalePicker() async {
    final settings = LocaleSettings(widget.db ?? LocalDatabase.shared);
    final current = await settings.load();
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      // 允许用满窗高（与「我的通道」等弹层同口径，老板 2026-10-02）
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('界面语言 / Language', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            for (final option in kLocaleOptions)
              ListTile(
                title: Text(kLocaleLabels[option]!),
                trailing: option == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(ctx).pop(option),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await settings.save(picked);
    if (!mounted) return;
    showTopNotice(context, AppLocalizations.of(context)!.chatPageLocaleSwitched(kLocaleLabels[picked]!));
  }

  /// 登记用默认通道名：设备型号（device_info_plus，如 "iPhone 15 Pro" /
  /// "SM-S918B"）；平台通道不可用（widget 测试等）时回退 'dev-mobile'。
  /// 型号里的空格/符号按通道名规则换成 `_`（老板 2026-09-16：只允许中英文、
  /// 数字、`_`、`-`，≤32）——"iPhone 15 Pro" → "iPhone_15_Pro"。
  Future<String> _autoEntranceName() async {
    if (_autoEntranceNameCache != null) return _autoEntranceNameCache!;
    var name = 'dev-mobile';
    try {
      final info = await DeviceInfoPlugin().deviceInfo;
      final model = (info as dynamic).model?.toString().trim();
      if (model != null && model.isNotEmpty) name = model;
    } catch (_) {}
    name = sanitizeEntranceName(name);
    _autoEntranceNameCache = name;
    return name;
  }

  /// 完成动作：进入聊天页（create/join 填充数据后统一调用；
  /// entranceId/spaceId 一律用登记后服务端返回的真实值）。
  Future<void> _finish() async {
    final kp = _keyPair;
    final enroll = _enroll;
    final sk = _spaceKey;
    final token = _sessionToken;
    if (kp == null || enroll == null || sk == null || token == null) return;
    final entranceName = await _autoEntranceName(); // 设备型号（async 主体内计算，避免在 builder 闭包 await）
    // 名字持久化：PIN 解锁/重启后 ChatPage 恢复显示（AppLockPayload 不含名字）。
    // await 确保 profile 写入完成后再进聊天（消除 unawaited 竞态——2026-09-07
    // 老板实测：设 PIN 重启解锁后顶部条丢名字）
    await AppLockService(widget.db ?? LocalDatabase.shared).saveProfile(
      spaceId: _spaceId.text.trim(), // per-space 资料（多空间）
      // 本人名字：join=步骤 2 自填（invite 新成员）；create=自填
      memberName: _joinSelectedName,
      // 对方名字：群聊一期（2026-10-03）create 不再预置伴侣、join 按名字选身份的
      // 流程已删 → 对方名字由聊天页 /space 成员表拉取，此处留空
      peerName: '',
      entranceName: entranceName,
      // 本人性别：join=步骤 2 自选；create=自填
      myGender: _myGender ?? '',
      // 对方性别：同上——由聊天页从 /space 成员表获取（旧预置流程已删）
      peerGender: '',
      // 空间类型：create = 第 2 步选的那个；join = preflight 下发的。
      // 落盘后「切换我的秘境」的卡片立刻能按类型配色（不必等聊天页拉过 /space）。
      mode: _role == _WizardRole.create ? _spaceKind : _joinSpaceMode,
    );
    if (!mounted) return; // await 后守卫，避免 use_build_context_synchronously
    final completed = widget.onCompleted;
    if (completed != null) {
      // 多空间：凭证交给调用方（它负责 addSpace 与导航），本页不再硬跳聊天页
      await completed(AppLockPayload(
        spaceId: _spaceId.text.trim(),
        entranceId: enroll.entranceId,
        spaceKeyB64: base64Encode(sk),
        keyVersion: 1,
        token: token,
        publicKeyB64: kp.publicKeyB64,
        privateKeyB64: kp.privateKeyB64,
      ));
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ChatPage(
        spaceId: _spaceId.text.trim(),
        entranceId: enroll.entranceId,
        spaceKey: sk,
        keyVersion: 1,
        token: token,
        memberName: _joinSelectedName,
        memberId: enroll.memberId,
        // 对方名字：群聊一期（2026-10-03）旧预置流程已删——由聊天页从 /space
        // 成员表拉取，此处留空
        peerName: '',
        entranceName: entranceName,
        publicKeyB64: kp.publicKeyB64,
        privateKeyB64: kp.privateKeyB64,
        // session 过期自动续期：复用本页 challenge-response 流程重新签发 token
        reauth: () async =>
            (await _authenticate(kp, enroll.entranceId, spaceId: _spaceId.text.trim()))
                .sessionToken,
        // 「切换空间」不再需要注入回调：聊天页自己从内存会话（VaultSession）里取其他空间，
        // 也不再需要锁屏码（当前空间落明文键）。刚配完就进聊天即可。
      ),
    ));
  }

  // ---- 场景 A（create）：身份名字 → 口令 → PIN → 完成（通道名已自动设置，不再询问） ----

  /// 加入方**备注文案**（2026-10-03/04）：这条链接是谁发的、要做什么。
  ///
  /// 由 preflight 给（inviterName 是**签发者本人**的名字——服务端按
  /// join_tokens.issuer_member_id 查的，不是"随便挑一个成员"；targetName 是
  /// attach 要进入的那个身份）。身份选择页删掉后，这里是加入者判断
  /// "我要进的是谁的、会怎样"的唯一依据。
  ///
  /// **渲染位置**：作为 `_stepHeader` 的备注行（大标题「关于我」的正下方）——
  /// 2026-10-04 老板改的要求：最早它是一条带图标的行浮在大标题上方（左上角），
  /// 看着像横插进来的横幅；放进备注位才和"标题 + 说明"的既有版式一致。
  ///
  /// 没有可说的（不是 join / 信息缺失）→ null，调用方回落到该页本来的备注。
  String? _joinNoteText(AppLocalizations l10n) {
    if (_role != _WizardRole.join) return null;
    final who = (_joinInviterName ?? '').trim();
    final target = (_joinTargetName ?? '').trim();
    if (_joinPurpose == 'invite') {
      return who.isEmpty
          ? l10n.wizardJoinInviteHintNoName(_joinMemberCount)
          : l10n.wizardJoinInviteHint(who, _joinMemberCount);
    }
    // attach：区分"我换设备"与"别人帮我找回"（targetIsIssuer 由服务端给，
    // 不靠名字比字符串——允许同名成员）
    if (!_joinTargetIsIssuer && target.isNotEmpty) {
      return who.isEmpty
          ? l10n.wizardJoinReinviteHintNoName(target)
          : l10n.wizardJoinReinviteHint(who, target);
    }
    if (who.isNotEmpty || target.isNotEmpty) {
      return l10n.wizardJoinAttachHint(who.isEmpty ? target : who);
    }
    return null;
  }

  /// 步骤 2（create，2026-10-04）：秘境类型——**双人 / 群组，创建时定死、之后
  /// 不可改**（老板拍板：不支持升格）。
  ///
  /// 为什么通栏上下两张卡、而不是性别选择那套左右放大卡：这两张要带说明文字
  ///（能不能语音通话 / 几个人），左右并排时说明会被挤成窄条；而且这是不可逆
  /// 决定，值得看清楚了再点。
  Widget _buildStepSpaceKind() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepHeader(l10n.wizardTitleSpaceKind, l10n.wizardSpaceKindHint),
        _buildKindCard(
          value: 'duo',
          title: l10n.wizardSpaceKindDuo,
          desc: l10n.wizardSpaceKindDuoDesc,
          icon: Icons.favorite_outline,
          color: const Color(0xFFD6529C), // 品牌粉：双人=亲密场景
        ),
        const SizedBox(height: 12),
        _buildKindCard(
          value: 'group',
          title: l10n.wizardSpaceKindGroup,
          desc: l10n.wizardSpaceKindGroupDesc,
          icon: Icons.groups_outlined,
          color: const Color(0xFF3BAFFD), // 品牌蓝（与双人粉色区分开）
        ),
        if (_spaceKindError != null) _localErrorHint(_spaceKindError!),
      ],
    );
  }

  /// 类型卡（通栏）：图标 + 标题 + 一行说明；选中态 = 品牌色描边 + 淡色底 + 勾。
  Widget _buildKindCard({
    required String value,
    required String title,
    required String desc,
    required IconData icon,
    required Color color,
  }) {
    final selected = _spaceKind == value;
    return Material(
      color: selected ? color.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          // 点已选中的卡不反选：这是必选项，没有"取消选择"这回事
          _spaceKind = value;
          _spaceKindError = null; // 选中即清除未选红字
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : const Color(0xFFDDDDDD),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: selected ? 1.0 : 0.25),
                child: Icon(icon, size: 20, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(desc,
                        style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle, size: 20, color: color),
            ],
          ),
        ),
      ),
    );
  }

  /// 步骤 1（create）：第一个用户的名字；密钥已由 [_autoGenerateKey] 自动生成
  /// （不展示密钥信息——技术细节，小白用户不需要看）；"下一步"触发自举登记
  /// （通道名已自动设置，不再单独询问）。
  Widget _buildStepName() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 大标题的备注是**独立的一条**（2026-10-04 老板两轮改版式）：
        // · join 流 → 「谁邀请的我 / 这是谁的找回链接」（原先是带图标的一行浮在
        //   标题上方，像横幅；现在落在备注位）
        // · create 流 → 没有可说的，就只有大标题（不再借用输入框的标签充数）
        _stepHeader(l10n.wizardTitleName, _joinNoteText(l10n)),
        // 名字输入框的**标签**（老板 2026-10-04：它和「我的性别」同级，不是标题备注）
        _fieldLabel(l10n.wizardMyNameLabel),
        TextField(
          controller: _creatorName,
          focusNode: _nameFocus, // 方案 1：聚焦时滚出性别卡
          autofocus: true,
          style: const TextStyle(fontSize: 20),
          // 名字长度硬上限（老板 2026-09-28）：输满就敲不进去，不再等"下一步"才报错。
          // 上限与 shared 的 member_name_policy 同一个常量（这里的拦截不替代它的白名单校验）。
          maxLength: kMemberNameMaxLength,
          // 开始填写即清除「名字为空」红字（不依赖再点下一步）
          onChanged: (_) {
            if (_localError != null) setState(() => _localError = null);
          },
          decoration: const InputDecoration(
            // 不再放占位符：上面已有标签「我的名字…」，再来一句"我的昵称"是重复
            // （性别卡那组也是"标签 + 控件"，没有占位文案）
            border: OutlineInputBorder(),
            counterText: '', // 不显示 "3/32" 计数器（只做硬拦）
          ),
        ),
        if (_localError != null) _localErrorHint(_localError!),
        const SizedBox(height: 20),
        Container(
          key: _myGenderRevealKey, // 校验失败红字警告滚入可见区的锚点
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildGenderSelector(
                selected: _myGender,
                label: l10n.wizardMyGenderLabel,
                maleLabel: l10n.wizardGenderMale,
                femaleLabel: l10n.wizardGenderFemale,
                onChanged: (g) => setState(() {
                  _myGender = g;
                  _genderError = null; // 选中即清除未选提醒
                }),
              ),
              if (_genderError != null)
                _localErrorHint(_genderError!), // 性别必选：未选红字提醒
            ],
          ),
        ),
        if (_role == _WizardRole.create && _bootstrapFailed) ...[
          const SizedBox(height: 12),
          Card(
            color: Colors.amber.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.wizardEnrollExists, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () => _selectRole(_WizardRole.join),
                    child: Text(l10n.wizardEnrollGoJoin),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }


  /// join 所选身份（create 预置）的名字——本人在消息流里的显示名。
  /// 群聊一期（2026-10-03）：身份选择页删除——invite 新成员的名字来自步骤 2
  /// 自填（_creatorName），attach 进已有身份（身份由链接的 target 决定）。
  ///
  /// attach 流**没有名字页**（不该再问一遍名字），此时 `_creatorName` 是空的 →
  /// 落库会写空名（顶部条/气泡名要等 /space 拉回来才有）。token 的 target 就是
  /// 这条身份的名字 → 用它兜底（2026-10-04：从"签发者名字"改成"目标名字"，
  /// 因为目标现在可以是别人）。
  String get _joinSelectedName {
    final typed = _creatorName.text.trim();
    if (typed.isNotEmpty) return typed;
    return (_joinTargetName ?? _joinInviterName ?? '').trim();
  }

  /// 步骤 1（join，Multiverse）：输入邀请链接或 token（粘贴/扫码）。
  /// 「下一步」每次按当前输入 preflight 校验：通过直接进下一页，失败红字停留
  /// （不再显示空间确认卡片，老板 2026-09-11）。
  Widget _buildStepJoinToken() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepHeader(l10n.setupTokenTitle, l10n.setupTokenHint),
        TextField(
          controller: _joinTokenCtrl,
          focusNode: _inviteFocus,
          style: const TextStyle(fontSize: 20),
          // 已验证通过 → 锁为只读：token 后续会被 joinSpace 消费，回到本页再改/再校验
          // 都会失败（老板 2026-09-12）；只读时不 autofocus（没东西可输，键盘不该弹）
          readOnly: _joinTokenVerified,
          autofocus: !_joinTokenVerified,
          // 开始填写即清除红字（不依赖再点下一步）
          onChanged: (_) {
            if (_localError != null) setState(() => _localError = null);
          },
          decoration: InputDecoration(
            hintText: l10n.setupTokenInputHint,
            filled: _joinTokenVerified,
            fillColor: _joinTokenVerified
                ? Colors.grey.withValues(alpha: 0.15)
                : null,
            border: const OutlineInputBorder(),
            // 扫码填入邀请链接/token（扫中后自动填入并自动下一步验证）；
            // 已验证后禁止再扫（否则会覆盖已验证的 token）。
            // Linux 没有 mobile_scanner 实现（相机扫码不支持）：不摆入口
            suffixIcon: Platform.isLinux
                ? null
                : IconButton(
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _joinTokenVerified ? null : _scanInviteQr,
                  ),
          ),
        ),
        if (_localError != null) _localErrorHint(_localError!),
      ],
    );
  }

  /// join 第一步 token 校验：POST /spaces/join/preflight（不消费 token）。
  /// 成功 → 记录 token/身份 slots（供后续步骤与最终 join 提交）并放行；失败 →
  /// 错误码映射红字（TOKEN_INVALID/EXPIRED/USED，
  /// PROTOCOL_MULTIVERSE.md §6），停留本页。预检返回的 slots 用于身份选择页，
  /// 「对方名字」取另一个 slot 的名字（见 _joinPeerName——**不是**空间名）。
  Future<bool> _verifyJoinToken() async {
    final raw = _joinTokenCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _localError = AppLocalizations.of(context)!.setupTokenNeedInput);
      return false;
    }
    // 兼容完整邀请链接：https://einz.tic.cc/join/<token> → 提取 token
    final token = raw.contains('/join/') ? raw.split('/join/').last.trim() : raw;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final pre = await (widget.preflightOverride?.call(token) ??
          ApiClient(effectiveServer).preflightJoin(token));
      if (!mounted) return false;
      // 「本机已经有这个秘境」当场拦下（老板 2026-09-23 报的 bug）：同一个 spaceId 再走一遍
      // 向导，本机会把原有那条通道 upsert **顶替**掉——旧通道凭证消失、本地消息却被新通道
      // 继承，而服务端并不知情、旧通道也没退役（既丢数据、又在服务端留孤儿）。
      //
      // 放在这里（preflight 之后、**消费 token 之前**）：通道码是一次性的，此时还没被消费，
      // 拒绝后仍可发给别的设备用；也没有任何服务端副作用。
      if (await _isSpaceAlreadyAdded(pre.spaceId)) {
        if (!mounted) return false;
        setState(() {
          _joinToken = '';
          _joinSpaceId = null;
          _joinTokenVerified = false;
          _localError = AppLocalizations.of(context)!.setupTokenSpaceAlreadyAdded;
        });
        return false;
      }
      setState(() {
        _joinToken = token;
        _joinSpaceId = pre.spaceId; // 供口令页先验口令（不消费 token）
        // 换 token（或换身份）后，之前的"已 join"标记作废：需重新 joinSpace
        _joinedToken = null;
        // 群聊一期（2026-10-03）：身份选择页已删——按 purpose 分流：
        // invite → 步骤 2 = 填自己名字/性别；attach → 直进口令页（身份由链接定）
        _joinPurpose = pre.purpose;
        _joinInviterName = pre.inviterName;
        _joinMemberCount = pre.memberCount;
        _joinTargetName = pre.targetName;
        _joinTargetIsIssuer = pre.targetIsIssuer;
        _joinSpaceMode = pre.mode;
        _joinTokenVerified = true; // 已验证：输入框锁只读，且不再重复校验
        _localError = null;
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _joinToken = '';
        _joinSpaceId = null;
        _joinTokenVerified = false;
        // 后台：这一支的文案全部由服务端错误码映射而来（含未知码的兜底）
        _localError = backendError(
            AppLocalizations.of(context)!,
            _tokenErrorText(e.code, raw: raw, message: e.message));
      });
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _status = AppLocalizations.of(context)!.setupPageInitFailed);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 本机是否**已经有这个秘境**（按 spaceId 判）。两个来源都查，任一命中即算已添加：
  ///
  /// ① 内存 Vault（`VaultSession`）——权威来源：`addSpace` / 向导写盘时顶替的就是它，
  ///    且它是 PIN 包解开后的那份，`VaultSession.current` 在解锁后一直与盘上同步；
  /// ② Spaces 表——明文缓存（不依赖 PIN），VaultSession 尚未发布时也能拦住。
  ///
  /// 为什么要有这道闸门：一台设备对一个秘境只存**一条**通道（Vault 按 spaceId 存一份
  /// 凭证）。再走一遍加入向导不是"加第二条通道"，而是**覆盖**掉原有那条。
  Future<bool> _isSpaceAlreadyAdded(String spaceId) async {
    final id = spaceId.trim();
    if (id.isEmpty) return false;
    final spaces = VaultSession.current?.spaces;
    if (spaces != null && spaces.any((s) => s.spaceId == id)) return true;
    final db = widget.db ?? LocalDatabase.shared;
    final row = await (db.select(db.spaces)..where((s) => s.spaceId.equals(id)))
        .getSingleOrNull();
    return row != null;
  }

  /// 错误码 → 提示（PROTOCOL_MULTIVERSE.md §6 错误码表）。
  ///
  /// [raw] 是用户原始输入：**仅用于把"邀请无效"的成因说清**（见下），不参与判定 token。
  ///
  /// 两条经验（老板 2026-09-22 实测"iOS 生成通道码、Android 用 → 报无效"）：
  /// 1. `TOKEN_INVALID` 最常见的成因**不是把码打错了**，而是**两台设备连的不是同一台
  ///    服务器**（客户端侧解析已核：粘贴完整链接、扫码都会正确取出 token）→ 把链接里的
  ///    域名与本机所连的域名一并报出来，省得对着"无效"猜；
  /// 2. **未知错误码不许吞**：原先 default 一律显示"无效"，于是
  ///    `PROTOCOL_VERSION_MISMATCH` / `NOT_FOUND`（服务器没这个端点）这类会被伪装成
  ///    "邀请无效"，把排查引向错误方向 → 挂上原始码。
  /// [message] 是服务端原文（如 "too many requests, retry after 61s"）：限流类错误
  /// 要从中取等待秒数，否则用户只能对着"请稍后再试"干等，不知道等多久。
  String _tokenErrorText(String code, {String raw = '', String message = ''}) {
    final l10n = AppLocalizations.of(context)!;
    switch (code) {
      case 'RATE_LIMITED':
        // 限流**不是邀请的问题**（2026-09-22 实测：同一 IP 上有别的客户端在疯狂
        // 重新认证，把配额吃光了，邀请加入因此被连坐）。必须把"等几秒"说出来，
        // 并且别把它混在"邀请无效"里——那会让人一直去查通道码。
        final secs = _retryAfterSeconds(message);
        return secs == null
            ? l10n.setupTokenRateLimitedNoWait
            : l10n.setupTokenRateLimited('$secs');
      case 'TOKEN_EXPIRED':
        return l10n.setupTokenExpired;
      case 'TOKEN_USED':
        return l10n.setupTokenUsed;
      case 'PROTOCOL_VERSION_MISMATCH':
        // 反向于 setupEntryLegacyServer：**本机 App 过旧**（服务器按版本把请求挡了）。
        // 老板 2026-09-22 实测踩到：Android 模拟器跑的是没更新的旧包，请求全被 400
        // 挡掉，而旧代码把它显示成"邀请无效"，白查了半天。
        return l10n.setupTokenAppTooOld(code);
      case 'TOKEN_INVALID':
        final other = _linkHost(raw);
        final mine = Uri.tryParse(effectiveServer)?.host ?? '';
        if (other != null && mine.isNotEmpty && other != mine) {
          return '${l10n.setupTokenInvalid}（${l10n.setupTokenOtherServer(other, mine)}）';
        }
        return l10n.setupTokenInvalid;
      default:
        return '${l10n.setupTokenInvalid}（$code）';
    }
  }

  /// 从服务端限流原文里取"还要等几秒"：`too many requests, retry after 61s`。
  /// 取不到返回 null（文案退化为不带秒数的那一版）。
  int? _retryAfterSeconds(String message) {
    final m = RegExp(r'retry after (\d+)s').firstMatch(message);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  /// 从用户输入取"邀请链接的域名"；不是链接（纯通道码）返回 null。
  ///
  /// 本机开发别名（localhost / 127.0.0.1 / ::1 / 10.0.2.2）归一成同一个标记再比较——
  /// iOS 模拟器连 `localhost:3000`、Android 模拟器连 `10.0.2.2:3000` 是**同一台**
  /// 开发服务器，不能因为主机名不同就误报"用了不同服务器"。
  String? _linkHost(String raw) {
    if (!raw.contains('/join/')) return null; // 纯通道码：没有域名可谈
    final host = Uri.tryParse(raw)?.host ?? '';
    if (host.isEmpty) return null;
    const localAliases = {'localhost', '127.0.0.1', '::1', '0.0.0.0', '10.0.2.2'};
    return localAliases.contains(host) ? 'local' : host;
  }

  /// 邀请链接扫码入口（老板要求 2026-09-10；扫到裸通道码也照样接受）：扫码后自动填入并自动
  /// 下一步（复用「下一步」的服务端校验——码无效则提示并停留本页）。
  Future<void> _scanInviteQr() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _InviteScannerPage()),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    _joinTokenCtrl.text = code.trim();
    if (_localError != null) setState(() => _localError = null);
    await _nextStep();
  }

  /// 客户端生成 space_id（UUIDv4，协议 §3.4：space_id/space_key 由客户端生成——
  /// 口令密封包内容需含 space_id）。
  String _newSpaceId() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // version 4
    b[8] = (b[8] & 0x3f) | 0x80; // variant 10xx
    final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// create：Multiverse 创建空间（POST /spaces：创建者登记 + session + 首个
  /// join token 一并返回）。Space Key 由客户端生成，用口令加密成 sealed 包
  /// 随创建提交（服务端只存密文）；创建者可立即进聊天。
  Future<void> _runBootstrap() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final kp = _keyPair;
      if (kp == null) return;
      // 客户端生成 space_id + Space Key（协议 §3.4）
      final spaceId = _newSpaceId();
      // Space Key 用 libsodium 的 CSPRNG（与文档口径统一：随机数只走 libsodium；
      // Dart 的 Random.secure() 也是 CSPRNG，但两套来源没必要并存，2026-09-15 评审 S15）
      _spaceKey ??= (await sodium()).randombytes.buf(32);
      final api = ApiClient(effectiveServer);
      final passphrase = _escrowPassphrase.text.trim();
      final sealed = passphrase.isEmpty
          ? null
          : await KeyEscrowService(api).createPackage(
              passphrase: passphrase,
              spaceKeyB64: base64Encode(_spaceKey!),
              spaceId: spaceId,
              keyVersion: 1,
            );
      final created = await (widget.createOverride?.call() ??
          api.createSpace(
            spaceId: spaceId,
            creatorName: _creatorName.text.trim(),
            creatorGender: _myGender,
            // 群聊一期（2026-10-03）：create 不再预置对方（v3 协议）——
            // partner 加入时自己填名。
            // 2026-10-04：带上是第 2 步选的秘境类型——**创建时定死、永不改变**
            // （没有升格；服务端把非法值回退 'duo'，此处 _spaceKind 已被校验必选）
            mode: _spaceKind ?? 'duo',
            sealedSpaceKey: sealed,
            escrowPassphrase: passphrase.isEmpty ? null : passphrase,
            publicKey: kp.publicKeyB64,
            entranceName: await _autoEntranceName(),
            // 安装级标识（多空间）：同一条通道各空间共用，服务端内部关联用
            installUid: await AppLockService(widget.db ?? LocalDatabase.shared).installUid(),
          ));
      if (!mounted) return;
      _sessionToken = created.sessionToken;
      _enroll = EntranceBinding(
        entranceId: created.entranceId,
        memberId: created.creatorMemberId,
        spaceId: created.spaceId,
      );
      // 此前 create 流程漏填 _spaceId.text（仅 join 填写）→ ChatPage 拿空
      // spaceId → 聊天页生成通道码 POST /spaces//join-tokens 报 SPACE_NOT_FOUND
      // （2026-09-11 老板真机报告）；与 join 对齐补填服务端返回的 spaceId
      _spaceId.text = created.spaceId;
    } on ApiException catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _bootstrapFailed = e.code == 'INVALID_REQUEST';
        // 空间数量上限：明确禁止提示（config.json maxSpaces——老板 2026-09-10）
        // 后台：这一支的文案全部由服务端错误码映射而来
        _status = backendError(
            l10n,
            e.code == 'SPACE_LIMIT_REACHED'
                ? l10n.wizardSpaceLimit
                : l10n.wizardEnrollFailed('$e'));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = AppLocalizations.of(context)!.wizardEnrollFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 字段标签（输入框/选择卡上方的说明行）：14 号、次要色，下留 8。
  ///
  /// 「我的名字（以后可以随时修改）」与「我的性别」共用这一份 —— 老板 2026-10-04
  /// 指出前者是**名字输入框的标签**（不是大标题的备注）；两处样式必须一样。
  Widget _fieldLabel(String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// 性别选择：左蓝（男）/右粉（女）两个卡片，与品牌色一致；选中者放大 +
  /// 横向扩展覆盖相邻卡（_buildCardPair），未选中压缩半透明。
  Widget _buildGenderSelector({
    required String? selected, // 'male' / 'female'；null = 未选
    required String label,
    required String maleLabel,
    required String femaleLabel,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldLabel(label),
        _buildCardPair(
          leftCard: _buildSelectableCard(
            label: maleLabel,
            icon: Icons.male,
            color: const Color(0xFF3BAFFD), // 左：品牌天蓝
            selected: selected == 'male',
            alignment: Alignment.centerLeft, // 锚左外缘：选中向右扩展覆盖粉色卡
            onTap: () => onChanged(selected == 'male' ? null : 'male'),
          ),
          rightCard: _buildSelectableCard(
            label: femaleLabel,
            icon: Icons.female,
            color: const Color(0xFFD6529C), // 右：品牌粉
            selected: selected == 'female',
            alignment: Alignment.centerRight, // 锚右外缘：选中向左扩展覆盖蓝色卡
            onTap: () => onChanged(selected == 'female' ? null : 'female'),
          ),
          leftSelected: selected == 'male',
          rightSelected: selected == 'female',
        ),
      ],
    );
  }

  /// 双卡片选择容器：两卡各占半宽（中间留 12 空隙，左右外缘与表单标签/输入框
  /// 对齐）；被选中的卡片最后绘制——选中卡片以非等比 Transform 从外缘锚点横向
  /// 扩展覆盖相邻未选中卡片（性别选择与身份选择共用）。
  Widget _buildCardPair({
    required Widget leftCard,
    required Widget rightCard,
    required bool leftSelected,
    required bool rightSelected,
  }) {
    return SizedBox(
      height: 92, // 卡片增高：容纳放大后的名字（20 号）+ 头像图标，防内容溢出（老板要求字号放大）
      child: LayoutBuilder(
        builder: (context, c) {
          final half = (c.maxWidth - 12) / 2; // 两卡各占半宽，中间留 12 空隙
          Widget slot(Widget child, bool left) => Positioned(
                left: left ? 0 : half + 12,
                width: half,
                top: 0,
                bottom: 0,
                child: child,
              );
          // 被选中的最后绘制：横向扩展时压在相邻未选中卡片之上
          final children = leftSelected
              ? [slot(rightCard, false), slot(leftCard, true)]
              : [slot(leftCard, true), slot(rightCard, false)];
          return Stack(clipBehavior: Clip.none, children: children);
        },
      ),
    );
  }

  /// 可选中卡片：品牌色背景 + 白字图标/标签；选中放大 + 横向扩展（锚点在外侧，
  /// 覆盖相邻未选中卡片）+ 阴影；未选中压缩半透明；切换时大小/颜色/阴影渐变。
  Widget _buildSelectableCard({
    required String label,
    required IconData icon,
    required Color color,
    required bool selected,
    required Alignment alignment, // 缩放锚点：靠外侧边，选中时向相邻卡片扩展
    required VoidCallback onTap,
  }) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: selected ? 1 : 0),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
      // 未选中（t=0）→ 选中（t=1）整体渐变：大小（0.9 → 纵向 1.15 + 横向 1.35）、
      // 颜色（半透明 → 不透明）、阴影（0 → 4）同步缓动；锚点在外侧覆盖相邻卡片
      builder: (context, t, _) => Transform(
        alignment: alignment,
        transform: Matrix4.diagonal3Values(
          0.9 + 0.45 * t,
          0.9 + 0.25 * t,
          1,
        ),
        child: Material(
          color: Color.lerp(color.withValues(alpha: 0.35), color, t),
          elevation: 4 * t,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(mouseCursor: SystemMouseCursors.click,
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              alignment: Alignment.center, // 卡片撑满槽位后内容垂直居中
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14), // 无描边（老板：白边累赘），选中靠阴影+放大区分
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: 26),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20, // 名字字号放大（老板要求：放大再放大）
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 设置接入口令（create=步骤2 / join=步骤3；对方凭它加入）。
  Widget _buildStepPassphrase() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 两套标题：首条通道「设置共享口令」/ 后续通道「验证共享口令」（老板要求）
        _stepHeader(
          _role == _WizardRole.join
              ? l10n.wizardJoinPassphraseTitle
              : l10n.wizardTitlePassphrase,
          // attach 流（设备接入 / 别人帮我找回）没有名字页，所以"这条链接是
          // 谁的、要做什么"落在**这一页的备注位**（2026-10-04 老板改版式：
          // 原先是带图标的一行浮在大标题上方）。invite 流那份在名字页。
          (_role == _WizardRole.join && _joinPurpose == 'attach'
                  ? _joinNoteText(l10n)
                  : null) ??
              (_role == _WizardRole.join
                  ? l10n.wizardJoinPassphraseHint(_copyMode)
                  : l10n.wizardPassphraseHint(_copyMode)),
        ),
        // 口令框带"查看明文"眼睛（点一下看 3 秒自动回暗码，老板 2026-09-15）；
        // 下面的**确认框刻意不给眼睛**——确认是用来复核的，能顺手点开就失去意义。
        PassphraseField(
          controller: _escrowPassphrase,
          focusNode: _passphraseFocus,
          style: const TextStyle(fontSize: 20),
          autofocus: true,
          revealTip: l10n.chatPagePassphraseRevealTip,
          // 开始填写即清除「口令为空」红字（不依赖再点下一步）
          onChanged: (_) {
            if (_localError != null) setState(() => _localError = null);
          },
          // 仅首条通道设置时提示最短长度（join 是验证已有口令）
          hintText: _role == _WizardRole.create
              ? l10n.wizardPassphraseMinLengthHint
              : null,
        ),
        // 首条通道：口令需二次输入确认（避免设错口令后无法再入；老板要求 2026-09-12）。
        // 后续通道是「验证」已有口令，无需确认。
        if (_role == _WizardRole.create) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _escrowPassphraseConfirm,
            style: const TextStyle(fontSize: 20),
            obscureText: true,
            // 开始填写即清除红字（不依赖再点下一步）
            onChanged: (_) {
              if (_localError != null) setState(() => _localError = null);
            },
            decoration: InputDecoration(
              hintText: l10n.wizardPassphraseConfirmHint,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
        if (_localError != null) _localErrorHint(_localError!),
      ],
    );
  }

  /// create：生成 Space Key（首次）+ 认证 + 设置 PIN（含口令托管上传）。
  Future<void> _runPinSetup() async {
    final kp = _keyPair;
    if (kp == null) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      // 1) 随机生成 Space Key（CSPRNG 32B，仅首次）
      // Space Key 用 libsodium 的 CSPRNG（与文档口径统一：随机数只走 libsodium；
      // Dart 的 Random.secure() 也是 CSPRNG，但两套来源没必要并存，2026-09-15 评审 S15）
      _spaceKey ??= (await sodium()).randombytes.buf(32);
      // 2) 认证（缓存 session；用登记后服务端分配的真实 entranceId）
      var token = _sessionToken;
      if (token == null) {
        final session = await _authenticate(kp, _enroll!.entranceId,
            spaceId: _spaceId.text.trim());
        token = session.sessionToken;
        _sessionToken = token;
      }
      // 3) 落盘：已设锁沿用（不写包，addSpace 由调用方做）；未设锁明文持久化
      // （下次启动直接进聊天；共享口令不随 AppLockPayload 持久化——服务器为唯一真相源）
      if (_lockAlreadySet) {
        _completeWizard();
        return;
      }
      if (!mounted) return;
      await AppLockService(widget.db ?? LocalDatabase.shared).savePlain(AppLockPayload(
        spaceId: _spaceId.text.trim(),
        entranceId: _enroll!.entranceId,
        spaceKeyB64: base64Encode(_spaceKey!),
        keyVersion: 1,
        token: token,
        publicKeyB64: kp.publicKeyB64,
        privateKeyB64: kp.privateKeyB64,
      ));
      _completeWizard();
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = AppLocalizations.of(context)!.setupPageKeyGenFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 完成页（create/join 共用）：底部"完成"按钮 → _finish 进聊天页。
  /// 向导完成：推进到完成步骤并弹出欢迎对话框（唯一「开始聊天」按钮 → 消息流页）。
  void _completeWizard() {
    setState(() {
      _step = _stepCount;
      _status = null;
    });
    // 下一帧弹窗（等 done 步骤渲染完成再盖对话框）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showWelcomeDialog();
    });
  }

  /// 完成弹窗：致欢迎词，唯一「开始聊天」按钮（点外面不关闭）→ 进入消息流页。
  Future<void> _showWelcomeDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final isCreate = _role == _WizardRole.create;
    final start = await showEscDialog<bool>(
      context: context,
      barrierDismissible: false, // 只有一个按钮：开始聊天
      builder: (ctx) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          // Esc/系统返回 = 取消（老板 2026-11-26）：maybePop 被 canPop:false
          // 拦下时程序化补一次 pop(false)，等同点取消；点外面仍被
          // barrierDismissible:false 挡住，误触保护不变。
          if (!didPop) Navigator.of(ctx).pop(false);
        },
        child: AlertDialog(
          // 标题左侧放品牌 Logo（替代通用 🎉 庆祝图标，老板 2026-09-13）；
          // 整行**居中**（老板 2026-09-25：弹窗标题一律居中，不居左）
          title: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandLogo(size: 26),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                      isCreate ? l10n.welcomeDialogTitleCreate : l10n.welcomeDialogTitleJoin),
                ),
              ],
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.welcomeDialogMessage),
            ],
          ),
          actions: [
            FilledButton(
              autofocus: true, // 唯一按钮：Enter 直接开始
              onPressed: () => Navigator.of(ctx).pop(true),
              style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
              child: Text(l10n.welcomeDialogStart),
            ),
          ],
        ),
      ),
    );
    if (start == true && mounted) {
      unawaited(_finish()); // 进入消息流页面（fire-and-forget：await profile 写入后导航）
    }
  }

  /// 向导完成页（done 步骤）：无独立内容——欢迎对话框盖住全页，背景直接
  /// 呈现粉蓝渐变（原浅绿色块已去掉：渐变背景更贴合品牌，老板决策 2026-09-08）。
  Widget _buildStepDone() {
    return const SizedBox.shrink();
  }

  // ---- 场景 B（join）：身份名字 → 通道码 → 口令 → PIN ----

  /// join 口令页（步骤 3）「验证接入口令」：**先验口令 → 再 join 提交**。
  /// 顺序很关键：joinSpace（POST /spaces/join）会消费 24h 一次性 token，旧实现
  /// 先 join 再验口令 → 输错一次 token 就废了，之后即使重输正确口令也永远失败
  /// （joinSpace 报 token 已用，落到通用分支提示「口令验证失败」——老板 2026-09-12）。
  /// 改为用 preflight 拿到的 spaceId 先调 /spaces/{id}/key-escrow（不消费 token，
  /// 可反复试），验过才真正 join。
  Future<bool> _verifyJoinPassphrase() async {
    final kp = _keyPair;
    if (kp == null) return false;
    final passphrase = _escrowPassphrase.text.trim();
    if (passphrase.isEmpty) {
      setState(() => _localError = AppLocalizations.of(context)!.wizardJoinPassphraseRequired);
      return false;
    }
    final spaceId = _joinSpaceId;
    if (spaceId == null || spaceId.isEmpty) {
      setState(() => _status = AppLocalizations.of(context)!.setupPageInitFailed);
      return false;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final api = ApiClient(effectiveServer);
      final escrow = widget.escrowOverride?.call(effectiveServer) ?? KeyEscrowService(api);
      // 1) 先验口令取 Space Key（不消费 token；口令错 → ApiException
      //    ESCROW_VERIFY_FAILED / FormatException）
      final file = await escrow.fetchSpaceEscrow(spaceId, passphrase);
      if (!mounted) return false;
      if (file == null) {
        setState(() => _status = AppLocalizations.of(context)!.setupPageNoEscrow);
        return false;
      }
      final payload = await escrow.openPackage(passphrase: passphrase, envelope: file);
      if (!mounted) return false;
      // 2) 口令通过 → 才 join 提交（通道登记 + session 签发，真正消费 token）。
      //    已经用同一 token+身份 join 过就不再重复提交（如从 PIN 步点「上一步」
      //    退回口令页再点「下一步」——重复 joinSpace 会撞"token 已用"而卡死）
      final alreadyJoined = _sessionToken != null && _spaceKey != null && _joinedToken == _joinToken;
      if (!alreadyJoined) {
        final join = await (widget.joinOverride?.call(_joinToken) ??
            api.joinSpace(
              token: _joinToken,
              publicKey: kp.publicKeyB64,
              // 群聊一期（2026-10-03）：不再传 slot——invite 开新身份（服务端
              // 分配最小空槽），attach 由 token 决定进谁的身份（服务端解析槽位）
              entranceName: await _autoEntranceName(),
              // invite 新成员自填的名字/性别（attach 不带——身份由 token 决定）
              memberName: _joinPurpose == 'invite' ? _creatorName.text.trim() : null,
              memberGender: _joinPurpose == 'invite' ? _myGender : null,
              // 安装级标识（多空间）：同一条通道各空间共用，服务端内部关联用
              installUid: await AppLockService(widget.db ?? LocalDatabase.shared).installUid(),
            ));
        if (!mounted) return false;
        _sessionToken = join.sessionToken;
        _enroll = EntranceBinding(
          entranceId: join.entranceId,
          memberId: join.memberId,
          spaceId: join.spaceId,
        );
        _joinedToken = _joinToken;
      }
      _spaceKey = base64Decode(payload.spaceKeyB64);
      // preflight 的 spaceId 与 join 返回的是同一个（此处直接用，便于跳过分支复用）
      _spaceId.text = spaceId;
      _joinKeyVersion = payload.keyVersion;
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      final l10n = AppLocalizations.of(context)!;
      // 口令校验失败（401）→ 停在口令页重输；"空间无密保箱"（404，同码）→ 明确
      // 提示（否则用户会一直重输一个根本不存在的口令）；其余（如 join 时 token
      // 已用/失效）→ 走通用失败提示
      //
      // 后台：整支都由服务端错误码映射而来 → 统一加「后台：」前缀。其中
      // `ENTRANCE_ALREADY_EXISTS` 与本机闸门（`setupTokenSpaceAlreadyAdded`）**同一句
      // 文案但成因不同**（2026-09-25 的教训）：有前缀的那句是服务端按 install_uid
      // 判的（要先退役旧通道），没前缀的那句是本机查库判的（清残档即可）。
      if (e.code == 'ESCROW_VERIFY_FAILED') {
        setState(() => _status = backendError(l10n, e.httpStatus == 404
            ? l10n.setupPageNoEscrow
            : l10n.wizardJoinPassphraseWrong));
      } else if (e.code == 'ENTRANCE_LIMIT_REACHED') {
        // 通道数量上限（serverConfig.json maxEntrancesPerSpace，服务端 joinSpace
        // 校验）：与口令无关，不能显示成"口令验证失败"——那是另一回事
        setState(() => _status = backendError(l10n, l10n.setupJoinEntranceLimitReached));
      } else if (e.code == 'ENTRANCE_ALREADY_EXISTS') {
        // 服务端侧的同一条规则（老板 2026-09-23：前后端一致）——本机在这个秘境里
        // 已经有通道了。正常流程会被 `_verifyJoinToken` 那道闸门先拦下，这里兜住
        // 旧客户端 / 并发 / 本地状态被清过的情况。复用同一条文案（靠前缀区分）。
        setState(() => _status = backendError(l10n, l10n.setupTokenSpaceAlreadyAdded));
      } else {
        setState(() => _status = backendError(l10n, l10n.setupPageEscrowFailed('$e')));
      }
      return false;
    } on FormatException {
      if (!mounted) return false;
      setState(() => _status = AppLocalizations.of(context)!.wizardJoinPassphraseWrong);
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _status = AppLocalizations.of(context)!.setupPageEscrowFailed('$e'));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runJoinAccess() async {
    final kp = _keyPair;
    if (kp == null) return;
    // 口令已在口令页（步骤 3）验证通过（_verifyJoinPassphrase），这里仅落盘/完成：
    // 已设锁沿用（不写包）；未设锁明文落盘（savePlain）
    if (_lockAlreadySet) {
      _completeWizard();
      return;
    }
    if (!mounted) return;
    await AppLockService(widget.db ?? LocalDatabase.shared).savePlain(AppLockPayload(
      spaceId: _spaceId.text,
      entranceId: _enroll!.entranceId,
      spaceKeyB64: base64Encode(_spaceKey!),
      keyVersion: _joinKeyVersion,
      token: _sessionToken!,
      publicKeyB64: kp.publicKeyB64,
      privateKeyB64: kp.privateKeyB64,
    ));
    _completeWizard();
  }

  // ---- 文案辅助 ----

  /// 文案里"同伴"的单复数要用**秘境类型**：duo=单数、group=复数
  /// （英文 ICU select 的 `mode` 形参）。拿不到就退 'duo'（极早期渲染）。
  String get _copyMode =>
      (_role == _WizardRole.create ? _spaceKind : _joinSpaceMode) ?? 'duo';
}

/// 邀请链接扫码页：全屏相机预览，识别到二维码即返回其内容（自动填入与自动
/// 下一步由调用方 [_SetupPageState._scanInviteQr] 完成）。识别后立即关闭，
/// 未识别到时右上角 ✕ 取消返回。
class _InviteScannerPage extends StatefulWidget {
  const _InviteScannerPage();

  @override
  State<_InviteScannerPage> createState() => _InviteScannerPageState();
}

class _InviteScannerPageState extends State<_InviteScannerPage> {
  bool _resolved = false; // 防抖：连续帧重复识别只回传一次

  void _onDetect(BarcodeCapture capture) {
    if (_resolved) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        _resolved = true;
        Navigator.of(context).pop(value.trim());
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(l10n.setupPageScanInvite),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: MobileScanner(onDetect: _onDetect),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l10n.setupPageScannerHint,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// 空间入口页的选择卡片：大图标 + 名称，点按选择「创建秘境 / 加入秘境」。
/// 浅色品牌底 + 品牌色图标/文字，两张卡片左右并排（老板 2026-09-11）。
/// 图标收成 [Widget] 而不是 `IconData`：加入卡片用的是自绘的 [CuteHouseIcon]
/// （老板 2026-09-16），Material 字形表达不了。
class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.accentColor,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final Color backgroundColor;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: 132,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 图标槽位**固定 48 高**：两张卡片的图标尺寸本可以不同（创建是
                // Icon(44)，加入是自绘房子 46），而 Column 是居中的——列高差 2px 就会
                // 让两个标签差 1px（老板 2026-09-16 实测"加入"比"创建"低一点）。
                // 统一槽位后标签位置与图标尺寸解耦，以后改图标大小也不会再错位。
                SizedBox(
                  height: 48,
                  child: Center(child: icon),
                ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

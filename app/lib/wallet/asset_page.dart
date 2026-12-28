/// 资产页（2026-12-03，阶段2）——钱包 app 的主页。
///
/// 布局（todo.md）：
/// - 左上角 Logo 旁：可编辑账户名，点击弹层切换/添加账户（对应 einz 秘境列表弹层）
/// - 账户名下一行：区块链选择器（MVP 仅 Ethereum，UI 留位）
/// - 主体：默认卡号地址 + 余额 + 转账/收款入口
///
/// 数据：账户来自 WalletStore（Keychain），余额来自 EthRpcClient。
/// 只读展示 + 本地状态；出错给重试。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_lock_enforcer.dart';
import '../brand_logo.dart';
import '../widgets/brand_loading_body.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../theme/brand_tokens.dart';
import '../theme/type_tokens.dart';
import '../widgets/breathing_usd_text.dart' show BreathingUsdText;
import '../widgets/brand_gradient_background.dart';
import '../widgets/clickable.dart';
import '../widgets/cancel_button.dart';
import '../widgets/dialog_keyboard.dart';
import '../widgets/lock_app_bar_button.dart';
import '../widgets/main_menu.dart';
import '../widgets/menu_scrim.dart';
import '../widgets/middle_ellipsis_text.dart';
import '../widgets/set_lock_dialog.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart';
import '../widgets/top_notice.dart';
import '../walletconnect/wc_service.dart' show WcService;
import '../walletconnect/wc_ui.dart' show showWcSessionsSheet;
import 'add_coin_dialog.dart';
import 'coin_sheet.dart';
import 'coin_sheet_draft_store.dart';
import 'btc_client.dart';
import 'jetton_client.dart';
import 'price_service.dart' show defaultPriceProvider;
import 'usd_valuation.dart' show UsdValuation;
import 'rpc_client.dart';
import 'send_progress_store.dart';
import 'solana_client.dart' show SolanaRpcClient, solanaRpcUrls;
import 'solana_core.dart' show lamportsToSolString;
import 'ton_client.dart';
import 'wallet_backup_sheet.dart';
import 'wallet_coin_store.dart';
import 'wallet_core.dart';
import 'wallet_delete_flow.dart';
import 'wallet_store.dart';
import 'watch_address.dart' show derivedForWatchAddress, detectWatchAddress;
import 'wallet_wizard.dart';

// balancePending 常量统一在 coin_sheet.dart 声明（本文件已 import）。

/// 一个钱包在本 session 内最近一次获取的余额快照（切走时留存、再入场
/// 恢复显示用，老板 2026-12-11）。原始币串直接存展示值。
class _BalanceSnapshot {
  const _BalanceSnapshot({
    required this.eth,
    required this.sepolia,
    required this.btc,
    required this.btcTestnet,
    required this.polygon,
    required this.polygonAmoy,
    required this.bsc,
    required this.ton,
    required this.tonTestnet,
    required this.solana,
    required this.solanaDevnet,
    required this.tokens,
  });

  final String eth;
  final String sepolia;
  final String btc;
  final String btcTestnet;
  final String polygon;
  final String polygonAmoy;
  final String bsc;
  final String ton;
  final String tonTestnet;
  final String solana;
  final String solanaDevnet;
  final Map<String, String> tokens;
}

class AssetPage extends StatefulWidget {
  const AssetPage({
    super.key,
    required this.initialAccountId,
    this.onAllAccountsDeleted,
  });

  /// 启动门选定的账户（ cold 启动 = 上次用的账户；向导完成 = 新账户）。
  final String initialAccountId;

  /// 删掉最后一个钱包后通知启动门重置缓存账户表并切到向导页。
  final VoidCallback? onAllAccountsDeleted;

  @override
  State<AssetPage> createState() => _AssetPageState();
}

class _AssetPageState extends State<AssetPage>
    with SingleTickerProviderStateMixin {
  Map<String, WalletAccount>? _accounts;
  String? _currentId;
  String _balance = balancePending;
  // Sepolia 测试网原生币余额（独立状态；失败保留原值只染红）
  String _sepoliaBalance = balancePending;
  // BTC 余额（独立状态；legacy/bech32 地址余额相同，取 segwit 地址查；
  // 失败保留原值只染红）
  String _btcBalance = balancePending;
  // BTC 测试网原生币余额（独立状态；失败保留原值只染红）
  String _btcTestnetBalance = balancePending;
  // Polygon 原生币余额（独立状态；失败保留原值只染红）
  String _polygonBalance = balancePending;
  // Polygon Amoy 测试网余额（独立状态；失败保留原值只染红）
  String _polygonAmoyBalance = balancePending;
  // BNB Smart Chain 原生币余额（独立状态；失败保留原值只染红）
  String _bscBalance = balancePending;
  // TON 主网/测试网余额（独立状态；失败保留原值只染红）
  String _tonBalance = balancePending;
  String _tonTestnetBalance = balancePending;
  // Solana 主网/Devnet 余额（独立状态；失败保留原值只染红）
  String _solanaBalance = balancePending;
  String _solanaDevnetBalance = balancePending;
  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;

  /// 全余额刷新进行中（Settings 行刷新钮的转圈禁点态，老板 2026-12-11）。
  bool _refreshing = false;

  /// 刷新代数（老板 2026-12-11）：切换钱包时 +1，旧一轮查询的所有回填
  /// 按代数作废，新一轮不等旧轮跑完立即开查。
  int _refreshEpoch = 0;

  /// 正在跑的那一轮的代数（null = 无查询在跑）。
  int? _runningEpoch;

  /// 在途取价轮的代数（null = 无在途取价）。同代重入被拦，新代替换旧代
  /// （2026-12-26 评审 P3）。
  int? _pricesEpochInFlight;

  /// 当前屏幕上显示的余额属于哪个账户（老板 2026-12-11：切钱包时据此判断
  /// 是否清残留）。不能靠「_load 前后 _currentId 变没变」判断——弹层切换
  /// 是先改 _currentId 再调 _load，前后相同，判断永远为假（旧余额串显的
  /// 根因）。查询开跑时记录归属，重置/查询两头同步维护。
  String? _balancesForId;

  /// 本 session 内各钱包最近一次获取的余额快照（老板 2026-12-11：切走的
  /// 钱包余额留存，再入场立即显示缓存值而非三点，随后照常刷新覆盖）。
  /// 仅内存不持久化——跨 session 的「陈旧余额」有误导性，不缓存。
  final Map<String, _BalanceSnapshot> _balanceCache = {};

  /// 屏上余额存入缓存（归属钱包 id 非空时）。
  void _stashBalances() {
    final id = _balancesForId;
    if (id == null) return;
    _balanceCache[id] = _BalanceSnapshot(
      eth: _balance,
      sepolia: _sepoliaBalance,
      btc: _btcBalance,
      btcTestnet: _btcTestnetBalance,
      polygon: _polygonBalance,
      polygonAmoy: _polygonAmoyBalance,
      bsc: _bscBalance,
      ton: _tonBalance,
      tonTestnet: _tonTestnetBalance,
      solana: _solanaBalance,
      solanaDevnet: _solanaDevnetBalance,
      tokens: Map.of(_tokenBalances),
    );
  }

  /// 切换余额归属：屏上值先入缓存，再恢复目标钱包的缓存快照（没有则
  /// 回到三点）。恢复后照常发新查询，回来覆盖为新值。
  void _prepareBalancesFor(String? newId) {
    if (newId == _balancesForId) return;
    _stashBalances();
    _refreshEpoch++; // 旧轮作废（同原 _resetBalances 语义）
    _runningEpoch = null;
    // 失败标记按账户走：切走后旧账户的红不再属于新账户，否则新账户的卡
    // 会先红一下直到刷新成功（2026-12-13 评审 P2）
    _balanceFailedKeys.clear();
    _usd.resetForAccount();
    final snap = newId == null ? null : _balanceCache[newId];
    if (snap == null) {
      _balancesForId = null;
      _balance = _sepoliaBalance = _btcBalance = _btcTestnetBalance =
          _polygonBalance = _polygonAmoyBalance = _bscBalance = _tonBalance =
              _tonTestnetBalance = _solanaBalance = _solanaDevnetBalance =
                  balancePending;
      _tokenBalances.clear();
      return;
    }
    _balancesForId = newId;
    _balance = snap.eth;
    _sepoliaBalance = snap.sepolia;
    _btcBalance = snap.btc;
    _btcTestnetBalance = snap.btcTestnet;
    _polygonBalance = snap.polygon;
    _polygonAmoyBalance = snap.polygonAmoy;
    _bscBalance = snap.bsc;
    _tonBalance = snap.ton;
    _tonTestnetBalance = snap.tonTestnet;
    _solanaBalance = snap.solana;
    _solanaDevnetBalance = snap.solanaDevnet;
    _tokenBalances
      ..clear()
      ..addAll(snap.tokens);
  }

  /// 币种列表自动刷新（老板 2026-12-19）：每 61s（质数秒；原 179s 太长，
  /// 老板改为 1 分钟量级，等将来用的人多了再放慢防限流）。操作路径——
  /// 开弹层/切钱包/下拉/点钮——都会即时刷，自动只是兜底。
  /// 与下拉/点按共用 _refreshing 守卫互斥。
  Timer? _autoRefresh;
  // —— 自动锁屏 ——计时/后台重锁已上收根部 AppLockEnforcer（2026-12-07 方案 A）：
  // 停在任何弹窗/向导/弹层上也照锁。本页只回报 PIN 状态与自选时长；
  // 顶栏锁按钮由共享 LockAppBarButton 自查自治。
  // —— 币种列表（全局共享：默认币种 + 用户添加的合约代币）——
  List<WalletCoin> _coins = WalletCoinStore.builtinCoins;
  // 代币余额：key 用 coin.key（chain:合约），同地址跨链不串味
  final Map<String, String> _tokenBalances = {};
  /// USD 估值状态（按币累积最近成功价，仅内存不持久化），
  /// 随余额刷新一并取价；口径见 [UsdValuation]。
  final UsdValuation _usd = UsdValuation();

  /// 币价查询中：余额下方的 USD 估值行呼吸提示（老板 2026-12-23）。
  bool _pricesLoading = false;
  // 每账户派生缓存（老板 2026-12-11）：BIP39 种子 + BIP32/SLIP-0010 派生是
  // 重同步计算（几十至几百 ms），在 isolate 里跑（compute）不阻塞 UI；
  // _derivedCache 存算好的结果，_deriving 存进行中的 future 去重。
  final Map<String, DerivedAddressSet> _derivedCache = {};
  final Map<String, Future<DerivedAddressSet>> _deriving = {};

  /// 同步取已就绪的派生集：内存 → 账户 JSON（长期，老板 2026-12-12）。
  /// 读盘命中时指纹校验，助记词/passphrase 变了即作废。无结果返回 null，
  /// 由 [_derivedFor] 走 isolate 派生。build 路径直接调它，持久化命中时
  /// 首帧即出地址、不闪呼吸三点。
  DerivedAddressSet? _readyDerived(WalletAccount account) {
    // 观察地址账户无凭据可派生：由公开地址直接构造，不经 PBKDF2/缓存预热
    if (isWatchOnlyAccount(account)) {
      final info = detectWatchAddress(account.watchAddress);
      if (info == null) return null;
      return _derivedCache.putIfAbsent(
        account.id,
        () => derivedForWatchAddress(info),
      );
    }
    final done = _derivedCache[account.id];
    if (done != null) return done;
    final persisted = account.derivedAddresses;
    // 指纹里带了缓存结构版本号（WalletStore.derivedSchemaVersion）：结构
    // 变化时老缓存自动作废重算一次，不用在这里逐个字段查空。
    if (persisted != null &&
        account.derivedFingerprint ==
            WalletStore.derivedFingerprint(
              account.mnemonic,
              account.passphrase,
            )) {
      _derivedCache[account.id] = persisted; // 回填内存，后续免校验
      // 持久化命中同样预热（首帧点卡片不该再等 PBKDF2）。
      // 私钥账户不需要：key 直接构造私钥是微秒级，没有 PBKDF2 要预热。
      if (!isPrivateKeyAccount(account)) {
        warmAddressCache(
          persisted,
          account.mnemonic,
          tonNative: account.credentialType == credentialTypeTonNative,
        );
      }
      return persisted;
    }
    return null;
  }

  /// 当前账户的派生地址。三级缓存：[_readyDerived]（内存 + 账户 JSON）→
  /// isolate 派生。派生在 isolate 跑，UI 不卡顿；算好后异步回写账户 JSON，
  /// 下次开 app 免算。
  Future<DerivedAddressSet> _derivedFor(WalletAccount account) {
    final ready = _readyDerived(account);
    if (ready != null) return Future.value(ready);
    if (isWatchOnlyAccount(account)) {
      return Future.error(StateError('Invalid watch address'));
    }
    // isolate 派生（_deriving 去重并发调用）；TON 原生账户只派生 TON 地址组
    return _deriving.putIfAbsent(account.id, () {
      final privateKey = isPrivateKeyAccount(account);
      final future = compute(deriveAllAddressesFor, (
        mnemonic: account.mnemonic,
        tonNative: account.credentialType == credentialTypeTonNative,
        privateKey: privateKey,
      ));
      return future.then((set) {
        _derivedCache[account.id] = set;
        _deriving.remove(account.id);
        // 预热地址缓存：弹层首次打开也不用再跑一遍 PBKDF2（2026-12-13）
        // 私钥账户跳过（地址派生是微秒级，预热反而会在缓存里多留一份 key）
        if (!privateKey) {
          warmAddressCache(
            set,
            account.mnemonic,
            tonNative: account.credentialType == credentialTypeTonNative,
          );
        }
        if (mounted) setState(() {}); // 地址行/查询路径取缓存
        _persistDerived(account, set); // 异步回写，不挡本次返回
        return set;
      });
    });
  }

  /// 把派生结果写回账户 JSON（公开地址数据，与助记词同条目）。fire-and-forget：
  /// 写失败不影响本次使用（下次开 app 再算一遍而已），不打扰用户。
  /// 走 WalletStore.updateAccount 原子更新（老板 2026-12-12 审查 P3）：
  /// 读-改-写串行化，并发保存不再基于旧快照互相覆盖。
  Future<void> _persistDerived(
    WalletAccount account,
    DerivedAddressSet set,
  ) async {
    try {
      await WalletStore.updateAccount(
        account.id,
        (fresh) => fresh.copyWith(
          derivedAddresses: set,
          // 指纹必须来自产出 set 的那份 mnemonic（即 account），不能用 fresh：
          // 否则派生期间若助记词被换，会出现「旧地址 + 新指纹」骗过校验。
          derivedFingerprint: WalletStore.derivedFingerprint(
            account.mnemonic,
            account.passphrase,
          ),
        ),
      );
    } catch (_) {
      // 缓存写入失败静默：地址缓存是纯优化，不影响功能
    }
  }

  /// 当前显示的币种（剔除隐藏）——ReorderableListView 的 children 顺序
  /// 与拖拽 index 都按这个列表走。TON 原生账户（2026-12-13 并列账户方案）
  /// 只派生 TON 地址，非 TON 币种在枚举层直接不出现。
  List<WalletCoin> get _visibleCoins => _coins
      .where((c) => !_hidden.contains(c.key))
      .where(_chainVisibleForAccount)
      .toList();

  /// 当前账户是否 TON 原生助记词（仅 TON 链）。
  bool get _isTonNative => _current?.credentialType == credentialTypeTonNative;

  /// 当前账户是否私钥导入（EVM + BTC，不显示 TON）。
  bool get _isPrivateKey => _current != null && isPrivateKeyAccount(_current!);

  /// 当前账户是否观察地址（只读，无凭据）。
  bool get _isWatchOnly => _current != null && isWatchOnlyAccount(_current!);

  /// 账户级币种白名单（枚举层过滤，不进隐藏币机制）：
  /// tonNative 只留 TON 系；私钥账户只排除 TON（EVM + BTC + ERC-20 都在）；
  /// 观察账户只留导入地址所属链族；标准 BIP39 账户全部显示。
  bool _chainVisibleForAccount(WalletCoin coin) {
    if (_isWatchOnly) {
      return isWatchChainVisible(coin.chain, _current!.watchChain);
    }
    if (_isTonNative) return coin.chain.startsWith('ton');
    // 私钥账户只有 secp256k1 key；Solana 是 Ed25519 派生，不显示
    if (_isPrivateKey) {
      return !coin.chain.startsWith('ton') && !coin.chain.startsWith('solana');
    }
    return true;
  }

  /// 隐藏的币种（隐藏币托盘圆卡用），同样按账户级白名单过滤。
  List<WalletCoin> get _hiddenCoins => _coins
      .where((c) => _hidden.contains(c.key))
      .where(_chainVisibleForAccount)
      .toList();

  /// 弹层显示开关回调（老板 2026-12-08）：改内存集合 → 持久化 → 顶部通知
  /// → 立即重载账户与币种（不等关弹层）。两个弹层入口共用。
  /// 可见性全局公用（老板 2026-12-11）：直接写 wallet.hiddenCoins，
  /// 不再随账户走。
  Future<void> _onCoinVisibilityChanged(WalletCoin coin, bool visible) async {
    setState(() {
      visible ? _hidden.remove(coin.key) : _hidden.add(coin.key);
    });
    final overlay = Overlay.of(context, rootOverlay: true);
    final title = '${coin.symbol}/${chainDisplayName(coin.chain)}';
    final text = visible
        ? AppLocalizations.of(context)!.assetPageCoinShown(title)
        : AppLocalizations.of(context)!.assetPageCoinHidden(title);
    await WalletCoinStore.saveHiddenKeys(_hidden);
    // 顶部两栏合并后（2026-12-21）：通知条骑在顶栏底边与弹层上沿/资产列表顶的
    // 交界处，不再整条盖住弹层关闭钮。
    showTopNoticeOn(overlay, text, straddleTopBar: true);
    await _load();
    await _loadCoins();
  }

  /// 隐藏币圆卡拖拽落定：把新顺序写回 _coins 中隐藏币原有的槽位，
  /// 可见币位置保持不动，再持久化全局顺序（老板 2026-12-09）。
  Future<void> _onHiddenReorder(List<String> orderedKeys) async {
    setState(() {
      final hiddenIndices = <int>[];
      for (var i = 0; i < _coins.length; i++) {
        if (_hidden.contains(_coins[i].key)) hiddenIndices.add(i);
      }
      final byKey = {for (final coin in _coins) coin.key: coin};
      for (var i = 0; i < hiddenIndices.length && i < orderedKeys.length; i++) {
        final coin = byKey[orderedKeys[i]];
        if (coin != null) _coins[hiddenIndices[i]] = coin;
      }
    });
    await WalletCoinStore.saveOrder(_coins);
  }

  EthRpcClient? _rpc;
  // TON jetton 只读客户端（主/测试网各一个，复用 HTTP 连接池）
  final TonJettonClient _jettonMainnet = TonJettonClient(testnet: false);
  final TonJettonClient _jettonTestnet = TonJettonClient(testnet: true);

  WalletAccount? get _current =>
      _accounts?[_currentId] ??
      (_accounts?.isNotEmpty ?? false ? _accounts!.values.first : null);

  @override
  void initState() {
    super.initState();
    // 首屏不滑：控制器初值置 1（终态），只有切钱包才 forward(from: 0)。
    // 时长 600ms（老板 2026-12-09 要求放长）：300ms 太快，左右滑时
    // 整页一闪而过看不清转场方向。
    _walletSlide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..value = 1;
    _currentId = widget.initialAccountId;
    _resolveStartupAccount();
    _loadLockStatus();
    // 隐藏币集合全局公用（老板 2026-12-11）：启动时读一次 wallet.hiddenCoins，
    // 不再随账户切换重读。
    WalletCoinStore.loadHiddenKeys().then(
      (keys) => mounted ? setState(() => _hidden = keys) : null,
    );
    _loadCoins();
    _autoRefresh = Timer.periodic(
      const Duration(seconds: 61),
      (_) => _refreshBalance(),
    );
  }

  /// 读全局币种列表（默认币种 + 用户添加的代币）。代币余额由
  /// _refreshBalance 主循环统一拉取（含 61s 自动轮），这里不再单独查。
  Future<void> _loadCoins() async {
    final coins = await WalletCoinStore.loadCoins();
    if (!mounted) return;
    setState(() => _coins = coins);
  }

  /// 资产页「添加新币种」入口：弹添加弹窗，成功后刷新币种列表与余额。
  /// 与币种设置弹层里的同名按钮共用 [AddCoinDialog]（老板 2026-12-09）。
  Future<void> _showAddCoin() async {
    if (_current == null) {
      if (!mounted) return;
      showTopNotice(
        context,
        AppLocalizations.of(context)!.walletRequiredNotice,
      );
      return;
    }
    // TON 原生账户只列 TON 系宿主链；私钥账户只列 EVM 宿主链
    //（2026-12-13 / 2026-12-15 评审 P2：别让用户加一条永远不显示的代币）
    final chains = _isWatchOnly
        ? addCoinChains
            .where((c) => isWatchChainVisible(c, _current!.watchChain))
            .toList()
        : _isTonNative
        ? addCoinChains.where((c) => c.startsWith('ton')).toList()
        : _isPrivateKey
        ? addCoinChains.where(isEvmChain).toList()
        : addCoinChains;
    // BTC 观察地址等无合约代币的链过滤后为空：不是"即将支持"，而是与
    // 合约代币不兼容（将来也不会支持）。此前把空列表交给 AddCoinDialog，
    // chains.first 在 build 期抛 StateError，release 下表现为全灰无法继续
    //（老板 2026-12-28 正式版实测）。改为直接给顶部提示，不弹空表单。
    if (chains.isEmpty) {
      if (!mounted) return;
      showTopNotice(
        context,
        AppLocalizations.of(context)!.addCoinWatchOnlyUnsupported,
      );
      return;
    }
    final ok = await showEscDialog<bool>(
      context: context,
      // 含文字输入：禁误触关闭，必须点取消/保存（老板 2026-12-09，
      // 与改名弹窗/pin_prompt 同一体验口径）；showEscDialog 让 Esc = 取消
      barrierDismissible: false,
      builder: (ctx) => AddCoinDialog(chains: chains),
    );
    if (ok != true || !mounted) return;
    await _loadCoins();
    await _refreshBalance();
  }

  /// 逐个拉取代币余额（EVM ERC-20 + TON jetton）；单个失败不打断其余卡片。
  /// 逐币独立 setState（老板 2026-12-12：各币种余额独立显现的观感优于整批
  /// 跳出；切换失效的真凶已定位为弹层卡片被 LongPressDraggable 抢走点按，
  /// 与 setState 无关，故可恢复独立显现）。
  Future<void> _refreshTokenBalances(WalletAccount account, int epoch) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    final derived = await _derivedFor(account);
    final evmAddress = derived.evm;
    for (final coin in _coins.where((c) => c.contractAddress != null)) {
      // TON 原生账户：只刷 ton 家族代币（jetton），EVM 代币地址未派生
      if (derived.tonNative && !coin.chain.startsWith('ton')) {
        continue;
      }
      // 私钥账户反过来：TON/Solana 字段是空串，别拿空地址去查
      if (derived.privateKey &&
          (coin.chain.startsWith('ton') || coin.chain.startsWith('solana'))) {
        continue;
      }
      try {
        late final BigInt raw;
        if (coin.chain.startsWith('solana')) {
          final client = SolanaRpcClient(
            urls: solanaRpcUrls(coin.chain),
          );
          try {
            raw = await client.getTokenBalanceRaw(
              derived.solana,
              coin.contractAddress!,
            );
          } finally {
            client.dispose();
          }
        } else if (coin.chain.startsWith('ton')) {
          final testnet = isTestnetChain(coin.chain);
          raw = await (testnet ? _jettonTestnet : _jettonMainnet).fetchBalance(
            coin.contractAddress!,
            _tonRawAddressFor(account, coin.key, testnet, derived),
          );
        } else {
          final client = rpcClientForChain(coin.chain);
          try {
            raw = await client.getTokenBalance(
              coin.contractAddress!,
              evmAddress,
            );
          } finally {
            client.dispose();
          }
        }
        // 已切走钱包：本币结果丢弃（下同，各 helper 同款守卫）
        if (!valid()) return;
        setState(() {
          _tokenBalances[coin.key] = formatTokenAmount(raw, coin.decimals);
          _balanceFailedKeys.remove(coin.key);
        });
      } catch (_) {
        // 单个代币查询失败：保留数字/占位符原样，只把卡片余额染红，
        // 不打断其余卡片
        if (!valid()) return;
        _markBalanceFailure(coin);
      }
    }
  }

  /// 读锁屏状态并同步回报根部执法器（PIN 状态/阈值即时生效）。
  /// 弹窗关闭后 setState 让主菜单的 PIN 行重读；顶栏锁按钮自查自治。
  ///
  /// 只在初始化/写库后调用，**不要挂到 configRevision 监听上**：本方法会
  /// 回报 setPinStatus/setSeconds，挂上就是"广播→回报→广播"回环。
  /// 监听方（顶栏按钮、主菜单 PIN 行）只读 DB + setState，不回报。
  Future<void> _loadLockStatus() async {
    final lock = AppLockService(LocalDatabase.shared);
    final hasPin = await lock.isSetup;
    final seconds = await lock.loadLockSeconds();
    AppLockEnforcer.instance.setPinStatus(hasPin);
    AppLockEnforcer.instance.setSeconds(seconds);
    if (mounted) setState(() {});
  }

  /// 币种卡右端显示文本：null = 未上线币种（显示"即将支持"）。
  String? _coinBalanceText(WalletCoin coin) {
    // 代币优先：链上原生币余额不能当成该链合约代币的余额（老板 2026-12-08）；
    // 还没查到（本会话未获取）时也显示 pending 三点，而不是"即将支持"
    if (coin.contractAddress != null) {
      return _tokenBalances[coin.key] ?? balancePending;
    }
    if (coin.chain == 'sepolia') return _sepoliaBalance;
    if (coin.chain == 'bitcoin') return _btcBalance;
    if (coin.chain == 'bitcoin-testnet') return _btcTestnetBalance;
    if (coin.chain == 'polygon') return _polygonBalance;
    if (coin.chain == 'polygon-amoy') return _polygonAmoyBalance;
    if (coin.chain == 'bsc') return _bscBalance;
    if (coin.chain == 'ton') return _tonBalance;
    if (coin.chain == 'ton-testnet') return _tonTestnetBalance;
    if (coin.chain == 'solana') return _solanaBalance;
    if (coin.chain == 'solana-devnet') return _solanaDevnetBalance;
    return _balance; // 原生 ETH
  }

  /// 卡片第三行右侧的 USD 资产估值（老板 2026-12-22）。
  /// - 测试网币 / 无报价映射 / 余额 pending → null，不渲染估值行。
  /// - 取到价且余额可解析 → 「$1,234.56」（约等号默认人人都知道，不显示，
  ///   老板 2026-12-23）；小额（< $0.01 非零）用 6 位小数避免显示成 $0.00。
  /// - 不能计算出来（缺价 / 余额不可解析）且**初次计算成功前** → null，不显示
  ///   任何占位；成功后按当前余额 × 最近成功单价重算，缺价/取价失败时沿用旧价
  ///   并染红（宁空白不错数，老板 2026-12-25）。
  String? _coinUsdText(WalletCoin coin) {
    // 无报价映射的币（测试网 / 陌生合约币）整行不渲染，不显示占位
    // （老板 2026-12-24）；映射判断走归一层，不绑具体供应商。
    if (coin.isTestnet || !defaultPriceProvider().supports(coin)) return null;
    return _usd.textFor(coin.key, _coinBalanceText(coin));
  }

  /// 资产估值是否染红：现价或余额任一为旧/失败即红（与卡片余额失败标记同源），
  /// 与余额/费率「失败只翻红」口径一致。
  bool _coinUsdFailed(WalletCoin coin) => _usd.failedFor(
        coin.key,
        _coinBalanceText(coin),
        balanceFailed: _balanceFailedKeys.contains(coin.key),
      );

  /// 第三行左侧的市场单价（同一份币价快照，无额外请求）。
  String? _coinUnitPriceText(WalletCoin coin) {
    if (coin.isTestnet || !defaultPriceProvider().supports(coin)) return null;
    return _usd.unitPriceTextFor(coin.key);
  }

  bool _coinUnitPriceFailed(WalletCoin coin) =>
      _usd.unitPriceFailedFor(coin.key);

  /// 币种弹层刷新成功后的余额回传（老板 2026-12-11）：更新列表页对应币种
  /// 状态并入 session 缓存（归属当前钱包时），弹层与列表金额保持一致。
  void _onSheetBalanceChanged(
    WalletCoin coin,
    String value, {
    required bool failed,
  }) {
    setState(() {
      // 数字总是更新为弹层回传的 value（老板 2026-12-19 修复）：切抽屉换地址时，
      // 新地址的余额（可能是 "..." 或无缓存值）必须覆盖旧抽屉的数字，否则标签变了
      // 余额还停在旧地址。失败回传的 value 也是「当前地址应有值」（缓存或 ...），
      // 并非垃圾值，所以更新数字安全；颜色单独按 failed 标记。
      if (failed) {
        _balanceFailedKeys.add(coin.key);
      } else {
        _balanceFailedKeys.remove(coin.key);
      }
      if (coin.contractAddress != null) {
        _tokenBalances[coin.key] = value;
      } else {
        _setNativeBalance(coin.chain, value);
      }
    });
    // 归属当前钱包才入缓存：切走后屏上值已不属于任何缓存条目
    if (_balancesForId == _currentId) _stashBalances();
  }

  /// 原生币余额写入对应链的状态字段（弹层回传用）。
  void _setNativeBalance(String chain, String value) {
    switch (chain) {
      case 'sepolia':
        _sepoliaBalance = value;
      case 'bitcoin':
        _btcBalance = value;
      case 'bitcoin-testnet':
        _btcTestnetBalance = value;
      case 'polygon':
        _polygonBalance = value;
      case 'polygon-amoy':
        _polygonAmoyBalance = value;
      case 'bsc':
        _bscBalance = value;
      case 'ton':
        _tonBalance = value;
      case 'ton-testnet':
        _tonTestnetBalance = value;
      case 'solana':
        _solanaBalance = value;
      case 'solana-devnet':
        _solanaDevnetBalance = value;
      default: // 原生 ETH
        _balance = value;
    }
  }

  /// 币种卡片的地址行文本，走 [cardAddressFor] 与该币持久化的抽屉选择器
  ///（与余额、地址类型小标签 [_coinAddressTypeBadge] 同源，老板 2026-12-26：
  /// 切抽屉后卡片上的默认地址也该同步更新）。
  /// 派生还没算好时返回 null，[_coinAddressPending] 为真显示呼吸三点，算好后
  /// _derivedFor 内 setState 重建即出地址（老板 2026-12-11：切钱包立即生效，
  /// 地址算出前不留同步派生阻塞 UI）。
  String? _coinAddress(WalletCoin coin) {
    final account = _current;
    if (account == null) return null;
    final derived = _readyDerived(account);
    if (derived == null) {
      // 异步派生（不 await build 路径）：算好 setState 后本方法重跑命中缓存
      // 观察账户地址非法时 _derivedFor 返回 Future.error，fire-and-forget
      // 调用点必须 ignore 掉，否则每次 rebuild 都产生未处理异步异常（评审 2026-12-26）
      _derivedFor(account).ignore();
      return null;
    }
    return cardAddressFor(
      chain: coin.chain,
      derived: derived,
      btcAddressType:
          CoinSheetDraftStore.get(
                buildProgressKey(account.id, coin.key),
              )?.btcAddressType ??
          0,
      tonVersion: WalletStore.tonVersionFor(account, coin.key),
    );
  }

  /// 地址行是否该显示「派生中」呼吸三点：只有已上线的链、且派生集还没算好
  /// 才为真。未上线的链恒为 false（两种 null 语义分开，老板 2026-12-12）。
  bool _coinAddressPending(WalletCoin coin) {
    final account = _current;
    if (account == null || !DerivedAddressSet.supportsChain(coin.chain)) {
      return false;
    }
    return _readyDerived(account) == null;
  }

  /// 账户的隐藏币种 key 集合（随账户持久化在 Keychain）。
  /// 用字段而不是 getter：显示开关回调要原地改集合，getter 每次都新建 Set，
  /// 改完即丢（老板 2026-12-08 实测：关弹层后列表不变）。字段在 [_load]
  /// 里随账户重载同步，账户切换/持久化后都会回到磁盘真值。
  Set<String> _hidden = {};

  /// 余额获取失败的卡片标记（2026-12-13 老板拍板）：key 与余额缓存一致
  /// （coin.key）。失败时**保留数字/占位符原样，只染红**，直到下次获取
  /// 成功才移除。
  final Set<String> _balanceFailedKeys = {};

  /// 标记某币种余额获取失败：不清数字/占位符，只把卡片余额染红，
  /// 直到下次获取成功。
  void _markBalanceFailure(WalletCoin coin) {
    if (!mounted) return;
    setState(() => _balanceFailedKeys.add(coin.key));
  }

  /// 按链名标记原生币余额获取失败（各链刷新 helper 的 catch 里调，
  /// 用链名从币种列表反查对应的原生币卡）。
  void _markNativeBalanceFailure(String chain) {
    for (final c in _coins.where((c) => c.chain == chain)) {
      if (c.contractAddress == null) {
        _markBalanceFailure(c);
        return;
      }
    }
  }

  /// 长按锁屏徽标 → 安全码设置弹窗（einz 同款）；关闭后刷新 PIN/时长显示。
  Future<void> _showSetLockDialog() async {
    await showWalletSetLockDialog(
      context,
      payload: walletPlaceholderPayload(),
      db: LocalDatabase.shared,
    );
    if (!mounted) return;
    await _loadLockStatus();
  }

  @override
  void dispose() {
    _walletSlide.dispose();
    _rpc?.dispose();
    _jettonMainnet.dispose();
    _jettonTestnet.dispose();
    _autoRefresh?.cancel();
    _usd.dispose();
    super.dispose();
  }

  /// 启动钱包恢复（老板 2026-12-12）：优先回到上次退出时使用的钱包，
  /// 与钱包排序无关。持久化 id 无效（钱包已删/未记录）时回退
  /// initialAccountId（列表第一个）。恢复完成再进 _load，避免闪一次
  /// 默认钱包的余额查询。
  Future<void> _resolveStartupAccount() async {
    final last = await WalletCoinStore.loadLastAccountId();
    if (!mounted) return;
    if (last != null && last != _currentId) {
      final accounts = _accounts ?? await WalletStore.loadAccounts();
      if (!mounted) return;
      if (accounts.containsKey(last)) _currentId = last;
    }
    await _load();
  }

  Future<void> _load() async {
    final accounts = await WalletStore.loadAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _currentId ??= accounts.keys.firstOrNull;
    });
    // 屏上余额若不属于当前钱包（初始 null 也算），先清残留再查
    //（老板 2026-12-11：弹层切换先改 _currentId 再进这里，靠前后 id 对比
    // 判断永远为假，旧钱包余额曾因此串显）
    _prepareBalancesFor(_currentId);
    await _refreshBalance();
  }

  /// 取币价（老板 2026-12-22）：随余额刷新一并拉，成功按币覆盖快照，
  /// 失败或响应缺价都保留上一次成功价（不静默造假）。[epoch] 守卫同余额刷新
  /// ——切钱包后旧轮结果作废。取价失败不影响余额刷新，也不弹通知（估值只是附加信息）。
  Future<void> _refreshPrices(int epoch) async {
    // 在途守卫（epoch-aware）：弹层余额刷新与资产页 61s 轮可能重叠，同代的
    // 在途取价期间不重复发请求，也避免先回来的那轮把呼吸提前关掉
    // （老板 2026-12-25）；但只拦同代——切钱包后的新代请求必须照常发出，
    // 否则旧代在途轮（valid() 会丢弃结果）会吞掉新钱包的首次取价
    // （2026-12-26 评审 P3）。
    if (_usd.loading && _pricesEpochInFlight == epoch) return;
    _pricesEpochInFlight = epoch;
    bool valid() => mounted && _refreshEpoch == epoch;
    setState(() {
      _pricesLoading = true;
      _usd.setLoading(true);
    });
    try {
      final prices = await defaultPriceProvider().fetchPrices(_coins);
      if (!valid()) return;
      setState(() {
        _usd.applyPrices(prices);
        _pricesLoading = false;
        _usd.setLoading(false);
      });
    } on Object {
      // 与余额/费率同规则：保留上一轮旧价，只把估值行染红，
      // 不造假也不打断余额刷新（老板 2026-12-24）。
      if (valid()) {
        setState(() {
          _usd.markFailure();
          _pricesLoading = false;
          _usd.setLoading(false);
        });
      }
    } finally {
      // 只有本轮仍是那轮在途取价时才复位呼吸——切钱包后新代可能已在跑，
      // 旧轮的 finally 不能替它关掉（2026-12-26 评审 P3）。
      if (_pricesEpochInFlight == epoch) {
        _pricesEpochInFlight = null;
        if (mounted && _pricesLoading) {
          setState(() {
            _pricesLoading = false;
            _usd.setLoading(false);
          });
        }
      }
    }
  }

  Future<void> _refreshBalance() async {
    final account = _current;
    if (account == null) return;
    // 代数机制（老板 2026-12-11）：同一代已在跑则忽略（下拉/点钮不并发）；
    // 切钱包已把代数 +1，旧轮跑着也不挡新轮立即开查——旧轮回填时按代数
    // 核对，代数不同即作废（取代旧「_currentId 核对」守卫，语义相同但
    // 切换可打断旧轮）。
    if (_runningEpoch == _refreshEpoch) return;
    final epoch = _refreshEpoch;
    _runningEpoch = epoch;
    _balancesForId = account.id; // 本轮查询结果归属（回填与重置两头维护）
    setState(() {
      _refreshing = true; // 刷新钮进转圈禁点态
    });
    // 任意回填前的统一守卫：页面还在、代数没变（中途没切走钱包）。
    // 代数核对同时覆盖了账户核对——切钱包必经 _resetBalances 提升代数。
    bool valid() => mounted && _refreshEpoch == epoch;
    // TON 原生账户不派生 EVM/BTC 地址（并列账户方案），跳过这些请求——
    // 否则空地址查询必失败，红字/通知条会误导。
    if (!_isTonNative) {
      try {
        _rpc ??= EthRpcClient();
        final address = (await _derivedFor(account)).evm;
        final wei = await _rpc!.getBalance(address);
        if (!valid()) return;
        setState(() {
          _balance = wei.getInWei.toEtherString();
          _balanceFailedKeys.remove('ethereum');
        });
      } catch (e) {
        if (!valid()) return;
        // 失败：保留数字/占位符原样，只把卡片余额染红（2026-12-13）
        _markNativeBalanceFailure('ethereum');
      }
    }
    if (!valid()) return;
    // 其余各链互不依赖，并发拉取（2026-12-13 评审 P2）：原来 7 条链串行
    // await，一轮刷新 = 7 个 RTT 的延迟；并发后总耗时≈最慢的那条。
    // 切走钱包时不再像串行版那样「发一半就停」，但各函数回填前都核代数
    //（valid()），旧轮结果照样丢弃。
    final others = <Future<void>>[
      if (!_isTonNative) ...[
        // Sepolia 余额（公共 RPC 限流严，失败不阻断主流程）
        _refreshSepoliaBalance(account, epoch),
        // BTC 余额（blockstream/mempool 公共 API）
        _refreshBtcBalance(account, epoch),
        // BTC 测试网余额（Testnet3 端点）
        _refreshBtcTestnetBalance(account, epoch),
        // Polygon 余额
        _refreshPolygonBalance(account, epoch),
        // Polygon Amoy 测试网余额
        _refreshPolygonAmoyBalance(account, epoch),
        // BNB Smart Chain 余额
        _refreshBscBalance(account, epoch),
      ],
      // Solana 主网/Devnet 余额（Ed25519 派生地址，两网同址但账本独立）
      if (!_isPrivateKey && !_isTonNative) _refreshSolanaBalances(account, epoch),
      // TON 主网/测试网（toncenter 免 key）；私钥账户没有 TON 地址，跳过
      if (!_isPrivateKey) _refreshTonBalances(account, epoch),
      // 合约代币（USDT 等）：原先只在 _loadCoins 里查，与 _load 竞跑清
      // 缓存会丢结果 → 卡片无限呼吸；并入主循环后每轮全量刷新都覆盖
      _refreshTokenBalances(account, epoch),
      // 币价（老板 2026-12-22）：与余额并发取，失败不影响其余分支
      _refreshPrices(epoch),
    ];
    try {
      await Future.wait(others);
    } catch (_) {
      // 各分支内部都自带 try/catch，能漏到这里的只剩派生失败这类意外；
      // 吞掉是为了不让转圈永远转下去（下面的复位照常执行）
    }
    if (!valid()) return;
    if (mounted && _refreshEpoch == epoch) {
      setState(() => _refreshing = false);
      _runningEpoch = null;
    }
  }

  /// 按该币持久化的抽屉选择器取 TON 地址：0=V5 1=V4，未选过或老缓存缺
  /// V4 字段时回退派生集的默认 friendly 地址（2026-12-14 老板拍板：列表
  /// 卡片跟随用户所选的抽屉）。
  ///
  /// 默认值必须与弹层一致（[CoinSheetDraftStore.tonVersionFor]）：原生 TON
  /// 助记词账户的默认抽屉是 V4R2，硬编码 0 会让这类账户在**还没落过选择器**
  /// 时去查 V5，而弹层/领水的默认落点是 V4——首笔收款进 V4 后卡片恒显示 0
  /// （2026-12-14 评审）。选择器一旦落盘（含用户主动改选 V5），两边都以
  /// 草稿为准，不再回落到助记词格式的默认值。
  String _tonAddressFor(
    WalletAccount account,
    String coinKey,
    bool testnet,
    DerivedAddressSet derived,
  ) {
    final ton = tonWalletFromDerived(derived);
    if (ton == null) {
      return testnet ? derived.tonTestnetFriendly : derived.tonMainnetFriendly;
    }
    final set = WalletStore.tonVersionFor(account, coinKey) == 1
        ? ton.v4
        : ton.v5;
    return testnet ? set.testnetAddress : set.mainnetAddress;
  }

  /// 按该币持久化的抽屉选择器取 TON 原始地址（raw，jetton 查询用）：
  /// jetton 的余额挂在**同一个钱包地址**上，原生卡跟着抽屉走，jetton 卡也
  /// 必须跟着走——此前它恒用派生集的默认 raw（多链 V5 / 原生 V4），切到
  /// 另一版本后卡片余额和弹层对不上（2026-12-14 评审）。
  String _tonRawAddressFor(
    WalletAccount account,
    String coinKey,
    bool testnet,
    DerivedAddressSet derived,
  ) {
    if (derived.watchOnly) {
      return testnet ? derived.tonTestnetRaw : derived.tonRaw;
    }
    final ton = tonWalletFromDerived(derived);
    if (ton == null) return testnet ? derived.tonTestnetRaw : derived.tonRaw;
    final set = WalletStore.tonVersionFor(account, coinKey) == 1
        ? ton.v4
        : ton.v5;
    return testnet ? set.testnetRawAddress : set.rawAddress;
  }

  /// 按该币持久化的抽屉选择器取 BTC 地址：0=SegWit 1=Legacy 2=P2SH
  /// 3=Taproot，未选过用 SegWit（原默认）。
  String _btcAddressFor(
    WalletAccount account,
    String coinKey,
    bool testnet,
    DerivedAddressSet derived,
  ) {
    if (derived.watchOnly) return derived.watchAddress;
    final type =
        CoinSheetDraftStore.get(buildProgressKey(account.id, coinKey))
            ?.btcAddressType ??
        0;
    if (testnet) {
      return switch (type) {
        1 => derived.btcTestnetLegacy,
        2 => derived.btcTestnetP2sh,
        3 => derived.btcTestnetTaproot,
        _ => derived.btcTestnetSegwit,
      };
    }
    return switch (type) {
      1 => derived.btcLegacy,
      2 => derived.btcP2sh,
      3 => derived.btcTaproot,
      _ => derived.btcSegwit,
    };
  }

  /// 资产卡上的「地址类型」小标签文本（老板 2026-12-18）：标示当前余额所属
  /// 地址来自哪个抽屉，命名与抽屉共用 [btcAddressTypeLabel] /
  /// [tonContractVersionLabel]。非 TON/BTC 链无抽屉概念，返回 null 不显示标签。
  String? _coinAddressTypeBadge(WalletCoin coin, AppLocalizations l10n) {
    final account = _current;
    if (account == null) return null;
    final chain = coin.chain;
    if (chain == 'ton' || chain == 'ton-testnet') {
      return tonContractVersionLabel(
        l10n,
        WalletStore.tonVersionFor(account, coin.key),
      );
    }
    if (chain == 'bitcoin' || chain == 'bitcoin-testnet') {
      final type =
          CoinSheetDraftStore.get(
                buildProgressKey(account.id, coin.key),
              )?.btcAddressType ??
          0;
      return btcAddressTypeLabel(l10n, type);
    }
    return null;
  }

  /// TON 主网 + 测试网余额（SLIP-0010 派生地址，toncenter v2 查 balance）。
  /// 查哪个地址由该币持久化的抽屉选择器决定（2026-12-14 老板拍板：列表
  /// 卡片跟随用户所选的抽屉）。
  Future<void> _refreshTonBalances(WalletAccount account, int epoch) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    // 派生地址只算一次；派生失败则主网/测试网都标记失败。
    final DerivedAddressSet derived;
    try {
      derived = await _derivedFor(account);
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('ton');
        _markNativeBalanceFailure('ton-testnet');
      }
      return;
    }
    // 主网 / 测试网各自独立 try（老板 2026-12-19 实测）：断网时主网查询抛错
    // 不能挡住测试网查询——否则测试网从未被标记失败，卡片一直蓝点。
    // 两条网络互不影响：任一条失败只染红自己那条。
    try {
      final mainNanoton = await fetchTonBalanceNanoton(
        _tonAddressFor(account, 'ton', false, derived),
      );
      if (valid()) {
        setState(() {
          _tonBalance = nanotonToTonString(mainNanoton);
          _balanceFailedKeys.remove('ton');
        });
      }
    } catch (_) {
      if (valid()) _markNativeBalanceFailure('ton');
    }
    try {
      final testNanoton = await fetchTonBalanceNanoton(
        _tonAddressFor(account, 'ton-testnet', true, derived),
        testnet: true,
      );
      if (valid()) {
        setState(() {
          _tonTestnetBalance = nanotonToTonString(testNanoton);
          _balanceFailedKeys.remove('ton-testnet');
        });
      }
    } catch (_) {
      if (valid()) _markNativeBalanceFailure('ton-testnet');
    }
  }

  /// Polygon Amoy 测试网余额（EVM 同 ETH 派生，RPC 走 amoy 端点）。
  Future<void> _refreshPolygonAmoyBalance(
    WalletAccount account,
    int epoch,
  ) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    // dispose 放 finally：失败路径也释放（与 _refreshBscBalance 同口径）
    EthRpcClient? client;
    try {
      final address = (await _derivedFor(account)).evm;
      client = rpcClientForChain('polygon-amoy');
      final wei = await client.getBalance(address);
      if (!valid()) return;
      setState(() {
        _polygonAmoyBalance = wei.getInWei.toEtherString();
        _balanceFailedKeys.remove('polygon-amoy');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('polygon-amoy');
      }
    } finally {
      client?.dispose();
    }
  }

  /// Polygon 原生币余额（POL，EVM 同 ETH 派生路径，RPC 走 polygon 端点）。
  Future<void> _refreshPolygonBalance(WalletAccount account, int epoch) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    // dispose 放 finally：失败路径也释放（与 _refreshBscBalance 同口径）
    EthRpcClient? client;
    try {
      final address = (await _derivedFor(account)).evm;
      client = rpcClientForChain('polygon');
      final wei = await client.getBalance(address);
      if (!valid()) return;
      setState(() {
        _polygonBalance = wei.getInWei.toEtherString();
        _balanceFailedKeys.remove('polygon');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('polygon');
      }
    } finally {
      client?.dispose();
    }
  }

  /// BNB Smart Chain 原生币余额（BNB，EVM 同 ETH 派生路径，RPC 走 bsc 端点）。
  Future<void> _refreshBscBalance(WalletAccount account, int epoch) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    // dispose 放 finally：失败路径也释放，RPC 持续不可用时不再每周期泄漏
    // 一个客户端（评审 2026-12-26，与 _refreshSolanaBalances 同口径）
    EthRpcClient? client;
    try {
      final address = (await _derivedFor(account)).evm;
      client = rpcClientForChain('bsc');
      final wei = await client.getBalance(address);
      if (!valid()) return;
      setState(() {
        _bscBalance = wei.getInWei.toEtherString();
        _balanceFailedKeys.remove('bsc');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('bsc');
      }
    } finally {
      client?.dispose();
    }
  }

  /// Solana 主网 + Devnet 余额（两网同址、独立账本，各自独立 try 互不牵连）。
  Future<void> _refreshSolanaBalances(
    WalletAccount account,
    int epoch,
  ) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    final DerivedAddressSet derived;
    try {
      derived = await _derivedFor(account);
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('solana');
        _markNativeBalanceFailure('solana-devnet');
      }
      return;
    }
    for (final (chain, setter) in const [
      ('solana', true),
      ('solana-devnet', false),
    ]) {
      final client = SolanaRpcClient(urls: solanaRpcUrls(chain));
      try {
        final lamports = await client.getBalanceLamports(derived.solana);
        if (!valid()) return;
        setState(() {
          setter
              ? _solanaBalance = lamportsToSolString(lamports)
              : _solanaDevnetBalance = lamportsToSolString(lamports);
          _balanceFailedKeys.remove(chain);
        });
      } catch (_) {
        if (valid()) _markNativeBalanceFailure(chain);
      } finally {
        client.dispose();
      }
    }
  }

  /// BTC 余额（按该币持久化的抽屉选择器查 SegWit 或 Legacy 地址）。
  Future<void> _refreshBtcBalance(WalletAccount account, int epoch) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    try {
      final derived = await _derivedFor(account);
      final sats = await fetchBtcBalanceSats(
        _btcAddressFor(account, 'bitcoin', false, derived),
      );
      if (!valid()) return;
      setState(() {
        _btcBalance = satoshiToBtcString(sats);
        _balanceFailedKeys.remove('bitcoin');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('bitcoin');
      }
    }
  }

  /// BTC 测试网余额（Testnet3 端点；按抽屉选择器查 SegWit 或 Legacy）。
  Future<void> _refreshBtcTestnetBalance(
    WalletAccount account,
    int epoch,
  ) async {
    bool valid() => mounted && _refreshEpoch == epoch;
    try {
      final derived = await _derivedFor(account);
      final sats = await fetchBtcBalanceSats(
        _btcAddressFor(account, 'bitcoin-testnet', true, derived),
        testnet: true,
      );
      if (!valid()) return;
      setState(() {
        _btcTestnetBalance = satoshiToBtcString(sats);
        _balanceFailedKeys.remove('bitcoin-testnet');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('bitcoin-testnet');
      }
    }
  }

  /// Sepolia 测试网原生币余额（独立于主网 _balance）。
  Future<void> _refreshSepoliaBalance(WalletAccount account, int epoch) async {
    // 统一用代数守卫（切走即作废；A→B→A 快切时旧 A 轮也不会回填）
    bool valid() => mounted && _refreshEpoch == epoch;
    // dispose 放 finally：失败路径也释放（与 _refreshBscBalance 同口径）
    EthRpcClient? client;
    try {
      final address = (await _derivedFor(account)).evm;
      client = rpcClientForChain('sepolia');
      final wei = await client.getBalance(address);
      if (!valid()) return;
      // 测试网余额失败不影响主网（只把该卡染红）
      setState(() {
        _sepoliaBalance = wei.getInWei.toEtherString();
        _balanceFailedKeys.remove('sepolia');
      });
    } catch (_) {
      if (valid()) {
        _markNativeBalanceFailure('sepolia');
      }
    } finally {
      client?.dispose();
    }
  }

  /// 改名（账户切换弹层标题行点编辑 → 关弹层 → 弹改名框 → 保存）。
  Future<void> _renameAccount(WalletAccount account) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: account.name);
    final ok = await showDialog<bool>(
      context: context,
      // dialog 类弹窗（含文字输入）：必须点取消/保存关闭——点外部不关
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.assetPageRenameTitle),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          // 取消钮与提交钮同一块头（grayButtonStyle 最小 96x50，与全局
          // FilledButton 主题一致），只靠颜色区分（其他弹窗同款规范）
          CancelButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: dialogKeyboardFocusStyle(grayButtonStyle()),
          ),
          FilledButton(
            style: dialogKeyboardFocusStyle(FilledButton.styleFrom()),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.assetPageSave),
          ),
        ],
      ),
    );
    final newName = controller.text.trim();
    controller.dispose();
    if (ok != true || newName.isEmpty || newName == account.name) return;
    await WalletStore.saveAccount(account.copyWith(name: newName));
    await _load();
  }

  /// 删除当前钱包（老板 2026-12-27）：走 wallet_delete_flow 的三道确认
  /// （无 PIN 警告 / PIN 验证 / 名称确认），全过后删 Keychain 账户并清理
  /// 「上次使用的钱包」指针，切到剩余钱包；删光则回无账户空态。
  Future<void> _deleteAccount(WalletAccount account) async {
    final confirmed = await confirmWalletDelete(context, account: account);
    if (!confirmed || !mounted) return;
    await WalletStore.deleteAccount(account.id);
    // 指针若指向被删钱包就清掉，避免启动时恢复到幽灵 id
    final last = await WalletCoinStore.loadLastAccountId();
    if (last == account.id) {
      await WalletCoinStore.saveLastAccountId('');
    }
    final remaining = await WalletStore.loadAccounts();
    if (!mounted) return;
    if (remaining.isEmpty) {
      // 删掉最后一个钱包：绝不停在 "No wallet" 空态，直接进入向导页
      //（老板 2026-12-28）。通知启动门重置缓存账户表，避免后续重建又落回空态。
      widget.onAllAccountsDeleted?.call();
      final route = ModalRoute.of(context);
      if (widget.onAllAccountsDeleted == null ||
          (route != null && !route.isFirst)) {
        // 有锁解锁后进来的 AssetPage 是 push 出的路由（或无启动门回调）：
        // 直接替换为向导，完成后再替换回资产页（与 lock_page.dart 同款口径）
        final navigator = Navigator.of(context);
        navigator.pushReplacement(MaterialPageRoute<void>(
          builder: (_) => WalletWizard(
            db: LocalDatabase.shared,
            onDone: (id) async {
              final fresh = await WalletStore.loadAccounts();
              navigator.pushReplacement(MaterialPageRoute<void>(
                builder: (_) => AssetPage(
                  initialAccountId: id.isNotEmpty ? id : fresh.keys.first,
                  onAllAccountsDeleted: widget.onAllAccountsDeleted,
                ),
              ));
            },
          ),
        ));
      }
      return;
    }
    setState(() {
      if (_currentId == account.id) _currentId = null;
    });
    showTopNoticeOn(Overlay.of(context), AppLocalizations.of(context)!.walletDeleteDone);
    await _load();
    await _loadCoins();
  }

  /// 账户排序：order 升序；order 全 0（老数据未排序过）按创建时间兜底。
  List<WalletAccount> _sortedAccounts(Map<String, WalletAccount> accounts) {
    final list = accounts.values.toList();
    if (list.any((a) => a.order > 0)) {
      list.sort((a, b) => a.order.compareTo(b.order));
    } else {
      list.sort(
        (a, b) => (a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
      );
    }
    return list;
  }

  /// 账户切换 + 钱包设置弹层（老板 2026-12-21 把设置弹层并进来）：
  /// 标题＝当前钱包名 + 编辑钮，中间是账户卡片网格，底部是圆按钮区
  ///（添加钱包 / 改名 / 添加币种 / 备份 / WalletConnect / 删除钱包），原来的大「＋ 添加账户」
  /// 按钮被底部的「添加钱包」条目取代，已删除。
  ///
  /// 弹层是独立 route，页面 setState 不会重建它——改名后用 **StatefulBuilder
  /// 的局部 setState** 刷新弹层内的卡片（并同步页面数据）。
  Future<void> _showAccountSwitcher() async {
    await showDawnBottomSheet<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final accounts = _accounts ?? const <String, WalletAccount>{};
          final current = _current;
          final l10n = AppLocalizations.of(context)!;
          return SheetFrame(
            child: SafeArea(
              child: Padding(
                // 顶边 0：标题自己的 Padding 负责上 14 留白（同 einz space_switcher）
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  // 弹层撑满可用高度：矮屏时标题/添加按钮钉在两端，列表内部滚动
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 标题＝当前钱包名 + 编辑钮**合成一个胶囊**（老板 2026-12-22：
                    // 原先只有编辑钮 hover 出圆形背景，现把名称和图标一起包进一个
                    // Clickable，整块可点、hover 时整个胶囊出背景。关闭钮仍由
                    // SheetFrame 钉在左上角）
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Center(
                        child: Clickable(
                          behavior: HitTestBehavior.opaque,
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            final target = current;
                            if (target == null) return;
                            Navigator.pop(context);
                            _renameAccount(target);
                          },
                          child: Container(
                            // 默认态淡灰底（老板 2026-12-23）：全 app 淡灰按钮同档
                            // black@5%，与 SheetCloseButton / CancelButton / 添加钱包卡一致；
                            // Clickable 的 hover 5% 遮罩叠在上层，悬浮仍有反馈。
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            padding: const EdgeInsets.fromLTRB(12, 5, 10, 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // 名字过长时按可用宽度省略（老板 2026-12-21）：Flexible
                                // 把 Row 的剩余宽度给文字，编辑图标始终紧跟其后、不被挤出弹层。
                                Flexible(
                                  child: Text(
                                    current?.name ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: Colors.black87,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 标题下的安全说明（einz 许多弹层同款节奏；老板 2026-12-06：居中）
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Text(
                        AppLocalizations.of(context)!
                            .assetPageAccountsMnemonicHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    ),
                    // 钱包方卡网格（每行最多 3 张）：一钱包=一把锁（助记词即锁，
                    // 给用户实体记忆）；长按卡片即拖，松手即持久化顺序
                    Flexible(
                            child: _WalletGrid(
                              accounts: _sortedAccounts(accounts),
                              currentId: _currentId,
                              onAddWallet: () {
                                Navigator.pop(context);
                                _openWizard();
                              },
                              onSelect: (a) {
                          Navigator.pop(context);
                          if (a.id != _currentId) {
                            // 直接切：原先的 300ms 延迟是基于「pop 动画与切数据
                            // 同帧挤帧」的错误归因（真凶是点按被 LongPressDraggable
                            // 抢走，已修）。延迟只会让每次切换白等 300ms。
                            setState(() => _currentId = a.id);
                            // 记住上次使用的钱包（老板 2026-12-12）：启动恢复用
                            WalletCoinStore.saveLastAccountId(a.id);
                            // 走 _load：换钱包要清余额残留（可见性已全局公用，
                            // 老板 2026-12-11，不再需要按账户重读）
                            _load();
                          }
                        },
                        onChanged: () {
                          if (mounted) _load();
                        },
                      ),
                    ),
                    // 卡片列表与动作区之间的淡分隔线（老板 2026-12-23）：
                    // 面板去掉后靠一条细线分区，height 24 自带上下各约 12 留白。
                    Divider(
                      height: 24,
                      thickness: 1,
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                    // 底部功能按钮（老板 2026-12-23：圆形淡底图标 + 下方文字，
                    // 用「圆=动作 / 方=对象」的形状差异区别于上方金色钱包方卡；
                    // 原先包在外面的淡灰圆角面板一并去掉，避免又多一个大方块）。
                    // 改名 / 添加钱包 / 复现助记词（或私钥）/
                    // 删除钱包（老板 2026-12-28 移入；主菜单入口仍保留）/
                    // WalletConnect（老板 2026-12-25 移入）/ 添加币种
                    // 共 6 个按钮，
                    // 按钮定宽不随弹层拉伸，列数交给 Wrap 按可用宽度自适应、
                    // 间距 12；将来加按钮直接往这个列表里塞，放不下自动换行。
                    LayoutBuilder(
                          builder: (context, constraints) {
                            final cardWidth =
                                constraints.maxWidth < _sheetActionCardWidth
                                    ? constraints.maxWidth
                                    : _sheetActionCardWidth;
                            final cards = <Widget>[
                              _SheetActionCard(
                                width: cardWidth,
                                icon: Icons.add,
                                label: l10n.assetPageMenuAddWallet,
                                // 淡黄款色：与钱包卡同款奶金→柔金渐变圆底，图标用深金保证对比
                                accent: _sheetActionAddWalletColor,
                                circleDecoration: const BoxDecoration(
                                  gradient: BrandTokens.walletCardGradient,
                                  shape: BoxShape.circle,
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  _openWizard();
                                },
                              ),
                              _SheetActionCard(
                                width: cardWidth,
                                icon: Icons.edit_outlined,
                                label: l10n.assetPageRenameTitle,
                                accent: _sheetActionRenameColor,
                                onTap: () {
                                  final target = current;
                                  if (target == null) return;
                                  Navigator.pop(context);
                                  _renameAccount(target);
                                },
                              ),
                              _SheetActionCard(
                                width: cardWidth,
                                // 三个点+钥匙 = 复现助记词/私钥（与主菜单备份行
                                // 同款；Icons.key 与私钥导入标记冲突，老板
                                // 2026-12-27 改用它）
                                icon: Icons.password,
                                // 统一口径：助记词/私钥都叫「复现密钥」
                                label: l10n.walletBackupRevealAction,
                                accent: _sheetActionBackupColor,
                                onTap: () {
                                  final target = current;
                                  if (target == null) return;
                                  backupFromSheet(context, target);
                                },
                              ),
                              // 删除钱包（老板 2026-12-28 从主菜单加一份快捷入口
                              // 到这里，主菜单里仍保留；同款圆按钮，放不下自动换行；
                              // 2026-12-28 先与「添加币种」互换、再与「复现密钥」互换）
                              _SheetActionCard(
                                width: cardWidth,
                                icon: Icons.delete_outline,
                                label: l10n.walletDeleteAction,
                                accent: _sheetActionDeleteColor,
                                onTap: () {
                                  final target = current;
                                  if (target == null) return;
                                  Navigator.pop(context);
                                  _deleteAccount(target);
                                },
                              ),
                              // WalletConnect 会话管理（老板 2026-12-25 从主菜单
                              // 移入此处，与其余功能同款圆按钮；放不下自动换行）
                              if (WcService.instance.isAvailable)
                                _SheetActionCard(
                                  width: cardWidth,
                                  icon: Icons.link_rounded,
                                  label: l10n.wcTitle,
                                  accent: BrandTokens.activeColor,
                                  onTap: () {
                                    // pop 后 builder 的 context 即将失活，
                                    // 用根导航的 context 开新弹层（同上备份卡片口径）
                                    final rootCtx = Navigator.of(context,
                                            rootNavigator: true)
                                        .context;
                                    Navigator.pop(context);
                                    showWcSessionsSheet(rootCtx);
                                  },
                                ),
                              _SheetActionCard(
                                width: cardWidth,
                                icon: Icons.add_circle_outline,
                                label: l10n.assetPageAddCoin,
                                accent: _sheetActionAddCoinColor,
                                onTap: () {
                                  Navigator.pop(context);
                                  _showAddCoin();
                                },
                              ),
                            ];
                            // 列数取「可用宽能放下的」与「按钮总数」的较小值：限宽到
                            // 实际按钮占的整行宽度，整块 Center 居中；每行从同一左缘
                            // 起排，第二行第一个与第一行第一个对齐。将来加按钮也适用。
                            final fit =
                                ((constraints.maxWidth + _sheetActionSpacing) /
                                        (cardWidth + _sheetActionSpacing))
                                    .floor();
                            final columns = fit < cards.length ? fit : cards.length;
                            final rowWidth = columns * cardWidth +
                                (columns - 1) * _sheetActionSpacing;
                            return Center(
                              heightFactor: 1,
                              child: SizedBox(
                                width: rowWidth,
                                child: Wrap(
                                  alignment: WrapAlignment.start,
                                  spacing: _sheetActionSpacing,
                                  runSpacing: _sheetActionSpacing,
                                  children: cards,
                                ),
                              ),
                            );
                          },
                        ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openWizard() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WalletWizard(
          db: LocalDatabase.shared,
          onDone: (id) {
            setState(() => _currentId = id);
            // 新建钱包也算「上次使用」（老板 2026-12-12）
            WalletCoinStore.saveLastAccountId(id);
            _load();
          },
        ),
      ),
    );
  }

  // 横滑切换钱包的起点（onPointerDown 记录、onPointerUp 消费，见 build）。
  Offset? _walletSwipeStart;

  // 顶部下拉刷新累计距离（老板 2026-12-12：注释要求 ≥64px 才触发，原先
  // 无任何阈值、轻微回弹就刷整轮）。每次 OverscrollNotification 带的是
  // 增量，这里累加；手指按下/抬起时清零。
  double _pullRefreshAccum = 0;

  /// 横滑转场（老板 2026-12-09 改显式驱动）：以前用 AnimatedSwitcher 靠
  /// KeyedSubtree 的 key diff 隐式触发，切换成功却看不到动画——换成显式
  /// AnimationController，切钱包时直接 forward(from: 0)，不再依赖祖先
  /// 是否重建、key 是否比较成功，动画确定可见。
  late final AnimationController _walletSlide;

  /// 横滑方向（老板 2026-12-08，参照 einz 13710bb8）：true = 右滑回上一个，
  /// 新页**从左滑入**；false = 左滑，新页从右滑入——转场方向与手势一致。
  bool _walletEnterFromLeft = false;

  /// 左右滑切换相邻钱包（einz 48926715 同款）：按钱包弹层的拖拽顺序
  /// 循环切换（% n，最后一个再左滑回到第一个）；单钱包无动作。
  /// 切完立即重启显式转场：新页按手势方向从屏幕外滑入（见 build）。
  void _switchAdjacentWallet(int delta) {
    final accounts = _accounts;
    if (accounts == null || accounts.length < 2) return;
    final list = _sortedAccounts(accounts);
    final idx = list.indexWhere((a) => a.id == _currentId);
    final next = list[(idx < 0 ? 0 : idx + delta) % list.length];
    if (next.id == _currentId) return;
    setState(() {
      _walletEnterFromLeft = delta < 0;
      _currentId = next.id;
      // 横滑切换同样要记「上次使用的钱包」（老板 2026-12-12）
      WalletCoinStore.saveLastAccountId(next.id);
      // 横滑不走 _load，就地换余额归属：屏上值入缓存，新钱包有快照则
      // 立即显示（老板 2026-12-11）
      _prepareBalancesFor(next.id);
    });
    // 显式驱动：不依赖 AnimatedSwitcher 的 key diff（切换成功却没动画的根因）
    _walletSlide.forward(from: 0);
    _refreshBalance();
  }

  /// 钱包身份组：名称胶囊（→账户切换）+ 刷新余额钮。
  /// 老板 2026-12-21 新布局测试：从 Settings 行挪到顶栏，取代原
  /// 「DAWN Wallet +」添加钱包胶囊；Logo 保留在最左。设置齿轮与设置弹层
  /// 已删，其四个操作全部并入账户切换弹层（备份仍在主菜单也有一份）。
  Widget _buildWalletIdentity(BuildContext context, WalletAccount account) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Clickable(
            onTap: _showAccountSwitcher,
            behavior: HitTestBehavior.opaque,
            borderRadius: BorderRadius.circular(20),
            // 注意别加 alignment：Container 一旦带 alignment 就会撑满可用宽度，
            // 胶囊便不再贴合名字（老板 2026-12-12 实测）
            child: Container(
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 名称左侧的账户类型角标：与钱包卡同款（TON 原生 / 私钥一把
                  // 钥匙 / 助记词钥匙串 / 观察眼睛），老板 2026-12-28 给助记词
                  // 钱包也补上钥匙串图标
                  Semantics(
                    label: switch (account.credentialType) {
                      credentialTypeTonNative =>
                        AppLocalizations.of(context)!.accountBadgeTonNative,
                      credentialTypePrivateKey =>
                        AppLocalizations.of(context)!.accountBadgePrivateKey,
                      credentialTypeWatchOnly =>
                        AppLocalizations.of(context)!.accountBadgeWatchOnly,
                      _ => AppLocalizations.of(context)!.accountBadgeMnemonic,
                    },
                    child: _accountTypeBadge(
                      account,
                      size: 18,
                      color: const Color(0xFF1E2A44),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // 名称文字可伸缩：宽窗口按名字自身宽度铺开，窗口收窄时先省
                  // 名字（省略号），不挤图标。
                  Flexible(
                    child: Text(
                      account.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E2A44),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.expand_more,
                    size: 20,
                    color: Color(0xFF1E2A44),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        // 手动刷新全部余额（老板 2026-12-11 立，2026-12-21 挪到顶栏）：
        // 刷新中转圈禁点。顶栏空间紧，固定 34×34 纯图标，不随窗口变宽带文字。
        SizedBox(
          width: 34,
          height: 34,
          child: IconButton(
            onPressed: _refreshing ? null : _refreshBalance,
            padding: EdgeInsets.zero,
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Color(0xFF1E2A44),
                    ),
                  )
                : Icon(
                    Icons.refresh,
                    // 比锁屏图标（24）小一档
                    size: 20,
                    color: const Color(0xFF1E2A44),
                    semanticLabel:
                        AppLocalizations.of(context)!.refreshBalances,
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = _current;
    // 账户还在加载：整页保持与启动首屏一致（金蓝渐变 + 上移旋转 Logo，
    // 复用公共 BrandLoadingBody 避免与启动首屏 Logo 位置不一致而跳位），
    // 顶栏和内容等加载完一起出现
    if (_accounts == null) {
      return BrandLoadingBody(
        text: AppLocalizations.of(context)!.loadingAccounts,
      );
    }
    // 品牌渐变背景（wizard 同款）+ 菜单蒙版：菜单弹出时连 AppBar 一起变暗
    //（einz 1e09358b 同款）
    // 整页套 Listener 原始指针（einz 48926715 同款，避免手势竞技场打架）：
    // 左右滑快速切换相邻钱包——阈值同款：横向 >80px 且 ≥2 倍纵向，
    // 垂直滚动/点按不受影响。
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _walletSwipeStart = e.position;
        _pullRefreshAccum = 0; // 新手势：下拉累计清零
      },
      onPointerUp: (e) {
        _pullRefreshAccum = 0; // 手势结束：清零
        final start = _walletSwipeStart;
        _walletSwipeStart = null;
        if (start == null) return;
        final dx = e.position.dx - start.dx;
        final dy = e.position.dy - start.dy;
        if (dx.abs() < 80 || dx.abs() < dy.abs() * 2) return;
        // 左滑（dx<0）下一个、右滑（dx>0）上一个，同 PageView 口径
        _switchAdjacentWallet(dx < 0 ? 1 : -1);
      },
      // 整页滑入转场（老板 2026-12-09 显式驱动版）：切钱包时新页按手势方向
      // 从屏幕外滑入——左滑从右进、右滑从左进，600ms easeInOutCubic（位移
      // 分布在整段时间里，不会像 easeOutCubic 前半段就冲完）；含顶栏
      // 整页动，才有"整页被滑进来"的实体感。底下垫同款渐变，滑入露出的
      // 区域不穿帮。不再用 AnimatedSwitcher（隐式 key diff 会静默跳过动画）。
      child: Stack(
        children: [
          // 滑入过程中露出的底层：同款品牌渐变，不是黑底/白底
          const Positioned.fill(
            child: BrandGradientBackground(child: SizedBox.expand()),
          ),
          Positioned.fill(
            child: SlideTransition(
              position:
                  Tween<Offset>(
                    begin: Offset(_walletEnterFromLeft ? -1.0 : 1.0, 0),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(
                      parent: _walletSlide,
                      curve: Curves.easeInOutCubic,
                    ),
                  ),
              child: BrandGradientBackground(
                child: MenuScrim(
                  visible: _menuOpen,
                  // 交互信号由 main.dart 根部 Listener/滚动通知/键盘事件统一喂执法器
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    appBar: AppBar(
                      // 透明：让渐变背景透上来（渐变在 Scaffold 之下铺满整屏含顶栏）
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      // 列表滚动时 Flutter 默认会套用 scrolledUnderElevation（3）在顶栏上
                      // 蒙一层表面色/投影；这里保持常驻透明，滚动时不再突然变色
                      scrolledUnderElevation: 0,
                      // einz 聊天页同款布局（todo.md）：Logo 在左（→关于弹层），
                      // 旁边是账户名+下拉箭头（→账户切换/添加弹层）
                      titleSpacing: 0,
                      title: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Logo → 关于弹层（einz 锁屏页/聊天页同款交互）
                          // 高亮区离窗口边缘留 8px（与返回箭头一致），Logo 位置不变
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
                          // 新布局（老板 2026-12-21 测试）：顶栏原「DAWN Wallet +」
                          // 添加钱包胶囊换成「钱包名称胶囊 + 设置 + 刷新」——这几件
                          // 从下方 Settings 行挪上来；添加钱包入口在主菜单与账户切换弹层。
                          // Logo 保留在最左，窄窗口整组一起按 Flexible 收窄。
                          if (account != null) ...[
                            const SizedBox(width: 4),
                            Flexible(
                              child: _buildWalletIdentity(context, account),
                            ),
                          ],
                        ],
                      ),
                      actions: [
                        // 锁屏入口（与向导页共用组件；仅已设 PIN 时出现）
                        LockAppBarButton(onConfigure: _showSetLockDialog),
                        // 主菜单（einz 同款：☰ → PIN/语言/关于/退出；资产页传 showPin 显示 PIN 行）
                        WalletMainMenuButton(
                          showPin: true,
                          onAddCoin: _showAddCoin,
                          // 重命名当前钱包：直接弹改名框，与切换弹层里的
                          // 改名入口同一动作（老板 2026-12-20）
                          onRename: () {
                            final current = _current;
                            if (current != null) _renameAccount(current);
                          },
                          onAddWallet: _openWizard,
                          // 备份助记词（老板 2026-12-21）：设置弹层下架后，
                          // 唯一的备份入口挪到主菜单，仍走原来的安全码验证门
                          // 观察账户没有助记词/私钥可备份：不给备份入口
                          onBackup: _isWatchOnly
                              ? null
                              : () {
                                  final current = _current;
                                  if (current != null) {
                                    showMnemonicBackupWithGate(context,
                                        account: current);
                                  }
                                },
                          // 删除钱包（老板 2026-12-27）：名称确认 + PIN 门，
                          // 流程实现在 wallet_delete_flow.dart
                          onDelete: account == null
                              ? null
                              : () => _deleteAccount(account),
                          // WalletConnect 会话管理只在资产页菜单出现
                          showWalletConnect: true,
                          hasWallet: account != null,
                          onOpened: () => setState(() => _menuOpen = true),
                          onCanceled: () => setState(() => _menuOpen = false),
                        ),
                      ],
                    ),
                    body: account == null
                        ? Center(
                            child: Text(
                              AppLocalizations.of(context)!.assetPageNoAccounts,
                            ),
                          )
                        : Column(
                            children: [
                              const SizedBox(height: 6),
                              Expanded(
                                // 下拉刷新（老板 2026-12-11）：RefreshIndicator 的弹层指示器
                                // 整个不要（即使透明仍占位弹出、打扰列表）——用手动下拉检测
                                // 替代：列表在顶部继续下拉 ≥64px 触发 _refreshBalance，旋转
                                // 反馈统一由顶栏的刷新钮承担。
                                child: NotificationListener<ScrollNotification>(
                                  onNotification: (n) {
                                    if (_refreshing) return false;
                                    // 两种滚动物理都要覆盖（2026-12-12 复核）：clamping
                                    // 在顶部把越界量 clamp 掉 → 发 OverscrollNotification；
                                    // bouncing 允许 pixels 越界 → 发 ScrollUpdateNotification
                                    // （overscroll 恒 0，不会发 OverscrollNotification）。
                                    // 此前只认前者，弹性物理下顶部拖拽静默、刷新钮不转。
                                    // dragDetails 只在用户拖拽时非 null（滚轮/惯性为 null）
                                    double? delta;
                                    if (n is OverscrollNotification &&
                                        n.overscroll < 0 &&
                                        n.dragDetails != null) {
                                      delta = n.overscroll.abs();
                                    } else if (n is ScrollUpdateNotification &&
                                        n.scrollDelta != null &&
                                        n.scrollDelta! < 0 &&
                                        n.metrics.pixels <= 0 &&
                                        n.dragDetails != null) {
                                      delta = n.scrollDelta!.abs();
                                    }
                                    if (delta == null) return false;
                                    // 累计下拉距离，≥64px 才触发（老板 2026-12-12：
                                    // 修注释与代码不符——原先轻微回弹即刷整轮 7+ 端点）
                                    _pullRefreshAccum += delta;
                                    if (_pullRefreshAccum >= 64) {
                                      _pullRefreshAccum = 0;
                                      _refreshBalance();
                                    }
                                    return false;
                                  },
                                  child: ShaderMask(
                                    // 顶部渐隐：滚动内容在 Settings 栏下方柔和淡出，避免硬切
                                    shaderCallback: (bounds) =>
                                        LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: const [
                                            Colors.transparent,
                                            Colors.white,
                                          ],
                                        ).createShader(
                                          Rect.fromLTWH(0, 0, bounds.width, 12),
                                        ),
                                    blendMode: BlendMode.dstIn,
                                    child: ReorderableListView(
                                      shrinkWrap: true,
                                      // 仅长按可拖（卡片点击不受干扰，与设置弹层同款交互）
                                      buildDefaultDragHandles: false,
                                      // 拖拽浮起副本：0.9 缩放 + 握拳光标（设置弹层同款）
                                      proxyDecorator:
                                          (child, index, animation) {
                                            return Material(
                                              type: MaterialType.transparency,
                                              child: MouseRegion(
                                                cursor:
                                                    SystemMouseCursors.grabbing,
                                                child: AnimatedBuilder(
                                                  animation: animation,
                                                  builder: (context, _) {
                                                    final scale =
                                                        1.0 -
                                                        0.1 * animation.value;
                                                    return Transform.scale(
                                                      scale: scale,
                                                      child: child,
                                                    );
                                                  },
                                                ),
                                              ),
                                            );
                                          },
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        12,
                                        8,
                                        24,
                                      ),
                                      children: [
                                        // 币种卡片列表（老板 2026-12-05）：每个币种一张卡，左币种名 /
                                        // 右余额；点击弹出币种弹层（收款/转账）。隐藏的币种不显示。
                                        // index 必须用「可见列表」的位置——隐藏币跳过后 children
                                        // 顺序与 _coins 原索引错位，按原索引会拖错卡片（老板
                                        // 2026-12-08 实测长按缩放的是下方另一张卡）。
                                        for (
                                          var i = 0;
                                          i < _visibleCoins.length;
                                          i++
                                        )
                                          ReorderableDelayedDragStartListener(
                                            key: ValueKey(_visibleCoins[i].key),
                                            index: i,
                                            child: _CoinCard(
                                              symbol: _visibleCoins[i].symbol,
                                              // 首行小字：链名胶囊（老板
                                              // 2026-12-19：'@' 换 '/' 无空格）
                                              name:
                                                  '/${chainDisplayName(_visibleCoins[i].chain)}',
                                              balance: _coinBalanceText(
                                                _visibleCoins[i],
                                              ),
                                              // 第三行左侧市场单价（同一份币价快照）
                                              usdUnitPrice:
                                                  _coinUnitPriceText(
                                                _visibleCoins[i],
                                              ),
                                              usdUnitPriceFailed:
                                                  _coinUnitPriceFailed(
                                                _visibleCoins[i],
                                              ),
                                              // 第三行右侧 USD 资产估值（2026-12-22）
                                              usdApprox: _coinUsdText(
                                                _visibleCoins[i],
                                              ),
                                              // 询价中：估值行呼吸（2026-12-23）
                                              usdLoading: _pricesLoading,
                                              // 沿用旧估值（缺价/失败/余额不可解析）：染红（2026-12-24）
                                              usdFailed: _coinUsdFailed(
                                                _visibleCoins[i],
                                              ),
                                              // 余额获取失败染红（2026-12-13）
                                              failed: _balanceFailedKeys
                                                  .contains(
                                                    _visibleCoins[i].key,
                                                  ),
                                              address: _coinAddress(
                                                _visibleCoins[i],
                                              ),
                                              // 派生进行中：地址行显示呼吸三点占位
                                              addressPending:
                                                  _coinAddressPending(
                                                    _visibleCoins[i],
                                                  ),
                                              // 全币种刷新进行中：余额文字呼吸变色
                                              refreshing: _refreshing,
                                              testnet:
                                                  _visibleCoins[i].isTestnet,
                                              customToken:
                                                  _visibleCoins[i].custom,
                                              contractToken:
                                                  _visibleCoins[i]
                                                      .contractAddress !=
                                                  null,
                                              // 当前余额地址所属抽屉的小标签
                                              addressTypeBadge:
                                                  _coinAddressTypeBadge(
                                                    _visibleCoins[i],
                                                    AppLocalizations.of(
                                                      context,
                                                    )!,
                                                  ),
                                              iconAsset:
                                                  _visibleCoins[i].iconAsset,
                                              onTap: () async {
                                                final coin = _visibleCoins[i];
                                                // 已上线主网白名单（老板 2026-12-28
                                                // 补 solana：主网余额/历史/转账均已通，
                                                // 此前漏加导致只剩 devnet 能打开）
                                                if (coin.chain != 'ethereum' &&
                                                    !coin.isTestnet &&
                                                    coin.chain != 'bitcoin' &&
                                                    coin.chain != 'polygon' &&
                                                    coin.chain != 'bsc' &&
                                                    coin.chain != 'ton' &&
                                                    coin.chain != 'solana') {
                                                  // 与全局口径统一：顶部通知条（非底部 SnackBar，
                                                  // 老板 2026-12-09）
                                                  showTopNotice(
                                                    context,
                                                    AppLocalizations.of(
                                                      context,
                                                    )!.assetPageMoreChainsSoon,
                                                    straddleTopBar: true,
                                                  );
                                                  return;
                                                }
                                                await showCoinSheet(
                                                  context,
                                                  account: account,
                                                  // 左右滑动换币（2026-12-14）：把可见币整列交进去，
                                                  // 从点中的这枚开始翻
                                                  coins: _visibleCoins,
                                                  initialIndex: i,
                                                  // 列表已抓到的余额/失败色按枚传给弹层做初值
                                                  //（老板 2026-12-11 / 2026-12-13：打开即显示，
                                                  // 且两处颜色一致）
                                                  initialBalanceFor:
                                                      _coinBalanceText,
                                                  initialFailedFor: (coin) =>
                                                      _balanceFailedKeys
                                                          .contains(coin.key),
                                                  // 与资产卡共用同一份币价快照
                                                  valuation: _usd,
                                                  // 弹层刷新余额时一并取价：单价与资产价同步呼吸
                                                  onRefreshPrices: () =>
                                                      _refreshPrices(
                                                        _refreshEpoch,
                                                      ),
                                                  // 弹层刷新结果回传：数字与失败色一起同步
                                                  // （老板 2026-12-11 / 2026-12-13）
                                                  onBalanceResult:
                                                      (
                                                        coin,
                                                        value, {
                                                        required failed,
                                                      }) =>
                                                          _onSheetBalanceChanged(
                                                            coin,
                                                            value,
                                                            failed: failed,
                                                          ),
                                                  // 抽屉切换即时同步（老板 2026-12-18）：
                                                  // 复用同一套「余额+失败色」回传逻辑，列表页
                                                  // 立刻切到新地址槽位并重建抽屉标签，不等查询。
                                                  onDrawerChanged:
                                                      (
                                                        coin,
                                                        value, {
                                                        required failed,
                                                      }) =>
                                                          _onSheetBalanceChanged(
                                                            coin,
                                                            value,
                                                            failed: failed,
                                                          ),
                                                  // 弹层内切显示开关：立即持久化 + 重载列表
                                                  // + 顶部通知（回调内部已做，无需在此重复重载）
                                                  // 弹层不会因眼睛切换而关闭（老板
                                                  // 2026-12-15：留在原地等用户自己关）：
                                                  // 这里只持久化 + 重载列表，绝不 pop，
                                                  // 否则会把用户正在看的弹层/资产页弹掉。
                                                  onVisibilityChanged:
                                                      _onCoinVisibilityChanged,
                                                );
                                              // 抽屉切换的即时同步走 onDrawerChanged 回调
                                              //（老板 2026-12-18），不依赖弹层关闭时机。
                                            },
                                          ),
                                          ),
                                        // 余额获取失败已改走顶部通知条
                                        // （自动消失，2026-12-13）
                                        // 「添加新币种」卡（老板 2026-12-09）：蓝底主操作按钮，
                                        // 直接复用收款/转账同款 FilledButton.icon——配色（主题
                                        // activeColor）与悬停/点按反馈天然一致；外层撑满整宽，
                                        // 放在可见长卡与隐藏币圆卡之间。
                                        Padding(
                                          key: const ValueKey('__add_coin__'),
                                          padding: const EdgeInsets.only(
                                            bottom: 12,
                                          ),
                                          child: SizedBox(
                                            width: double.infinity,
                                            child: FilledButton.icon(
                                              onPressed: _showAddCoin,
                                              // 圆环加号：与主菜单「添加币种」图标统一
                                              //（老板 2026-12-11）
                                              icon: const Icon(
                                                Icons.add_circle_outline,
                                                size: 18,
                                              ),
                                              // 加阴影（同可见币 Card 的立体感）：蓝底按钮落在
                                              // 金蓝渐变背景的蓝色区易看不清，阴影把它托起来。
                                              // 只设 elevation/shadowColor，与全局主题 merge 后
                                              // 蓝底/字重/悬停点按反馈继续继承。
                                              style: FilledButton.styleFrom(
                                                elevation: 4,
                                                shadowColor: Colors.black
                                                    .withValues(alpha: 0.35),
                                              ),
                                              // 字号改回黑底时的 14（主题 FilledButton 默认 17）；
                                              // 只覆盖字号，蓝底/字重/反馈等继续继承主题
                                              label: Text(
                                                AppLocalizations.of(context)!
                                                    .assetPageAddCoin,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        // 隐藏币托盘（老板 2026-12-08 / 09）：一排只含 symbol 的
                                        // 圆形小卡，排在可见列表下方随其滚动（footer，不固定底座）；
                                        // 长按可拖拽排序（自研一路补位，同钱包网格），点击弹层内
                                        // 开关恢复显示。
                                        if (_hiddenCoins.isNotEmpty)
                                          _HiddenCoinTray(
                                            key: const ValueKey(
                                              '__hidden_tray__',
                                            ),
                                            coins: _hiddenCoins,
                                            onTapCoin: (coin) => showCoinSheet(
                                              context,
                                              account: account,
                                              // 隐藏币也在弹层内左右滑动换币
                                              //（2026-12-14），列表就是托盘这一排
                                              coins: _hiddenCoins,
                                              // 按 key 定位（WalletCoin 未覆写 ==，
                                              // 后台重载后旧实例 indexOf 会是 -1）
                                              initialIndex: _hiddenCoins
                                                  .indexWhere(
                                                    (c) => c.key == coin.key,
                                                  ),
                                              hidden: true,
                                              // 与可见币同口径：初值带金额与失败色，
                                              // 弹层打开那一下就和列表一致（2026-12-13）
                                              initialBalanceFor:
                                                  _coinBalanceText,
                                              initialFailedFor: (coin) =>
                                                  _balanceFailedKeys.contains(
                                                    coin.key,
                                                  ),
                                              // 与资产卡共用同一份币价快照
                                              valuation: _usd,
                                              // 弹层刷新余额时一并取价：单价与资产价同步呼吸
                                              onRefreshPrices: () =>
                                                  _refreshPrices(
                                                    _refreshEpoch,
                                                  ),
                                              // 弹层刷新结果回传：数字与失败色一起同步
                                              onBalanceResult:
                                                  (
                                                    coin,
                                                    value, {
                                                    required failed,
                                                  }) => _onSheetBalanceChanged(
                                                    coin,
                                                    value,
                                                    failed: failed,
                                                  ),
                                              // 抽屉切换即时同步（同可见币入口）
                                              onDrawerChanged:
                                                  (
                                                    coin,
                                                    value, {
                                                    required failed,
                                                  }) => _onSheetBalanceChanged(
                                                    coin,
                                                    value,
                                                    failed: failed,
                                                  ),
                                              // 开关打开：从隐藏集合移除，该币按其在全局
                                              // _coins 里的固有位置回到可见列表（不一定是末尾）。
                                              // 与可见币入口共用统一回调（通知+重载）
                                              // 同可见币入口：弹层不因切换而关，这里别 pop
                                              onVisibilityChanged:
                                                  _onCoinVisibilityChanged,
                                            ),
                                            onReorder: _onHiddenReorder,
                                          ),
                                      ],
                                      // 拖拽松手立即生效：更新顺序并持久化（老板 2026-12-08），
                                      // 不用等进设置弹层保存。oldIndex/newIndex 是可见列表
                                      // 的位置，需映射回 _coins 原索引再搬动。
                                      onReorderItem: (oldIndex, newIndex) {
                                        setState(() {
                                          final movedCoin =
                                              _visibleCoins[oldIndex];
                                          _coins.remove(movedCoin);
                                          // onReorderItem 的 newIndex 已被 Flutter 调整为
                                          // 「移除后的插入位置」（源码 if (newIndex > oldIndex)
                                          // newIndex -= 1），所以锚点必须取移除之后的可见列表。
                                          // 用移除前的 visible[newIndex] 会让向下拖少挪一格
                                          // （老板 2026-12-09 实测：放手位置 ≠ 落地位置）。
                                          final anchorCoin =
                                              newIndex < _visibleCoins.length
                                              ? _visibleCoins[newIndex]
                                              : null;
                                          if (anchorCoin == null) {
                                            _coins.insert(
                                              _coins.length,
                                              movedCoin,
                                            );
                                          } else {
                                            _coins.insert(
                                              _coins.indexOf(anchorCoin),
                                              movedCoin,
                                            );
                                          }
                                        });
                                        WalletCoinStore.saveOrder(_coins);
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 隐藏币圆卡托盘（老板 2026-12-09）：沿用钱包网格 _WalletGrid 的自研拖拽
/// 排序机制——LayoutBuilder + Stack + AnimatedPositioned + DragTarget +
/// LongPressDraggable，长按 150ms 启动、一路补位、松手落定并持久化。
/// 圆卡按可用宽度自动换行（Wrap 同款），点击仍弹显示开关。
class _HiddenCoinTray extends StatefulWidget {
  const _HiddenCoinTray({
    super.key,
    required this.coins,
    required this.onTapCoin,
    required this.onReorder,
  });

  final List<WalletCoin> coins;
  final ValueChanged<WalletCoin> onTapCoin;

  /// 拖拽落定后的新顺序（coin.key 列表），由父页写回全局 _coins 并持久化。
  final ValueChanged<List<String>> onReorder;

  @override
  State<_HiddenCoinTray> createState() => _HiddenCoinTrayState();
}

class _HiddenCoinTrayState extends State<_HiddenCoinTray> {
  static const double _chipSize = 56;
  static const double _gap = 10;

  /// 拖拽进行中（长按已激发）：整个托盘区换抓手光标。
  bool _dragActive = false;

  /// 拖拽中的原始槽位与当前悬停目标槽位（一路补位，同钱包网格）。
  int? _draggingFrom;
  int? _dragTargetIndex;

  /// 圆卡 i 在拖拽中的视觉槽位：被拖卡显示在目标槽位，其间的卡依次让位。
  int _displayedSlot(int cardIndex) {
    final from = _draggingFrom;
    final target = _dragTargetIndex;
    if (from == null || target == null) return cardIndex;
    if (cardIndex == from) return target;
    if (target < from && cardIndex >= target && cardIndex < from) {
      return cardIndex + 1;
    }
    if (target > from && cardIndex > from && cardIndex <= target) {
      return cardIndex - 1;
    }
    return cardIndex;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: _dragActive ? SystemMouseCursors.grabbing : MouseCursor.defer,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 圆卡 56 + 间距 10 手算槽位，复刻 Wrap 的自适应换行
          const cell = _chipSize + _gap;
          final columns = (constraints.maxWidth + _gap) ~/ cell;
          final safeColumns = columns < 1 ? 1 : columns;
          final rows = (widget.coins.length + safeColumns - 1) ~/ safeColumns;
          final totalH = rows * cell - _gap;
          return SizedBox(
            height: totalH,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < widget.coins.length; i++)
                  AnimatedPositioned(
                    key: ValueKey(widget.coins[i].key),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    left: (_displayedSlot(i) % safeColumns) * cell,
                    top: (_displayedSlot(i) ~/ safeColumns) * cell,
                    width: _chipSize,
                    height: _chipSize,
                    child: DragTarget<String>(
                      onWillAcceptWithDetails: (details) =>
                          details.data != widget.coins[i].key,
                      onMove: (details) {
                        final slot = _displayedSlot(i);
                        if (_dragTargetIndex != slot) {
                          setState(() => _dragTargetIndex = slot);
                        }
                      },
                      builder: (context, candidate, rejected) {
                        final coin = widget.coins[i];
                        return LongPressDraggable<String>(
                          data: coin.key,
                          // 长按 150ms 启动：托盘在可滚动列表里，点住即拖会
                          // 抢走手势仲裁导致列表滚不动（einz b754c7a4 教训）
                          delay: const Duration(milliseconds: 150),
                          onDragStarted: () => setState(() {
                            _dragActive = true;
                            _draggingFrom = i;
                            _dragTargetIndex = i;
                          }),
                          onDragEnd: (_) {
                            final from = _draggingFrom;
                            final target = _dragTargetIndex;
                            setState(() {
                              _dragActive = false;
                              _draggingFrom = null;
                              _dragTargetIndex = null;
                            });
                            if (from != null &&
                                target != null &&
                                from != target) {
                              final keys = widget.coins
                                  .map((c) => c.key)
                                  .toList();
                              final moved = keys.removeAt(from);
                              keys.insert(target, moved);
                              widget.onReorder(keys);
                            }
                          },
                          onDraggableCanceled: (_, _) => setState(() {
                            _dragActive = false;
                            _draggingFrom = null;
                            _dragTargetIndex = null;
                          }),
                          feedback: MouseRegion(
                            cursor: SystemMouseCursors.grabbing,
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 1.0, end: 0.8),
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              builder: (context, scale, child) =>
                                  Transform.scale(scale: scale, child: child),
                              child: Material(
                                elevation: 6,
                                shape: const CircleBorder(),
                                child: Container(
                                  // 拖影保持悬停时的灰蒙版（同钱包列表拖拽）：
                                  // 前景遮罩模拟 hover 态，持续整个拖拽过程，
                                  // 避免一开始拖拽就从变色闪回原色晃一下
                                  // （老板 2026-12-09）
                                  foregroundDecoration: BoxDecoration(
                                    color: BrandTokens.inkScrimColor.withValues(
                                      alpha: BrandTokens.inkHoverOpacity,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: _HiddenCoinChip(
                                    coin: coin,
                                    onTap: () {},
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // 原卡拖拽期间内容透明、占位保留、槽位不跳；与 child
                          // 同类型同 key，松手切换时 element 复用、hover 态不闪
                          childWhenDragging: _HiddenCoinChip(
                            key: ValueKey(coin.key),
                            coin: coin,
                            onTap: () {},
                            dimmed: true,
                          ),
                          child: _HiddenCoinChip(
                            key: ValueKey(coin.key),
                            coin: coin,
                            onTap: () => widget.onTapCoin(coin),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 隐藏币圆卡（老板 2026-12-08）：只含 symbol 的圆形小卡。配色（2026-12-14
/// 统一）：白底；自添浅黄底；测试币加亮青绿描边。点击弹层内开关恢复。
class _HiddenCoinChip extends StatelessWidget {
  const _HiddenCoinChip({
    super.key,
    required this.coin,
    required this.onTap,
    this.dimmed = false,
  });

  final WalletCoin coin;
  final VoidCallback onTap;

  /// 拖拽期间原位置的透明占位：只让内容透明，保留 Material + InkWell
  /// 本身，使 childWhenDragging 与 child 为同类型、松手时 element 复用，
  /// hover 状态不因 widget 重建而闪回原色（老板 2026-12-09）。
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final inkScrim = BrandTokens.inkScrimColor;
    // 测试币圆卡（老板 2026-12-14）：白底 + 亮青绿描边，与可见币卡片/
    // 详情弹层同色系；其余灰底 + 灰边，自添浅黄底不变。
    final borderColor = coin.isTestnet && !coin.custom
        ? const Color(0xFF00E676)
        : colors.outlineVariant.withValues(alpha: 0.6);
    // 背景色/圆边框放在 Material 上（老板 2026-12-09）：InkWell 的 hover/
    // 点按墨水必须画在 Material 上，若用不透明 Container 当背景会把墨水盖住，
    // 圆卡此前嵌在 Stack/DragTarget 链路里没有 Material，故完全不显示反馈。
    return Material(
      // dimmed 时背景/边框一起透明——原位置整个圆卡消失，只留缩小拖影，
      // 否则会残留一个纯色大圆 + 拖影小圆（一大一小两个，老板 2026-12-09）
      color: dimmed
          ? Colors.transparent
          : (coin.custom ? const Color(0xFFFFF4DB) : Colors.white),
      shape: CircleBorder(
        side: BorderSide(
          color: dimmed ? Colors.transparent : borderColor,
          width: coin.isTestnet && !coin.custom ? 1.6 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        customBorder: const CircleBorder(),
        // hover/点按：与可见币卡片同款中性半透明蒙版（老板 2026-12-09）
        hoverColor: inkScrim.withValues(alpha: BrandTokens.inkHoverOpacity),
        highlightColor: inkScrim.withValues(
          alpha: BrandTokens.inkHighlightOpacity,
        ),
        splashColor: inkScrim.withValues(alpha: BrandTokens.inkSplashOpacity),
        child: Opacity(
          // 只让内容透明、保留 Material + InkWell，与 child 同类型同 key，
          // 松手切换时 element 复用、hover 态不丢（老板 2026-12-09）
          opacity: dimmed ? 0 : 1,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    coin.symbol,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  // 测试网圆卡内嵌 Test 小标签（样式同可见卡琥珀徽标，
                  // 老板 2026-12-08）：浅黄/灰底统一深琥珀字（老板
                  // 2026-12-09：outline 灰字在黑底上看不清）
                  if (coin.isTestnet) ...[
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        AppLocalizations.of(context)!.assetPageTestnetBadge,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          color: Colors.green.shade800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 币种卡片：左侧币种图标/名称，右侧余额（老板 2026-12-05 的银行 app 式布局）。
/// 未上线币种 balance 传 null——点击提示"即将支持"。
class _CoinCard extends StatelessWidget {
  const _CoinCard({
    required this.symbol,
    required this.name,
    required this.onTap,
    this.balance,
    this.usdUnitPrice,
    this.usdUnitPriceFailed = false,
    this.usdApprox,
    this.address,
    this.addressPending = false,
    this.testnet = false,
    this.customToken = false,
    this.contractToken = false,
    this.addressTypeBadge,
    this.refreshing = false,
    this.usdLoading = false,
    this.usdFailed = false,
    this.failed = false,
    this.iconAsset,
  });

  /// 地址类型小标签（TON V5/V4、BTC SegWit/...），在其它徽标后显示；
  /// null = 无抽屉概念的链，不显示。
  final String? addressTypeBadge;

  /// 合约代币（自添或预置如 USDT）：名称旁挂青色「合约」徽标。
  final bool contractToken;

  /// 全币种刷新进行中：已有余额文字做深蓝↔浅蓝呼吸变色（老板 2026-12-12：
  /// 与弹层刷新反馈同款），刷新结束回普通样式。
  final bool refreshing;

  /// 上次余额获取是否失败（2026-12-13 老板拍板）：失败时保留数字/占位符
  /// 原样，只把颜色染红，直到下次获取成功。
  final bool failed;

  final String symbol;
  final String name;

  /// 余额展示文本；null = 未上线币种（右端显示"即将支持"）。
  final String? balance;

  /// 第三行左侧的市场单价（同一份币价快照，无额外请求）；null = 不渲染
  /// （测试网币 / 无报价映射），「$—」= 尚无历史价占位。
  final String? usdUnitPrice;

  /// 市场单价是否染红（取价失败或缺价沿用旧价）。
  final bool usdUnitPriceFailed;

  /// 第三行右侧的 USD 资产估值文本（老板 2026-12-22）；null = 不渲染
  /// （测试网币 / 无报价映射 / 余额未就绪 / 不能计算且尚无历史估值），
  /// 其余为当前估值或沿用旧值（旧值由 usdFailed 染红）。
  final String? usdApprox;

  /// 币价查询中：USD 单价与资产估值呼吸变色（老板 2026-12-23）；
  /// 资产估值在余额呼吸查询（[refreshing]）时也一起呼吸（老板 2026-12-25）。
  final bool usdLoading;

  /// 取价失败且保有旧价：USD 估值行染红（与余额/费率同规则，老板 2026-12-24）。
  final bool usdFailed;

  /// 收款地址（按该币抽屉选择器取当前默认地址，见 cardAddressFor）；
  /// null = 未上线的链或暂无账户——不渲染地址行。
  final String? address;

  /// 地址派生进行中（isolate 后台计算）：地址行显示呼吸三点占位，
  /// 区别于未上线链的直接不渲染（老板 2026-12-11）。
  final bool addressPending;

  /// 设置模式：null = 不可点击。
  final Future<void> Function()? onTap;

  /// 测试链（sepolia 等）：卡片背景改深色、文字改浅色（老板 2026-12-08：
  /// 与白底主网卡拉开更大区分度），名称旁另挂琥珀色「测试」徽标。
  final bool testnet;

  /// 用户自添代币：名称旁挂青色「自添」徽标，主网自添卡用原浅灰底
  /// （老板 2026-12-08：浅灰底从测试网移交给用户自添代币）；若同时是
  /// 测试网，底色仍按测试网走（测试网优先），身份靠「自添」徽标区分。
  final bool customToken;

  /// 官方图标资源路径（预置币）；null = 无图标（回退币种名首字母头像）。
  final String? iconAsset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 配色（老板 2026-12-09：黑底白字在列表里太突兀，改回早前悬停金黄
    // #FFC84A 的浅黄底 #FFF4DB，深色字）；测试网灰底；预置主网币主题白卡。
    final customBg = const Color(0xFFFFF4DB);
    final inkScrim = BrandTokens.inkScrimColor;
    final primaryText = colors.onSurface;
    final secondaryText = colors.onSurfaceVariant;
    final usdText = usdFailed ? Colors.red : secondaryText;
    final unitPriceText = usdUnitPriceFailed ? Colors.red : primaryText;
    // 余额获取失败时把数字/占位符染红（2026-12-13 老板拍板），直到下次
    // 获取成功才恢复品牌蓝——颜色即失败状态。
    final balanceColor = failed ? Colors.red : const Color(0xFF2271F7);
    // 图标 40px + 间距 12px：第三行单价按此缩进，与第一/二行文字左缘对齐。
    const coinIconSize = 40.0;
    const coinIconGap = 12.0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      // 底色（老板 2026-12-14：测试网灰底取消、主网卡显式白底——此前
      // 主网走 null 主题 Card 色，M3 默认是灰调 surfaceContainerLow，
      // 老板看着发灰）：自添代币浅黄底（含测试网自添）> 主网/测试网白卡。
      color: customToken ? customBg : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        // 测试币卡加一圈更明显的外边框（老板 2026-12-14）：亮青绿与「测试」
        // 徽标呼应。side 画在 shape 边界内，卡片总尺寸不变，不会比别的卡大一圈。
        side: BorderSide(
          color: testnet
              ? const Color(0xFF00E676)
              : colors.outlineVariant.withValues(alpha: 0.6),
          width: testnet ? 2.6 : 1.0,
        ),
      ),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        // hover/点按：中性半透明蒙版（老板 2026-12-09：金黄反馈太显眼，
        // 改回默认那种灰色蒙版）；深底卡用白灰、浅底卡用黑灰，色值/透明度
        // 统一在 BrandTokens 一处定义
        hoverColor: inkScrim.withValues(alpha: BrandTokens.inkHoverOpacity),
        highlightColor: inkScrim.withValues(
          alpha: BrandTokens.inkHighlightOpacity,
        ),
        splashColor: inkScrim.withValues(alpha: BrandTokens.inkSplashOpacity),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // 左侧：币种图标。预置币用官方图标（iconAsset），用户自添代币
                  // 无图标——回退币种名首字母头像（老板 2026-12-06）
                  if (iconAsset != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(coinIconSize / 2),
                      child: Image.asset(
                        iconAsset!,
                        width: coinIconSize,
                        height: coinIconSize,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _coinLetterAvatar(colors),
                      ),
                    )
                  else
                    _coinLetterAvatar(colors),
                  SizedBox(width: coinIconGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              symbol,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: primaryText,
                              ),
                            ),
                            // @ 链名小字（老板 2026-12-08：链名并入首行，
                            // 原第二行副标题删除）。老板 2026-12-17：@ 链名
                            // 包成灰色胶囊，方便一眼识别链名边界。
                            const SizedBox(width: 4),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryText,
                                  ),
                                ),
                              ),
                            ),
                            // 测试链徽标（琥珀底小圆角）：防测试币与真钱混淆。
                            // Flexible+ellipsis：窄窗口可压缩，避免 Row 溢出
                            if (testnet) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.green.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    AppLocalizations.of(context)!
                                        .assetPageTestnetBadge,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      // 测试网绿色系（老板 2026-12-10：与
                                      // Contract 黄系对调，自添币卡已是浅黄）
                                      color: Colors.green.shade800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            // 合约代币徽标（偏黄系小圆角，与测试网绿色区分）：
                            // 标识"这是合约代币"（自添+预置如 USDT，老板
                            // 2026-12-08）；老板 2026-12-10 与测试网对调——
                            // 自添币卡已是浅黄，Contract 也用黄系更一致。
                            // Flexible+ellipsis：窄窗口可压缩，避免 Row 溢出
                            if (contractToken) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFB930)
                                      .withValues(alpha: 0.30),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  AppLocalizations.of(context)!
                                      .assetPageContractBadge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF6B4400),
                                  ),
                                ),
                              ),
                            ),
                            ],
                            // 地址类型小标签（老板 2026-12-18）：放在其它徽标
                            // 后面，标示当前余额地址所属抽屉（V5/V4、SegWit…）。
                            // 淡蓝底，与测试绿/合约黄/链名灰区分。
                            // Flexible+ellipsis：窄窗口可压缩，避免 Row 溢出
                            if (addressTypeBadge != null) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF2E6BFF)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    addressTypeBadge!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF2E6BFF),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        // 地址（老板 2026-12-08 移到图标右侧、名称下方）：
                        // 每卡一条最通用收款地址，单行中省略；需要完整
                        // 地址时点卡片进弹层。派生进行中显示呼吸三点占位
                        //（老板 2026-12-11）
                        if (address != null) ...[
                          const SizedBox(height: 4),
                          MiddleEllipsisText(
                            address!,
                            style: TextStyle(
                              fontFamily: monospaceFontFamily,
                              fontSize: 12,
                              color: secondaryText,
                            ),
                          ),
                        ] else if (addressPending) ...[
                          const SizedBox(height: 4),
                          const _PendingAddressText(),
                        ],
                      ],
                    ),
                  ),
                  // 左列与余额之间留固定间距（老板 2026-12-12）：窄窗口下
                  // 名称/地址被压到最短时，余额不会直接顶住左列内容。
                  const SizedBox(width: 12),
                  // 右侧：资金余额；未上线币种显示"即将支持"；
                  // 尚未首次获取（...）时三点呼吸；刷新进行中已有余额
                  // 文字做呼吸变色（老板 2026-12-12）。字色与弹层（coin_sheet
                  // 余额行）同款品牌深蓝（老板 2026-12-12）。
                  // 2026-12-13 拍板：获取失败**保留数字/占位符，只把颜色
                  // 染红**，直到下次获取成功才恢复品牌蓝——颜色即失败状态，
                  // 不清数字也不加额外红字行。
                  // 余额：与左侧名称/地址（第一、二行）上下居中对齐；
                  // 未上线币种显示"即将支持"，尚未首次获取（...）时三点呼吸；
                  // 获取失败保留数字/占位符只染红（老板 2026-12-13 拍板）。
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (balance != null)
                        if (balance == balancePending)
                          // 三点：样式固定 16px（与等待态同款）；颜色=失败红/品牌蓝；
                          // 呼吸只表示「正在刷新」，与之前成功失败无关
                          // （老板 2026-12-13 拍板口径）
                          _PendingBalanceText(
                            color: balanceColor,
                            animate: refreshing,
                          )
                        else if (refreshing)
                          // 刷新中就呼吸（不论上次成败；失败时基色为红）
                          _BreathingBalanceText(
                            text: balance!,
                            baseColor: balanceColor,
                            key: ValueKey('breath-$balance'),
                          )
                        else
                          Text.rich(
                            balanceSizeSpan(
                              balance!,
                              balanceColor,
                              balanceColor.withValues(alpha: 0.4),
                            ),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: balanceColor,
                            ),
                          )
                      else
                        Text(
                          AppLocalizations.of(context)!.assetPageMoreChainsSoon,
                          style: TextStyle(fontSize: 12, color: secondaryText),
                        ),
                    ],
                  ),
                ],
              ),
              // 第三行：左=市场单价（与第一/二行文字左缘对齐），右=我的资产估值；
              // 同一份币价快照，无额外请求。卡片高度自然扩展，不挤压余额。
              if (usdUnitPrice != null || usdApprox != null) ...[
                // 与币名-地址行间距一致（4px）
                const SizedBox(height: 4),
                Row(
                  // 基线对齐：徽标文字、单价、右侧资产价底线平齐（字号不同也不错位）。
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    // 左组 Expanded + 右组 Expanded（右对齐）：Spacer + Flexible(loose)
                    // 会让估值紧贴在单价后面而不贴卡右缘，此处必须双 Expanded 撑满。
                    Expanded(
                      flex: 2,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          if (usdUnitPrice != null) ...[
                            // 图标 40 + 间距 12 的占位：单价与名称/地址左缘对齐。
                            SizedBox(width: coinIconSize + coinIconGap),
                            Flexible(
                              child: usdLoading
                                  ? BreathingUsdText(
                                      text: usdUnitPrice!,
                                      baseColor: unitPriceText,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    )
                                  : Text(
                                      usdUnitPrice!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: unitPriceText,
                                      ),
                                    ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (usdApprox != null)
                      Expanded(
                        flex: 1,
                        // 现价或余额任一在呼吸查询，资产估值就一起呼吸
                        child: usdLoading || refreshing
                            ? BreathingUsdText(
                                text: usdApprox!,
                                baseColor: usdText,
                                textAlign: TextAlign.right,
                              )
                            : Text(
                                usdApprox!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: usdText,
                                ),
                              ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 无官方图标的币种（用户自添代币）回退：币种名首字母圆形头像。
  Widget _coinLetterAvatar(ColorScheme colors) => CircleAvatar(
    radius: 20,
    backgroundColor: colors.primaryContainer,
    child: Text(
      symbol.substring(0, 1),
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: colors.onPrimaryContainer,
      ),
    ),
  );
}

/// 地址「派生进行中」的呼吸三点（老板 2026-12-11）：与余额三点同款
/// 动画，字号缩小适配地址行；算好后被地址文本替换、动画即释放。
class _PendingAddressText extends StatefulWidget {
  const _PendingAddressText();

  @override
  State<_PendingAddressText> createState() => _PendingAddressTextState();
}

class _PendingAddressTextState extends State<_PendingAddressText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.25,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: Text(
        balancePending,
        style: TextStyle(
          fontFamily: monospaceFontFamily,
          fontSize: 12,
          letterSpacing: 1.5,
          color: const Color(0xFF8A93A6),
        ),
      ),
    );
  }
}

/// 余额「尚未首次获取」的呼吸三点（老板 2026-12-11）：透明度 0.25↔1.0
/// 往复，表示查询进行中；拿到真值后整个组件被普通 Text 替换、动画即释放。
/// 余额占位三点。2026-12-13 统一口径：**呼吸只表示「正在刷新」**——
/// [animate] 为假时静态渲染（例如上次失败后停在三点、本轮还没开始刷）。
/// 颜色由调用方给（失败=红、正常=品牌蓝），字号固定 16px 与等待态一致。
class _PendingBalanceText extends StatefulWidget {
  const _PendingBalanceText({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  State<_PendingBalanceText> createState() => _PendingBalanceTextState();
}

class _PendingBalanceTextState extends State<_PendingBalanceText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _PendingBalanceText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !oldWidget.animate) {
      _controller.repeat(reverse: true);
    } else if (!widget.animate && oldWidget.animate) {
      _controller.stop();
      _controller.value = 1; // 停在最亮一档，别停在半透明
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Text _text() => Text(
    balancePending,
    style: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.5,
      color: widget.color,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return _text();
    return FadeTransition(
      opacity: Tween<double>(
        begin: 0.25,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: _text(),
    );
  }
}

/// 余额小数点前部分放大（老板 2026-12-12）：整数部分 22px、小数部分（含
/// 小数点）14px 且更淡（[fractionColor]，静态 = 基准色降不透明度 0.4，弹层
/// 同款），一眼区分小数点前后；无小数点（balanceFailed 等占位）时整串按基准 16px。
/// 基线由 Text 的统一 style 决定，大小字自然基线对齐。
TextSpan balanceSizeSpan(String balance, Color color, Color fractionColor) {
  final dot = balance.indexOf('.');
  // 无小数点（'0'、失败占位等）整串按**整数大小**显示（老板 2026-12-12：
  // 与弹层口径统一），占位更醒目。
  if (dot < 0) {
    return TextSpan(
      text: balance,
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
    );
  }
  return TextSpan(
    children: [
      TextSpan(
        text: balance.substring(0, dot),
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      ),
      TextSpan(
        text: balance.substring(dot),
        style: TextStyle(fontSize: 14, color: fractionColor),
      ),
    ],
  );
}

/// 列表卡片余额的呼吸变色（老板 2026-12-12）：与弹层（coin_sheet）刷新
/// 反馈同款——TweenAnimationBuilder 驱动 sin 呼吸，深蓝基准色↔浅透明往复；
/// 不改文字内容/字号/行高，布局零位移。循环计数 _breathCycle 每轮在
/// 1↔2 之间切换让 tween.end 变化，动画才能连续重启（end 恒为 1 会定格）。
class _BreathingBalanceText extends StatefulWidget {
  const _BreathingBalanceText({
    required this.text,
    required this.baseColor,
    super.key,
  });

  final String text;
  final Color baseColor;

  @override
  State<_BreathingBalanceText> createState() => _BreathingBalanceTextState();
}

class _BreathingBalanceTextState extends State<_BreathingBalanceText> {
  int _breathCycle = 0;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      // begin/end 同步平移（偶数轮 0→1、奇数轮 1→2）：每轮跨度恒为 1，
      // cos(value*2π) 恰好一周期，节奏匀速 900ms/轮；end 变化仍能让动画重启
      tween: Tween(
        begin: _breathCycle.isEven ? 0 : 1,
        end: _breathCycle.isEven ? 1 : 2,
      ),
      key: ValueKey(_breathCycle),
      duration: const Duration(milliseconds: 900),
      builder: (context, t, _) {
        final breath = 0.5 - 0.5 * math.cos(t * 2 * math.pi);
        final color = Color.lerp(
          widget.baseColor,
          widget.baseColor.withValues(alpha: 0.35),
          breath,
        );
        // 小数部分围绕自己的淡蓝基准做**同比例**呼吸（同样 1→0.35 的不透明
        // 度比），明暗对比与整数部分一致——若直接用整数呼吸色 ×0.4，色差被
        // 压扁后整段都很淡，呼吸只在整数上看得见（老板 2026-12-12）。
        final fractionColor = Color.lerp(
          widget.baseColor.withValues(alpha: 0.4),
          widget.baseColor.withValues(alpha: 0.4 * 0.35),
          breath,
        );
        return Text.rich(
          balanceSizeSpan(widget.text, color!, fractionColor!),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        );
      },
      onEnd: () {
        // 呼吸一轮结束递增 end 触发下一轮（仅 setState 不重启 tween.end=1 的动画）
        if (mounted) setState(() => _breathCycle++);
      },
    );
  }
}

/// 钱包卡片按导入类型显示的角标（老板 2026-12-15 立，2026-12-28 调整）：
/// TON 原生 → TON 图标；私钥导入 → 一把钥匙；BIP39 助记词（多把派生钥匙）
/// → 钥匙串（MDI key-chain 透明 PNG，按当前色着色）；观察账户 → 眼睛。
Widget _accountTypeBadge(
  WalletAccount account, {
  required double size,
  required Color color,
}) {
  switch (account.credentialType) {
    case credentialTypeTonNative:
      return Image.asset('assets/coins/ton.png', width: size, height: size);
    case credentialTypePrivateKey:
      return Icon(Icons.key, size: size, color: color);
    case credentialTypeWatchOnly:
      return Icon(Icons.visibility_outlined, size: size, color: color);
    default:
      return Image.asset(
        'assets/key_chain.png',
        width: size,
        height: size,
        color: color,
        colorBlendMode: BlendMode.srcIn,
      );
  }
}

/// 账户/钱包方卡网格（老板 2026-12-08）：每行最多 3 张，一个钱包=一把锁
///（助记词即锁，给用户实体记忆，卡片带锁形标识）。长按任意卡即拖，
/// 拖经其他卡时实时挪位，松手即持久化顺序。当前钱包只是实心蓝高亮，
/// 不固定首位（老板 2026-12-08：不放第一个了）。
class _WalletGrid extends StatefulWidget {
  const _WalletGrid({
    required this.accounts,
    required this.currentId,
    required this.onAddWallet,
    required this.onSelect,
    required this.onChanged,
  });

  final List<WalletAccount> accounts;
  final String? currentId;

  /// 静态「添加钱包」卡（占 slot 0，不进 _list、不参与排序）的点击回调。
  final VoidCallback onAddWallet;

  final ValueChanged<WalletAccount> onSelect;

  /// 拖拽落定、顺序持久化后通知父页刷新（余额列表等跟顺序无关，仅重载）。
  final VoidCallback onChanged;

  @override
  State<_WalletGrid> createState() => _WalletGridState();
}

class _WalletGridState extends State<_WalletGrid> {
  /// 卡片目标宽度：全平台按宽度自适应，放得下就多塞一张，避免大屏弹层
  /// 被拉得过大。取 104 使最小窗口 360px（弹层左右各 16 内边距 → 可用 328）
  /// 仍放下 3 列：(328+8)/(104+8)=3（老板 2026-12-21；2026-12-25 取消手机
  /// 端强制 3 列，避免极窄窗口出现负 cellW）。
  static const double _cardWidth = 104;
  static const double _gap = 8;
  /// 卡片区上下磨砂渐隐区的高度（老板 2026-12-21）。卡片区上下各留一段等高的
  /// 空白，滚动到顶/底时首末行卡片完整、不顶进磨砂区——否则磨砂盖在卡片上，
  /// 让人误以为上下还有内容可拉（与币种列表 padding 同款做法）。
  static const double _fadePx = 12;

  /// 工作副本：拖拽期间不动，松手提交顺序后写回本地库。
  late List<WalletAccount> _list;

  /// 拖拽排序进行中（长按已激发拖拽）：桌面端鼠标全程抓手（einz ab498380）。
  bool _dragActive = false;

  /// 拖拽中的原始槽位与当前悬停目标槽位（老板 2026-12-08：拖到哪补到哪
  /// 的"一路补位"）。拖拽期间 _list 不动，只让其他卡按让位后的视觉槽位
  /// 动画滑动，松手才提交顺序——与系统 ReorderableListView 同款体验。
  int? _draggingFrom;
  int? _dragTargetIndex;

  /// 拖拽起点时刻（老板 2026-12-12 审查 P3）：onDragEnd 用时长门槛区分
  /// 「被抢走的点按」（<400ms 补做切换）与长按查看/取消拖拽（no-op）。
  DateTime? _dragStartedAt;

  /// 卡 i 在拖拽中的**视觉槽位**：被拖卡显示在目标槽位，其间的卡依次让位。
  int _displayedSlot(int cardIndex) {
    final o = _draggingFrom;
    final t = _dragTargetIndex;
    if (o == null || t == null) return cardIndex;
    if (cardIndex == o) return t;
    if (t < o && cardIndex >= t && cardIndex < o) return cardIndex + 1;
    if (t > o && cardIndex > o && cardIndex <= t) return cardIndex - 1;
    return cardIndex;
  }

  @override
  void initState() {
    super.initState();
    _list = List.of(widget.accounts);
  }

  @override
  void didUpdateWidget(covariant _WalletGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父页账户集合变化（改名/新建）时重置工作副本
    if (widget.accounts != oldWidget.accounts) {
      _list = List.of(widget.accounts);
    }
  }

  Future<void> _persist() async {
    await WalletStore.saveAll([
      for (var i = 0; i < _list.length; i++) _list[i].copyWith(order: i),
    ]);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    // 拖拽进行中整个卡片区（含卡片间隙）都换抓手（einz d31b0cbd 同款）；
    // 非拖拽时 defer，回退各卡自带的抓手光标。MouseRegion 包在网格内部，
    // 不套在 Flexible 外（避免隔断 ParentData 链）。
    return MouseRegion(
      cursor: _dragActive ? SystemMouseCursors.grabbing : MouseCursor.defer,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 槽位坐标手算（列 x、行 y），卡片挂 AnimatedPositioned——重排时
          // 其他卡**自动滑进空位**（老板 2026-12-08，系统 ReorderableListView
          // 同款体验）
          // 列数统一按宽度自适应（含手机，老板 2026-12-25 拍板）：卡片目标宽
          // _cardWidth，放得下就多塞一张；最少 1 列、不设上限——避免极窄
          // 宽度下强制 3 列出现负值 cellW 导致布局溢出
          final rawColumns =
              (constraints.maxWidth + _gap) ~/ (_cardWidth + _gap);
          final columns = rawColumns < 1 ? 1 : rawColumns;
          final cellW =
              (constraints.maxWidth - (columns - 1) * _gap) / columns;
          final cellH = cellW;
          // slot 0 留给静态「添加钱包」卡，钱包卡整体后移一格。_list 仍是
          // 纯钱包数据，拖拽下标与持久化 order 都不受影响（老板 2026-12-21）
          final cells = _list.length + 1;
          final rows = (cells + columns - 1) ~/ columns;
          final totalH = rows * cellH + (rows - 1) * _gap;
          // 矮屏时网格可能超出可用高度：套 SingleChildScrollView 内部滚动，
          // 底部「添加账户」按钮固定在弹层底部不随列表滚（老板 2026-12-12 反馈）
          final scrollView = SingleChildScrollView(
            // 上下留白与磨砂渐隐区等高：滚到顶/底时首末行卡片完整、不顶进磨砂区
            // （老板 2026-12-21；与币种列表 padding 24 + 渐隐 24 同款做法）。
            padding: EdgeInsets.symmetric(vertical: _fadePx),
            child: SizedBox(
              height: totalH,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 静态「添加钱包」卡：占 slot 0，不进 _list、不参与拖拽排序
                  AnimatedPositioned(
                    key: const ValueKey('add-wallet-card'),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    left: 0,
                    top: 0,
                    width: cellW,
                    height: cellH,
                    child: _AddWalletCard(onTap: widget.onAddWallet),
                  ),
                  for (var i = 0; i < _list.length; i++)
                    AnimatedPositioned(
                      key: ValueKey(_list[i].id),
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      // +1 给静态添加卡腾出 slot 0；_displayedSlot 仍是 _list 下标
                      left: ((_displayedSlot(i) + 1) % columns) * (cellW + _gap),
                      top: ((_displayedSlot(i) + 1) ~/ columns) * (cellH + _gap),
                      width: cellW,
                      height: cellH,
                      child: DragTarget<String>(
                        onWillAcceptWithDetails: (details) =>
                            details.data != _list[i].id,
                        // 拖拽期间 _list 不动：悬停只更新目标槽位，其他卡按
                        // 让位槽位动画滑过去（"一路补位"）；松手才提交顺序
                        onMove: (details) {
                          final slot = _displayedSlot(i);
                          if (_dragTargetIndex != slot) {
                            setState(() => _dragTargetIndex = slot);
                          }
                        },
                        builder: (context, candidate, rejected) {
                          final a = _list[i];
                          // 长按（150ms）启动拖拽：多钱包时网格内部要能竖向滚动，
                          // 点住即拖会抢走手势仲裁导致滚不动（einz b754c7a4 教训）。
                          // 原地松手仍是单击切换，拖经其他卡实时补位（一路补位）。
                          return LongPressDraggable<String>(
                            data: a.id,
                            delay: const Duration(milliseconds: 150),
                            onDragStarted: () => setState(() {
                              _dragActive = true;
                              _draggingFrom = i;
                              _dragTargetIndex = i;
                              // 记录起拖时刻：真·拖拽通常远超 400ms，被抢走的
                              // 点按则很快松手（<400ms），据此区分两种手势
                              _dragStartedAt = DateTime.now();
                            }),
                            onDragEnd: (_) {
                              if (mounted) setState(() => _dragActive = false);
                              // 落定：被拖卡挪到目标槽位
                              final from = _draggingFrom;
                              final to = _dragTargetIndex;
                              _draggingFrom = null;
                              _dragTargetIndex = null;
                              if (from != null && to != null && from != to) {
                                // 真·换序：提交新顺序并持久化
                                final moved = _list.removeAt(from);
                                _list.insert(to, moved);
                                _persist();
                              } else if (from != null && from < _list.length) {
                                // 没有实际位移 —— 可能是一次被 LongPressDraggable
                                // 抢走的点按（TapGestureRecognizer 在手势竞技场里
                                // 输给长按，_WalletCard.onTap 不触发），也可能是
                                // 长按不动 / 拖起又放回的取消操作。用时长门槛区分
                                //（老板 2026-12-12 审查 P3）：只有短按（<400ms）
                                // 才补做切换，长按查看/取消拖拽保持原 no-op。
                                final started = _dragStartedAt;
                                final quick =
                                    started != null &&
                                    DateTime.now().difference(started) <
                                        const Duration(milliseconds: 400);
                                if (quick) widget.onSelect(_list[from]);
                              }
                            },
                            onDraggableCanceled: (_, _) {
                              // onDragEnd 已先于此回调执行（见 Flutter drag_target.dart）：
                              // 上面已把点按补做掉，这里只做状态清理，绝不触发刷新。
                              if (mounted) {
                                setState(() {
                                  _dragActive = false;
                                  _draggingFrom = null;
                                  _dragTargetIndex = null;
                                });
                              }
                            },
                            feedback: MouseRegion(
                              // 拖拽进行中显示抓取光标（老板 2026-12-08）
                              cursor: SystemMouseCursors.grabbing,
                              // 0.8 倍向**中心**均匀缩，带 200ms 渐变缓冲（老板
                              // 2026-12-08：不要一下子突变）；Transform 默认绕中心缩
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 1.0, end: 0.8),
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                builder: (context, scale, child) =>
                                    Transform.scale(scale: scale, child: child),
                                child: Material(
                                  elevation: 6,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    // 拖影保持悬停时的灰蒙版（老板 2026-12-09）：
                                    // 前景遮罩模拟 hover 态，持续整个拖拽过程
                                    // 直到松手
                                    foregroundDecoration: BoxDecoration(
                                      color: BrandTokens.inkScrimColor
                                          .withValues(
                                            alpha: BrandTokens.inkHoverOpacity,
                                          ),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: SizedBox(
                                      width: cellW,
                                      height: cellH,
                                      child: _WalletCard(
                                        account: a,
                                        current: a.id == widget.currentId,
                                        onTap: () {},
                                        mouseCursor:
                                            SystemMouseCursors.grabbing,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // 原卡拖拽期间内容透明、只留缩小拖影；与 child 同类型
                            // 同 key，松手切换时 element 复用、hover 态不闪回原色
                            //（老板 2026-12-09）
                            childWhenDragging: _card(a, dimmed: true),
                            child: _card(a),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
          // 卡片区上下沿磨砂玻璃渐隐（老板 2026-12-21）：与资产列表顶部渐隐同款，
          // 滚动时卡片在上下沿柔和淡出、不被直直切断。仅在内容超出可视高度（会滚动）
          // 时套用；放得下时不淡出，免得把完整显示的卡片也削掉一截。
          if (totalH + _fadePx * 2 <= constraints.maxHeight) return scrollView;
          return ShaderMask(
            shaderCallback: (bounds) {
              final fade = bounds.height > _fadePx * 2
                  ? _fadePx / bounds.height
                  : 0.5;
              return LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, fade, 1 - fade, 1.0],
              ).createShader(bounds);
            },
            blendMode: BlendMode.dstIn,
            child: scrollView,
          );
        },
      ),
    );
  }

  Widget _card(WalletAccount a, {bool dimmed = false}) {
    return _WalletCard(
      key: ValueKey(a.id),
      account: a,
      current: a.id == widget.currentId,
      onTap: () => widget.onSelect(a),
      // 全程食指光标：与其他可点卡片统一（老板 2026-12-08——拖拽握拳光标
      // 方向合理但不如单点手型统一）
      mouseCursor: SystemMouseCursors.click,
      dimmed: dimmed,
    );
  }
}

// 钱包弹层底部功能按钮的入口类型色（参考 einz「+」附件菜单：按类型分色、
// 同类同色——这里的区别是「这里能做什么」，不是「这条消息被选中」）。
// 添加钱包：图标深金（与钱包卡 walletCardActiveBorderColor 同色），圆底用 walletCardGradient 淡黄渐变
const Color _sheetActionAddWalletColor = BrandTokens.walletCardActiveBorderColor;
const Color _sheetActionRenameColor = Color(0xFF26A69A); // 改名：青
const Color _sheetActionAddCoinColor = Color(0xFF8E24AA); // 添加币种：紫
const Color _sheetActionBackupColor = Color(0xFF1E88E5); // 备份：蓝
const Color _sheetActionDeleteColor = Color(0xFFE53935); // 删除钱包：红

// 按钮基准宽 + 间距（老板 2026-12-23 定）：360 最小窗口下弹层内宽 328，
// 4×72 + 3×12 = 324 ≤ 328，保证 4 个按钮一行不换行；圆形图案直径 56 在 72 宽里
// 左右各留 8，标签两行 12 号字也放得下。窗口更窄时夹到可用宽。
const double _sheetActionCardWidth = 72;
const double _sheetActionSpacing = 12;

/// 切换弹层底部的功能按钮（老板 2026-12-23）：圆形淡底图标 + 圆外下方文字，
/// 用「圆＝动作 / 方＝对象」的形状差异区别于上方金色钱包方卡。图标按入口类型染色、
/// 圆铺同色 12% 淡底，按下整块缩到 0.94、松开弹回（110ms）；整块（圆+文字）可点。
class _SheetActionCard extends StatefulWidget {
  const _SheetActionCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
    this.circleDecoration,
  });

  /// 实际按钮宽（由外层 LayoutBuilder 按可用宽给出）：基准 72，窗口更窄时夹到可用宽。
  final double width;
  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;

  /// 圆形图标底自定义装饰（null = 同色 12% 淡底）。Add wallet 用钱包卡的淡黄渐变。
  final BoxDecoration? circleDecoration;

  @override
  State<_SheetActionCard> createState() => _SheetActionCardState();
}

class _SheetActionCardState extends State<_SheetActionCard> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return Listener(
      // 只做按压视觉反馈，不参与手势竞争（点按仍由内层 Clickable 处理）。
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Clickable(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: widget.width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 圆形图标：与上方钱包方卡形成明确的形状差异（老板 2026-12-23）
                Container(
                  width: 56,
                  height: 56,
                  decoration: widget.circleDecoration ??
                      BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                  child: Center(
                    child: Icon(widget.icon, size: 26, color: accent),
                  ),
                ),
                const SizedBox(height: 8),
                // 标签在圆外、定高 32：两行文案也不顶高按钮，所有按钮对齐。
                // 12 号字两行约 30px；单行则垂直居中在这一格里。
                SizedBox(
                  height: 32,
                  child: Center(
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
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

/// 静态「添加钱包」卡：与钱包方卡同尺寸/圆角，淡灰底 + 加号，占网格 slot 0。
/// 不进 _list、不参与拖拽排序（老板 2026-12-21）。
class _AddWalletCard extends StatelessWidget {
  const _AddWalletCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      color: Colors.black.withValues(alpha: 0.05),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        hoverColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkHoverOpacity,
        ),
        highlightColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkHighlightOpacity,
        ),
        splashColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkSplashOpacity,
        ),
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 28, color: Colors.black87),
              const SizedBox(height: 6),
              Text(
                AppLocalizations.of(context)!.assetPageMenuAddWallet,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 钱包方卡：锁形标识（每个钱包有自己唯一的钥匙）+ 名称；当前钱包
/// 用深琥珀金渐变 + 描边高亮。改名入口在设置弹层标题行，不在卡面上。
class _WalletCard extends StatelessWidget {
  const _WalletCard({
    super.key,
    required this.account,
    required this.current,
    required this.onTap,
    this.mouseCursor = SystemMouseCursors.click,
    this.dimmed = false,
  });

  final WalletAccount account;
  final bool current;
  final VoidCallback onTap;

  /// 桌面鼠标光标：常态五指抓手（grab）；拖拽进行中由 [_WalletGrid] 传
  /// grabbing，指针划过其他卡时也全程抓手（einz ab498380 同款）。
  final MouseCursor mouseCursor;

  /// 拖拽期间原位置的透明占位：只让内容透明，保留 Card + InkWell，
  /// 使 childWhenDragging 与 child 同类型同 key、松手时 element 复用、
  /// hover 态不闪回原色（老板 2026-12-09）。
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Card(
      margin: EdgeInsets.zero,
      // 渐变用 Ink 画在 Material 上，Card 自身保持透明；dimmed 时撤掉
      // Ink 装饰 + 下方 Opacity(0) 让整卡消失，只留缩小拖影（老板 2026-12-09）
      color: Colors.transparent,
      elevation: dimmed ? 0 : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        // 光标由外层传入：常态五指抓手、拖拽中 grabbing（老板 2026-12-08）
        mouseCursor: mouseCursor,
        // 悬停/点按：中性半透明灰蒙版（老板 2026-12-09：金黄太显眼，
        // 改回默认那种灰色蒙版）；色值/透明度走 BrandTokens 一处定义
        hoverColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkHoverOpacity,
        ),
        highlightColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkHighlightOpacity,
        ),
        splashColor: BrandTokens.inkScrimColor.withValues(
          alpha: BrandTokens.inkSplashOpacity,
        ),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Opacity(
          // 只让内容透明、保留 Card + InkWell，与 child 同类型同 key，
          // 松手切换时 element 复用、hover 态不丢（老板 2026-12-09）
          opacity: dimmed ? 0 : 1,
          child: Stack(
            children: [
              // 卡面渐变：奶金 → 柔金（选中更饱和），色值与高光统一在
              // BrandTokens 一处定义（老板 2026-12-09）
              // 必须用 Ink 而非 Container 画在 Material 上——InkWell 的
              // 悬停/点按墨水也画在 Material 上，不透明 Container 会把它
              // 整个盖住，导致渐变加上后灰色反馈看不见（Flutter 官方说明）
              Positioned.fill(
                child: Ink(
                  decoration: dimmed
                      ? null
                      : BoxDecoration(
                          gradient: current
                              ? BrandTokens.walletCardActiveGradient
                              : BrandTokens.walletCardGradient,
                          // 选中卡加深金描边勾出轮廓（老板 2026-12-09）
                          border: current
                              ? Border.all(
                                  color:
                                      BrandTokens.walletCardActiveBorderColor,
                                  width: 2,
                                )
                              : null,
                          borderRadius: BorderRadius.circular(14),
                        ),
                ),
              ),
              // 柔光高光：斜向白色渐变模拟金属/玻璃反光，峰值仅白 18%
              Positioned.fill(
                child: Ink(
                  decoration: dimmed
                      ? null
                      : const BoxDecoration(
                          gradient: BrandTokens.walletCardSheenGradient,
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Stack(
                  children: [
                    // 导入类型标识放左上角：TON 原生 → TON，私钥导入 →
                    // 一把钥匙，助记词 → 钥匙串（一把钥匙派生多把，2026-12-28）
                    Positioned(
                      left: 0,
                      top: 0,
                      child: Semantics(
                        image: true,
                        label: switch (account.credentialType) {
                          credentialTypeTonNative =>
                            l10n?.accountBadgeTonNative,
                          credentialTypePrivateKey =>
                            l10n?.accountBadgePrivateKey,
                          credentialTypeWatchOnly =>
                            l10n?.accountBadgeWatchOnly,
                          _ => l10n?.accountBadgeMnemonic,
                        },
                        child: _accountTypeBadge(
                          account,
                          size: 18,
                          color: current
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    // 居中主体：总额（主角）+ 名称
                    Positioned.fill(
                      child: LayoutBuilder(
                        builder: (context, boxConstraints) => Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // 资金总额（占位 '0.00'，接入各链余额求和，
                            // 老板 2026-12-08）
                            Text(
                              '0.00',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            // 钱包名称可换行（老板 2026-12-20）：名字越来越长，
                            // 先在卡内折行；只有整卡高度都放不下才省略号。
                            // 注意 Flutter 里 overflow:ellipsis 配 maxLines:null
                            // 会强制单行省略、根本不换行——必须按卡片剩余高度
                            // 算出 maxLines 才能既折行又兜底省略。
                            // 预算扣掉余额行 + 间距（约 26px），14px 字约 20px/行。
                            Text(
                              account.name,
                              maxLines: math.max(
                                1,
                                (math.max(0.0, boxConstraints.maxHeight - 26) /
                                        20)
                                    .floor(),
                              ),
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: current
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

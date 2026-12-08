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

import 'package:flutter/material.dart';

import '../app_lock_enforcer.dart';
import '../brand_logo.dart';
import '../data/app_lock.dart';
import '../data/local_database.dart';
import '../l10n/app_localizations.dart';
import '../theme/brand_tokens.dart';
import '../theme/type_tokens.dart';
import '../widgets/brand_gradient_background.dart';
import '../widgets/clickable.dart';
import '../widgets/lock_app_bar_button.dart';
import '../widgets/main_menu.dart';
import '../widgets/menu_scrim.dart';
import '../widgets/middle_ellipsis_text.dart';
import '../widgets/set_lock_dialog.dart';
import '../widgets/sheet_close_button.dart';
import 'coin_sheet.dart';
import 'btc_client.dart';
import 'jetton_client.dart';
import 'rpc_client.dart';
import 'ton_client.dart';
import 'wallet_coin_store.dart';
import 'wallet_settings_sheet.dart';
import 'wallet_core.dart';
import 'wallet_store.dart';
import 'wallet_wizard.dart';

class AssetPage extends StatefulWidget {
  const AssetPage({super.key, required this.initialAccountId});

  /// 启动门选定的账户（ cold 启动 = 上次用的账户；向导完成 = 新账户）。
  final String initialAccountId;

  @override
  State<AssetPage> createState() => _AssetPageState();
}

class _AssetPageState extends State<AssetPage> {
  Map<String, WalletAccount>? _accounts;
  String? _currentId;
  String _balance = '...';
  // Sepolia 测试网原生币余额（独立状态；失败显示 '--'）
  String _sepoliaBalance = '...';
  // BTC 余额（独立状态；legacy/bech32 地址余额相同，取 segwit 地址查；
  // 失败显示 '--'）
  String _btcBalance = '...';
  // Polygon 原生币余额（独立状态；失败显示 '--'）
  String _polygonBalance = '...';
  // Polygon Amoy 测试网余额（独立状态；失败显示 '--'）
  String _polygonAmoyBalance = '...';
  // TON 主网/测试网余额（独立状态；失败显示 '--'）
  String _tonBalance = '...';
  String _tonTestnetBalance = '...';
  // 主菜单展开时给原页面盖蒙版（菜单是上层 route，不受影响）。
  bool _menuOpen = false;
  // —— 自动锁屏 ——计时/后台重锁已上收根部 AppLockEnforcer（2026-12-07 方案 A）：
  // 停在任何弹窗/向导/弹层上也照锁。本页只回报 PIN 状态与自选时长；
  // 顶栏锁按钮由共享 LockAppBarButton 自查自治。
  // —— 币种列表（全局共享：默认币种 + 用户添加的合约代币）——
  List<WalletCoin> _coins = WalletCoinStore.builtinCoins;
  // 代币余额：key 用 coin.key（chain:合约），同地址跨链不串味
  final Map<String, String> _tokenBalances = {};
  // 卡片地址行缓存：key = `账户id|链`。地址只跟账户助记词和链有关，与合约、
  // 余额、网络无关；SLIP-0010 Ed25519 派生不便宜，build 路径只派生一次
  // （与 TON 弹层的 late final 缓存同理，老板 2026-12-07）。
  final Map<String, String> _addressCache = {};
  String? _error;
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
    _currentId = widget.initialAccountId;
    _load();
    _loadLockStatus();
    _loadCoins();
  }

  /// 读全局币种列表（默认币种 + 用户添加的代币），并刷新代币余额。
  Future<void> _loadCoins() async {
    final coins = await WalletCoinStore.loadCoins();
    if (!mounted) return;
    setState(() => _coins = coins);
    await _refreshTokenBalances();
  }

  /// 逐个拉取代币余额（EVM ERC-20 + TON jetton）；单个失败不打断其余卡片。
  Future<void> _refreshTokenBalances() async {
    final account = _current;
    if (account == null) return;
    final evmAddress = deriveEthereumAddress(account.mnemonic, index: 0);
    final ton = deriveTonAddress(account.mnemonic, index: 0);
    for (final coin in _coins.where((c) => c.contractAddress != null)) {
      try {
        late final BigInt raw;
        if (coin.chain == 'ton' || coin.chain == 'ton-testnet') {
          final testnet = coin.chain == 'ton-testnet';
          raw = await (testnet ? _jettonTestnet : _jettonMainnet).fetchBalance(
            coin.contractAddress!,
            testnet ? ton.v5.testnetRawAddress : ton.v5.rawAddress,
          );
        } else {
          final client = rpcClientForChain(coin.chain);
          try {
            raw = await client.getTokenBalance(
                coin.contractAddress!, evmAddress);
          } finally {
            client.dispose();
          }
        }
        if (!mounted) return;
        setState(() => _tokenBalances[coin.key] =
            formatTokenAmount(raw, coin.decimals));
      } catch (_) {
        // 单个代币余额失败（网络/合约异常）不打断其余卡片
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
    // 代币优先：链上原生币余额不能当成该链合约代币的余额（老板 2026-12-08）
    if (coin.contractAddress != null) return _tokenBalances[coin.key];
    if (coin.chain == 'sepolia') return _sepoliaBalance;
    if (coin.chain == 'bitcoin') return _btcBalance;
    if (coin.chain == 'polygon') return _polygonBalance;
    if (coin.chain == 'polygon-amoy') return _polygonAmoyBalance;
    if (coin.chain == 'ton') return _tonBalance;
    if (coin.chain == 'ton-testnet') return _tonTestnetBalance;
    return _balance; // 原生 ETH
  }

  /// 币种卡片的地址行文本（最通用的一种写法，见 deriveDisplayAddress）。
  /// 未上线的链返回 null——卡片不显示地址行。
  String? _coinAddress(WalletCoin coin) {
    final account = _current;
    if (account == null) return null;
    final cacheKey = '${account.id}|${coin.chain}';
    final cached = _addressCache[cacheKey];
    if (cached != null) return cached;
    final address = deriveDisplayAddress(coin.chain, account.mnemonic);
    if (address != null) _addressCache[cacheKey] = address;
    return address;
  }

  /// 账户的隐藏币种 key 集合（随账户持久化在 Keychain）。
  Set<String> get _hidden => _current?.hiddenCoins.toSet() ?? {};

  /// 长按锁屏徽标 → 锁屏码设置弹窗（einz 同款）；关闭后刷新 PIN/时长显示。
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
    _rpc?.dispose();
    _jettonMainnet.dispose();
    _jettonTestnet.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final accounts = await WalletStore.loadAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _currentId ??= accounts.keys.firstOrNull;
    });
    await _refreshBalance();
  }

  Future<void> _refreshBalance() async {
    final account = _current;
    if (account == null) return;
    setState(() => _error = null);
    try {
      _rpc ??= EthRpcClient();
      final address = deriveEthereumAddress(account.mnemonic, index: 0);
      final wei = await _rpc!.getBalance(address);
      if (!mounted) return;
      setState(() => _balance = wei.getInWei.toEtherString());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '余额获取失败';
        _balance = '--';
      });
    }
    // Sepolia 余额独立拉取（公共 RPC 限流严，失败不阻断主流程）
    await _refreshSepoliaBalance(account);
    // BTC 余额独立拉取（blockstream/mempool 公共 API；失败不阻断主流程）
    await _refreshBtcBalance(account);
    // Polygon 余额独立拉取（失败不阻断主流程）
    await _refreshPolygonBalance(account);
    // Polygon Amoy 测试网余额独立拉取（失败不阻断主流程）
    await _refreshPolygonAmoyBalance(account);
    // TON 主网/测试网余额独立拉取（toncenter 免 key；失败不阻断主流程）
    await _refreshTonBalances(account);
  }

  /// TON 主网 + 测试网余额（SLIP-0010 派生地址，toncenter v2 查 balance）。
  Future<void> _refreshTonBalances(WalletAccount account) async {
    try {
      final ton = deriveTonAddress(account.mnemonic, index: 0);
      final mainNanoton =
          await fetchTonBalanceNanoton(ton.v5.mainnetAddress);
      if (mounted) setState(() => _tonBalance = nanotonToTonString(mainNanoton));
      // 测试网独立 try：主网成功但测试网失败不应连带把主网也显示 '--'
      try {
        final testNanoton = await fetchTonBalanceNanoton(
            ton.v5.testnetAddress, testnet: true);
        if (mounted) {
          setState(() => _tonTestnetBalance = nanotonToTonString(testNanoton));
        }
      } catch (_) {
        if (mounted) setState(() => _tonTestnetBalance = '--');
      }
    } catch (_) {
      if (mounted) setState(() => _tonBalance = '--');
    }
  }

  /// Polygon Amoy 测试网余额（EVM 同 ETH 派生，RPC 走 amoy 端点）。
  Future<void> _refreshPolygonAmoyBalance(WalletAccount account) async {
    try {
      final address = deriveEthereumAddress(account.mnemonic, index: 0);
      final client = rpcClientForChain('polygon-amoy');
      final wei = await client.getBalance(address);
      client.dispose();
      if (!mounted) return;
      setState(() => _polygonAmoyBalance = wei.getInWei.toEtherString());
    } catch (_) {
      if (mounted) setState(() => _polygonAmoyBalance = '--');
    }
  }

  /// Polygon 原生币余额（POL，EVM 同 ETH 派生路径，RPC 走 polygon 端点）。
  Future<void> _refreshPolygonBalance(WalletAccount account) async {
    try {
      final address = deriveEthereumAddress(account.mnemonic, index: 0);
      final client = rpcClientForChain('polygon');
      final wei = await client.getBalance(address);
      client.dispose();
      if (!mounted) return;
      setState(() => _polygonBalance = wei.getInWei.toEtherString());
    } catch (_) {
      if (mounted) setState(() => _polygonBalance = '--');
    }
  }

  /// BTC 余额（segwit 地址查——legacy 与 bech32 同一钱包余额相同）。
  Future<void> _refreshBtcBalance(WalletAccount account) async {
    try {
      final btc = deriveBtcAddress(account.mnemonic, index: 0);
      final sats = await fetchBtcBalanceSats(btc.segwitAddress);
      if (!mounted) return;
      setState(() => _btcBalance = satoshiToBtcString(sats));
    } catch (_) {
      if (mounted) setState(() => _btcBalance = '--');
    }
  }

  /// Sepolia 测试网原生币余额（独立于主网 _balance）。
  Future<void> _refreshSepoliaBalance(WalletAccount account) async {
    try {
      final address = deriveEthereumAddress(account.mnemonic, index: 0);
      final client = rpcClientForChain('sepolia');
      final wei = await client.getBalance(address);
      client.dispose();
      if (!mounted) return;
      setState(() => _sepoliaBalance = wei.getInWei.toEtherString());
    } catch (_) {
      // 测试网余额失败不影响主网（卡片显示 '--' 即可）
      if (mounted) setState(() => _sepoliaBalance = '--');
    }
  }

  /// 改名（账户列表弹层点编辑 → 关弹层 → 弹改名框 → 保存）。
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.assetPageSave)),
        ],
      ),
    );
    final newName = controller.text.trim();
    controller.dispose();
    if (ok != true || newName.isEmpty || newName == account.name) return;
    await WalletStore.saveAccount(WalletAccount(
      id: account.id,
      name: newName,
      mnemonic: account.mnemonic,
      nextIndex: account.nextIndex,
      passphrase: account.passphrase,
      hiddenCoins: account.hiddenCoins,
      order: account.order,
      createdAt: account.createdAt,
    ));
    await _load();
  }

  /// 账户排序：order 升序；order 全 0（老数据未排序过）按创建时间兜底。
  List<WalletAccount> _sortedAccounts(Map<String, WalletAccount> accounts) {
    final list = accounts.values.toList();
    if (list.any((a) => a.order > 0)) {
      list.sort((a, b) => a.order.compareTo(b.order));
    } else {
      list.sort((a, b) => (a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
    }
    return list;
  }

  /// 账户切换/添加弹层（einz space_switcher 同款布局：账户卡片列表，
  /// 左侧账户名 + 右侧创建日期 yyyy-mm-dd；当前账户用主色高亮；
  /// 账户名旁编辑图标 → 行内改名；底部「＋ 添加账户」通往向导）。
  ///
  /// 弹层是独立 route，页面 setState 不会重建它——改名后用 **StatefulBuilder
  /// 的局部 setState** 刷新弹层内的卡片（并同步页面数据）。
  Future<void> _showAccountSwitcher() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final accounts = _accounts ?? const <String, WalletAccount>{};
          return SafeArea(
            child: Padding(
              // 顶边 0：标题自己的 Padding 负责上 14 留白（同 einz space_switcher）
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                // 弹层撑满可用高度：矮屏时标题/添加按钮钉在两端，列表内部滚动
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 标题居中、上 14 下 10；右上角关闭圆钮与标题行对齐
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none, // 关闭钮上移 10px 后不被 Stack 裁掉
                      children: [
                        Center(
                          child: Text(AppLocalizations.of(context)!.assetPageMyAccounts,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 16)),
                        ),
                        Positioned(
                          right: -10,
                          top: -10,
                          child: const SheetCloseButton(),
                        ),
                      ],
                    ),
                  ),
                  // 标题下的安全说明（einz 许多弹层同款节奏；老板 2026-12-06：居中）
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(
                      AppLocalizations.of(context)!.assetPageAccountsMnemonicHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline),
                    ),
                  ),
                  // 卡片列表（限高滚动：矮窗时标题/添加按钮固定，列表内部滚；
                  // 支持拖拽调整顺序，松手即持久化 order）
                  Flexible(
                    child: ReorderableListView(
                      shrinkWrap: true,
                      // 仅拖拽把手可拖（卡片点击/编辑不受干扰）
                      buildDefaultDragHandles: false,
                      // 拖拽浮起时只抬卡片本体，不抬卡片下方 10px 的透明间距
                      //（否则那条间距露出弹层白底，看着像一张白边跟着浮起）
                      //（老板 2026-12-07）
                      proxyDecorator: (child, index, animation) {
                        if (child is! ReorderableDragStartListener ||
                            child.child is! _AccountCard) {
                          return child;
                        }
                        final card = child.child as _AccountCard;
                        final handle = card.dragHandle;
                        return Material(
                          type: MaterialType.transparency,
                          child: _AccountCard(
                            account: card.account,
                            current: card.current,
                            onTap: () {},
                            onEdit: () {},
                            margin: EdgeInsets.zero,
                            dragHandle: handle is ReorderableDragStartListener
                                ? handle.child
                                : handle,
                          ),
                        );
                      },
                      children: [
                        for (final a in _sortedAccounts(accounts))
                        // 整卡点住即拖（与把手一致，无需长按）；
                        // 最左侧把手上同样按住即拖。两者共用同一 index。
                        ReorderableDragStartListener(
                            key: ValueKey(a.id),
                            index: _sortedAccounts(accounts).indexOf(a),
                            child: _AccountCard(
                              account: a,
                              current: a.id == _currentId,
                              // 拖拽把手：上下箭头图标，按住即拖（不用等长按）
                              dragHandle: ReorderableDragStartListener(
                                index: _sortedAccounts(accounts).indexOf(a),
                                // 选中账户是实心蓝底：把手改白色（与白字同款），
                                // 否则 outline 灰在蓝上看不清（老板 2026-12-06）
                                child: Icon(Icons.drag_indicator,
                                    size: 20,
                                    color: a.id == _currentId
                                        ? Colors.white
                                        : Theme.of(context).colorScheme.outline),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                if (a.id != _currentId) {
                                  setState(() => _currentId = a.id);
                                  _refreshBalance();
                                }
                              },
                              onEdit: () async {
                                // 先关弹层再弹改名框（einz 同款"弹层不叠弹窗"）
                                Navigator.pop(context);
                                await _renameAccount(a);
                              },
                            ),
                          ),
                      ],
                      onReorderItem: (oldIndex, newIndex) async {
                        // 拖拽即持久化：按新顺序重排并写回 order（0,1,2…）
                        //（onReorderItem 已修正 newIndex，无需自行 -1）
                        final list = _sortedAccounts(accounts);
                        final moved = list.removeAt(oldIndex);
                        list.insert(newIndex, moved);
                        setSheetState(() {});
                        await WalletStore.saveAll([
                          for (var i = 0; i < list.length; i++)
                            WalletAccount(
                              id: list[i].id,
                              name: list[i].name,
                              mnemonic: list[i].mnemonic,
                              nextIndex: list[i].nextIndex,
                              passphrase: list[i].passphrase,
                              hiddenCoins: list[i].hiddenCoins,
                              order: i,
                              createdAt: list[i].createdAt,
                            ),
                        ]);
                        if (mounted) await _load();
                      },
                    ),
                  ),
                  // 底部「＋ 添加账户」通往向导（einz space_switcher 同款位置，
                  // 固定在弹层底部不随列表滚动）
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _openWizard();
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('添加账户'),
                    ),
                  ),
                ],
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
        builder: (_) => WalletWizard(db: LocalDatabase.shared, onDone: (id) {
          setState(() => _currentId = id);
          _load();
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = _current;
    // 账户还在加载：整页保持与启动首屏一致（金蓝渐变 + 居中旋转 Logo），
    // 顶栏和内容等加载完一起出现
    if (_accounts == null) {
      return Container(
        decoration: BrandGradientBackground.decoration,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SpinningBrandLogo(size: 96),
              const SizedBox(height: 16),
              Text(
                AppLocalizations.of(context)!.loadingAccounts,
                // 本页无 Scaffold/Material 祖先，须显式去掉 MaterialApp
                // 兜底样式的黄色双下划线（einz 转写文案同款问题）
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      );
    }
    // 品牌渐变背景（wizard 同款）+ 菜单蒙版：菜单弹出时连 AppBar 一起变暗
    //（einz 1e09358b 同款）
    return BrandGradientBackground(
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
                  child: BrandLogo(size: 28),
                ),
              ),
            ),
            // 固定标题 DAWN Wallet + 下拉箭头 → 账户切换/添加弹层
            //（账户名已移到下方 Settings 行左侧，老板 2026-12-07）
            Flexible(
              child: Clickable(
                onTap: _showAccountSwitcher,
                behavior: HitTestBehavior.opaque,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'DAWN Wallet',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.expand_more, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          // 锁屏入口（与向导页共用组件；仅已设 PIN 时出现）
          LockAppBarButton(onConfigure: _showSetLockDialog),
          // 主菜单（einz 同款：☰ → PIN/语言/关于/退出；资产页传 showPin 显示 PIN 行）
          WalletMainMenuButton(
            showPin: true,
            onOpened: () => setState(() => _menuOpen = true),
            onCanceled: () => setState(() => _menuOpen = false),
          ),
        ],
      ),
      body: account == null
          ? Center(
              child: Text(AppLocalizations.of(context)!.assetPageNoAccounts))
          : Column(
              children: [
                // Settings 行固定在顶部：币种列表滚动时不跟着顶上去（老板 2026-12-07）
                Padding(
                  // 左右 8px 与标题栏 Logo/主菜单的边距对齐（老板 2026-12-07）
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Row(
                    children: [
                      // 左侧：当前账户名 + 设置图标（占位，暂不挂操作，老板 2026-12-07）
                      Clickable(
                        onTap: () {},
                        behavior: HitTestBehavior.opaque,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 180),
                                child: Text(
                                  account.name,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF1E2A44)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.settings_outlined,
                                  size: 18, color: Color(0xFF1E2A44)),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () async {
                          await showWalletSettingsSheet(context,
                              account: account,
                              onCoinAdded: () {
                                if (mounted) {
                                  _loadCoins();
                                  _refreshBalance();
                                  _refreshTokenBalances();
                                }
                              });
                          if (mounted) _loadCoins();
                        },
                        icon: const Icon(Icons.tune, size: 18),
                        label: Text(AppLocalizations.of(context)!.assetPageSettings),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshBalance,
                    // 顶部渐隐：滚动内容在 Settings 栏下方柔和淡出，避免硬切
                    child: ShaderMask(
                      shaderCallback: (bounds) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [Colors.transparent, Colors.white],
                      ).createShader(Rect.fromLTWH(0, 0, bounds.width, 12)),
                      blendMode: BlendMode.dstIn,
                      child: ListView(
                        // 顶部留白与渐隐区等高：静止时首卡完整清晰，滚动后才淡出；
                        // 左右 8px 与标题栏对齐
                        padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
                        children: [
                          // 币种卡片列表（老板 2026-12-05）：每个币种一张卡，左币种名 /
                          // 右余额；点击弹出币种弹层（收款/转账）。隐藏的币种不显示。
                          for (final coin in _coins)
                            if (!_hidden.contains(coin.key))
                              _CoinCard(
                                symbol: coin.symbol,
                                // 首行小字：@ 链名（老板 2026-12-08：链名并入
                                // 首行，原第二行副标题删除）
                                name: '@ ${chainDisplayName(coin.chain)}',
                                balance: _coinBalanceText(coin),
                                address: _coinAddress(coin),
                                testnet: coin.isTestnet,
                                customToken: coin.custom,
                                contractToken: coin.contractAddress != null,
                                iconAsset: coin.iconAsset,
                                onTap: () async {
                                  // ethereum（含 sepolia 测试链）、bitcoin、polygon、
                                  // ton（主网）已上线；ton-testnet 走 isTestnet 放行；
                                  // 其余链占位提示
                                  if (coin.chain != 'ethereum' &&
                                      !coin.isTestnet &&
                                      coin.chain != 'bitcoin' &&
                                      coin.chain != 'polygon' &&
                                      coin.chain != 'ton') {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(AppLocalizations.of(context)!
                                              .assetPageMoreChainsSoon)),
                                    );
                                    return;
                                  }
                                  await showCoinSheet(context, account: account, coin: coin);
                                  if (mounted) {
                                    await _refreshBalance();
                                    await _refreshTokenBalances();
                                  }
                                },
                              ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Center(
                                  child: Text(_error!,
                                      style: const TextStyle(color: Colors.red))),
                            ),
                        ],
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

/// 币种卡片：左侧币种图标/名称，右侧余额（老板 2026-12-05 的银行 app 式布局）。
/// 未上线币种 balance 传 null——点击提示"即将支持"。
class _CoinCard extends StatelessWidget {
  const _CoinCard({
    required this.symbol,
    required this.name,
    required this.onTap,
    this.balance,
    this.address,
    this.testnet = false,
    this.customToken = false,
    this.contractToken = false,
    this.iconAsset,
  });

  /// 合约代币（自添或预置如 USDT）：名称旁挂青色「合约」徽标。
  final bool contractToken;

  final String symbol;
  final String name;

  /// 余额展示文本；null = 未上线币种（右端显示"即将支持"）。
  final String? balance;

  /// 收款地址（每链取一种最通用写法，见 deriveDisplayAddress）；
  /// null = 未上线的链或暂无账户——不渲染地址行。
  final String? address;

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
    // 配色（老板 2026-12-08 二版）：用户自添黑底白字（优先于测试网）；
    // 测试网灰底黑字；预置主网币走主题默认白卡深色字。
    final darkCard = customToken;
    final primaryText = darkCard ? Colors.white : colors.onSurface;
    final secondaryText = darkCard ? Colors.white70 : colors.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      // 底色优先级：自添代币黑底（含测试网自添）> 测试网灰底 >
      // 预置主网币 null（主题白卡）。
      color: darkCard
          ? const Color(0xFF1B1B1F)
          : (testnet ? const Color(0xFFD6DBE6) : null),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: darkCard
              ? Colors.white24
              : colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        // 黑底自添卡 hover 改白色蒙版（金色叠深黑会发浑）；浅底卡用金色系。
        hoverColor: darkCard
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFFFC84A).withValues(alpha: 0.30),
        highlightColor: darkCard
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFFFC84A).withValues(alpha: 0.55),
        splashColor: darkCard
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFFFB930).withValues(alpha: 0.45),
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
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        iconAsset!,
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            _coinLetterAvatar(colors, darkCard),
                      ),
                    )
                  else
                    _coinLetterAvatar(colors, darkCard),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(symbol,
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: primaryText)),
                            // @ 链名小字（老板 2026-12-08：链名并入首行，
                            // 原第二行副标题删除）；@ 后链名用第二行原小字样式
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12, color: secondaryText)),
                            ),
                            // 测试链徽标（琥珀底小圆角）：防测试币与真钱混淆
                            if (testnet) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFB930)
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  AppLocalizations.of(context)!
                                      .assetPageTestnetBadge,
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      // 黑底用浅琥珀字；灰底浅琥珀看不清，
                                      // 改深琥珀字（老板 2026-12-08）
                                      color: darkCard
                                          ? const Color(0xFFFFD98A)
                                          : const Color(0xFF8A5A00)),
                                ),
                              ),
                            ],
                            // 合约代币徽标（品牌青系小圆角，与测试网琥珀区分）：
                            // 标识"这是合约代币"（自添+预置如 USDT，老板
                            // 2026-12-08）；黑底卡配浅青字保持可读
                            if (contractToken) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: colors.tertiary.withValues(
                                      alpha: darkCard ? 0.16 : 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  AppLocalizations.of(context)!
                                      .assetPageContractBadge,
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: darkCard
                                          ? const Color(0xFF7ED4DE)
                                          : colors.onTertiaryContainer),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  // 右侧：资金余额；未上线币种显示"即将支持"
                  if (balance != null)
                    Text(balance!,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: primaryText))
                  else
                    Text(AppLocalizations.of(context)!.assetPageMoreChainsSoon,
                        style: TextStyle(
                            fontSize: 12, color: secondaryText)),
                ],
              ),
              // 地址行（老板 2026-12-07）：每张卡挂一条最通用的收款地址，
              // 占满卡片宽度、单行省略；长地址（ETH 42 / TON raw 66 字符）
              // 在窄屏上会截断，需要完整地址时点卡片进弹层。
              if (address != null) ...[
                const SizedBox(height: 8),
                MiddleEllipsisText(
                  address!,
                  style: TextStyle(
                      fontFamily: monospaceFontFamily,
                      fontSize: 12,
                      color: secondaryText),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 无官方图标的币种（用户自添代币）回退：币种名首字母圆形头像。
  Widget _coinLetterAvatar(ColorScheme colors, bool darkCard) => CircleAvatar(
        radius: 20,
        backgroundColor: darkCard
            ? Colors.white.withValues(alpha: 0.18)
            : colors.primaryContainer,
        child: Text(
          symbol.substring(0, 1),
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: darkCard ? Colors.white : colors.onPrimaryContainer),
        ),
      );
}

/// 账户卡片（einz space_switcher 的 _SpaceCard 钱包版）：
/// 左侧账户名（旁有编辑图标）+ 右侧创建日期；当前账户主色高亮。
class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.current,
    required this.onTap,
    required this.onEdit,
    this.dragHandle,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  final WalletAccount account;
  final bool current;
  final VoidCallback onTap;

  /// 编辑按钮回调（页面关弹层 → 弹改名框，einz 同款"弹层不叠弹窗"）。
  final VoidCallback onEdit;

  /// 拖拽把手（账户列表排序用）：非 null 时渲染在卡片最左侧。
  /// 把手自带 ReorderableDragStartListener（仅把手可发起拖拽，卡片点击不受干扰）。
  final Widget? dragHandle;

  /// 卡片外间距；拖拽浮起的副本会传 EdgeInsets.zero，避免白边跟着浮起。
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    // 选中态配色（老板 2026-12-06）：实心电光蓝底 + 白字白图标——与选项弹层
    // 选中行同款（品牌电光蓝同源常量，透明/浅色底不显眼已否决）。
    final scheme = Theme.of(context).colorScheme;
    final selected = current ? BrandTokens.activeColor : null;
    return Card(
      margin: margin,
      color: selected,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: selected == null
            ? BorderSide.none
            : BorderSide.none, // 实心底已足够醒目，不再加描边
      ),
      child: InkWell(
        // 整卡单击切换账户是主操作：保持食指光标（抓手只给不可单击的
        // 币种设置行，老板 2026-12-07）
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              // 最左侧：拖拽把手（上下箭头，提示可拖拽排序；按住即拖）
              if (dragHandle != null) ...[
                dragHandle!,
                const SizedBox(width: 8),
              ],
              // 左侧：账户图标 + 名称（旁有编辑图标）
              Icon(Icons.account_balance_wallet_outlined,
                  size: 22,
                  color: current
                      ? Colors.white
                      : scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        account.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight:
                              current ? FontWeight.w700 : FontWeight.w500,
                          color: current ? Colors.white : scheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // 编辑图标仅当前账户显示（改名入口只在正在使用的账户上）
                    if (current) ...[
                      const SizedBox(width: 6),
                      Clickable(
                        behavior: HitTestBehavior.opaque,
                        onTap: onEdit,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.edit_outlined,
                              size: 15, color: Colors.white),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // 右侧：创建日期 yyyy-mm-dd
              Text(
                _createdAtText(context),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: current
                          ? Colors.white.withValues(alpha: 0.87)
                          : scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _createdAtText(BuildContext context) {
    final d = account.createdAt;
    if (d == null) return '—'; // 老条目（无创建时间记录）
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }


}

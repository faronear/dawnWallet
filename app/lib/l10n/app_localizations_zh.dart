// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get cancel => '取消';

  @override
  String get ok => '确定';

  @override
  String get send => '发送';

  @override
  String get confirm => '确认';

  @override
  String get delete => '删除';

  @override
  String get settings => '设置';

  @override
  String get close => '关闭';

  @override
  String get more => '更多';

  @override
  String get refresh => '刷新';

  @override
  String get refreshBalances => '刷新余额';

  @override
  String get back => '返回';

  @override
  String get revealPassword => '显示密码';

  @override
  String get hidePassword => '隐藏密码';

  @override
  String get setPinDialogSetPin => '启用';

  @override
  String get setPinDialogPinTooShort => 'PIN 至少 6 位数字';

  @override
  String get setPinDialogPinDigitsOnly => 'PIN 只能是数字';

  @override
  String get setPinDialogOldWrong => '当前锁屏码错误';

  @override
  String get verifyPinRequired => '请输入锁屏码以验证';

  @override
  String get verifyPinWrong => '锁屏码错误';

  @override
  String setPinDialogSetupFailed(String error) {
    return '设置失败: $error';
  }

  @override
  String get chatPageSetLockHintNoPin => '每次离开一定时间就自动锁屏';

  @override
  String get chatPageSetLockHintHasPin => '更改或停用当前锁屏码';

  @override
  String get chatPageSetLockNewPinLabel => '设置新锁屏码（可选）';

  @override
  String get chatPageSetLockNewPinLabelNoPin => '锁屏码（至少 6 位数字）';

  @override
  String get chatPageSetLockSubmitChange => '更改';

  @override
  String get chatPageSetLockDurationLabel => '自动锁屏每当离开';

  @override
  String get chatPageSetLockOffLabel => '停用';

  @override
  String get chatPageSetLockOffExplain => '清除锁屏码，停用自动锁屏';

  @override
  String lockDurationSecs(int n) {
    return '$n 秒';
  }

  @override
  String lockDurationMin(int n) {
    return '$n 分钟';
  }

  @override
  String get chatPageSetLockOldLabel => '验证当前锁屏码';

  @override
  String get chatPageSetLockOldRequired => '请先输入当前锁屏码';

  @override
  String get chatPageSetLockSameAsOld => '新锁屏码不能与当前锁屏码相同';

  @override
  String get chatPageSetLockPinRequired => '请输入新 PIN';

  @override
  String get chatPageSetLockNothingChanged => '你没有修改锁屏码设置';

  @override
  String chatPageSetLockDone(String duration) {
    return '锁屏码已设置，每次离开 $duration 后自动锁屏。';
  }

  @override
  String get chatPageSetLockCleared => '已清除锁屏码，其他人拿到这台设备就能进入秘境。';

  @override
  String get chatPageLockClearConfirm => '清除';

  @override
  String get chatPageMenuExit => '退出';

  @override
  String get chatPageEdit => '编辑';

  @override
  String get chatPageExitTitle => '退出钱包？';

  @override
  String get chatPageExitMessage => '即将关闭本应用。';

  @override
  String get chatPagePassphraseRevealTip => '查看明文（3 秒后自动变回暗码）';

  @override
  String get chatPageMenuLocaleLabel => '界面语言';

  @override
  String get chatPagePinLabel => '锁屏码';

  @override
  String get chatPageBurnHeading => '阅后即焚';

  @override
  String get chatPageBurnNote => '倒计时自动删除已阅读的新消息';

  @override
  String get burnOptionOff => '不再自动焚毁';

  @override
  String get burnSubmit => '启用';

  @override
  String burnPreviewDelay(String duration) {
    return '$duration';
  }

  @override
  String burnUnitDays(int count) {
    return '$count 天';
  }

  @override
  String burnUnitHours(int count) {
    return '$count 小时';
  }

  @override
  String burnUnitMinutes(int count) {
    return '$count 分钟';
  }

  @override
  String burnUnitSeconds(int count) {
    return '$count 秒';
  }

  @override
  String get burnAxisOffLabel => '关闭';

  @override
  String get appPageTitle => 'DAWN Wallet';

  @override
  String get lockPagePinPrompt => '输入锁屏码';

  @override
  String lockPageLockedSeconds(int seconds) {
    return '已锁定 $seconds 秒';
  }

  @override
  String get lockPageNoPinSet => '尚未设置锁屏码';

  @override
  String get lockPageUnlock => '解锁';

  @override
  String get lockPageWrongPin => '锁屏码错误';

  @override
  String lockPageTooManyAttempts(int seconds) {
    return '尝试次数过多，请 $seconds 秒后再试';
  }

  @override
  String lockPageUnlockFailed(String error) {
    return '解锁失败: $error';
  }

  @override
  String get lockPageForgotPinHint => '真的忘了锁屏码？您可以卸载重装，然后通过邀请码和共享口令重新加入您的秘境。';

  @override
  String get assetPageMenuAbout => '关于';

  @override
  String get aboutPageTitle => '关于 DAWN Wallet';

  @override
  String get aboutTagline => '多钱包、多链、多币种，一手掌握自己的数字资产。';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutDownloadLabel => '下载地址';

  @override
  String get resetEntrancePinLabel => '锁屏码';

  @override
  String get assetPageRenameTitle => '修改钱包名称';

  @override
  String get assetPageMyAccounts => '我的钱包';

  @override
  String get assetPageAccountsMnemonicHint => '点击切换钱包，长按拖拽排序';

  @override
  String get assetPageNoAccounts => '没有钱包';

  @override
  String get assetPageMoreChainsSoon => '即将支持';

  @override
  String get assetPageTestnetBadge => '测试';

  @override
  String get coinSheetFaucetTitle => '申领测试币';

  @override
  String get coinSheetFaucetButton => '申领测试币';

  @override
  String get coinSheetFaucetProgressChallenge => '正在获取挑战';

  @override
  String get coinSheetFaucetProgressPow => '正在解算 PoW';

  @override
  String get coinSheetFaucetProgressPowSlow => '正在解算 PoW（约需数十秒）';

  @override
  String get coinSheetFaucetProgressClaim => '正在提交领水申请';

  @override
  String get coinSheetFaucetProgressCopyAddress => '正在复制收款地址';

  @override
  String get coinSheetFaucetProgressOpenLink => '正在打开水龙头网页';

  @override
  String get coinSheetFaucetQueued => '已提交申请，到账以余额刷新为准';

  @override
  String get coinSheetFaucetCopied => '收款地址已复制，请粘贴到水龙头页面';

  @override
  String get assetPageContractBadge => '合约';

  @override
  String get assetPageHiddenCoinHint => '该币种已隐藏';

  @override
  String assetPageCoinShown(Object coin) {
    return '$coin 已显示';
  }

  @override
  String assetPageCoinHidden(Object coin) {
    return '$coin 已隐藏';
  }

  @override
  String get wizardWelcomeTitle => 'DAWN 向导';

  @override
  String get wizardWelcomeHint => '多钱包、多链、多币种资产，一手掌握自己的数字资产。';

  @override
  String get wizardBackupTitle => '新建助记词';

  @override
  String get wizardBackupHint => '安全并机密保管这些词！绝不要丢失或泄漏！';

  @override
  String get wizardBackupAck => '我已安全并机密保管这些词';

  @override
  String get wizardConfirmTitle => '确认助记词';

  @override
  String get wizardConfirmHint => '输入上一页创建的助记词';

  @override
  String get wizardImportTitle => '导入已有钱包';

  @override
  String get wizardNameTitle => '命名你的钱包';

  @override
  String get wizardCreateCardTitle => '创建全新钱包';

  @override
  String get wizardCreateCardSubtitle => '生成专属助记词';

  @override
  String get wizardImportCardTitle => '导入已有钱包';

  @override
  String get wizardImportCardSubtitle => '用助记词恢复账户';

  @override
  String get wizardWatchCardTitle => '观察地址';

  @override
  String get wizardWatchCardSubtitle => '只跟踪余额与历史，不能交易';

  @override
  String get wizardWatchTitle => '添加观察地址';

  @override
  String get wizardWatchAddressLabel => '公开地址';

  @override
  String get wizardWatchHint => '支持 EVM（0x）、BTC、TON 地址；只查询余额与历史，无需助记词或私钥';

  @override
  String get wizardInvalidWatchAddress =>
      '无法识别该地址，请检查是否为有效的 EVM / BTC / TON 地址';

  @override
  String get wizardDuplicateWatchAddress => '该地址已在观察列表中';

  @override
  String get wizardBack => '上一步';

  @override
  String get wizardNext => '下一步';

  @override
  String get wizardDone => '完成';

  @override
  String get wizardMnemonicLabel => '助记词或私钥';

  @override
  String get wizardConfirmMnemonicLabel => '输入上一页的助记词';

  @override
  String get wizardConfirmMnemonicHint => '输入上一页创建的词，按照原始词序，用空格或换行分隔';

  @override
  String get wizardImportHint => '输入你的 12 或 24 词的助记词，或者 hex 字符串、或压缩型的 WIF 私钥';

  @override
  String get wizardAccountNameLabel => '钱包名';

  @override
  String get wizardDefaultAccountName => '我的钱包';

  @override
  String get wizardInvalidMnemonic =>
      '无效的助记词。有效的助记词是 12 或 24 词，空格或换行间隔，并且必须符合原始词序。请检查拼写和顺序。';

  @override
  String get wizardDuplicateMnemonic => '该助记词对应的钱包已存在，请返回在钱包列表中切换';

  @override
  String get wizardMnemonicMismatch => '与生成的助记词不一致，请重新核对';

  @override
  String get wizardMnemonicFormatTitle => '选择钱包类型';

  @override
  String get wizardMnemonicFormatHint =>
      '您输入的助记词既可以导出 TON 原生，也可以导出 BIP39 多链钱包。它们的地址和资产完全不同！请选择这个钱包原本的类型。';

  @override
  String get wizardMnemonicFormatBip39 => 'BIP39 多链';

  @override
  String get wizardMnemonicFormatTon => 'TON 原生';

  @override
  String get assetPageBtcSegwitLabel => 'SegWit';

  @override
  String get assetPageBtcLegacyLabel => 'P2PKH';

  @override
  String get assetPageBtcP2shLabel => 'P2SH';

  @override
  String get assetPageBtcTaprootLabel => 'Taproot';

  @override
  String get btcSendInvalidAmount => '请输入有效的 BTC 金额';

  @override
  String get btcSendInvalidRecipient => '比特币收款地址无效';

  @override
  String get btcSendWrongNetwork => '该地址属于另一个网络（主网/测试网）';

  @override
  String get btcSendInsufficientFunds => '余额不足（含手续费）';

  @override
  String get btcSendRejected => '节点拒绝了这笔交易';

  @override
  String get btcSendNetworkError => '准备转账时网络异常，请重试';

  @override
  String get feeTierSlow => '慢';

  @override
  String get feeTierNormal => '标准';

  @override
  String get feeTierFast => '快';

  @override
  String get feeTierLow => '低';

  @override
  String get feeTierHigh => '高';

  @override
  String get walletErrorNetwork => '网络异常，请重试';

  @override
  String get walletErrorQuery => '获取数据失败';

  @override
  String get walletErrorBroadcast => '广播失败';

  @override
  String get walletErrorRequest => '请求失败';

  @override
  String get walletErrorBadAmount => '金额无效';

  @override
  String get assetPageTonBroadcastOk => 'TON 转账已广播，余额确认后自动更新';

  @override
  String get assetPageTonCommentTitle => '备注（可选）';

  @override
  String get assetPageTonCommentHint => '普通文本或 0x 开头的十六进制载荷';

  @override
  String get assetPageTonV5Label => 'V5';

  @override
  String get assetPageTonV4Label => 'V4';

  @override
  String get assetPageReceive => '收款';

  @override
  String get assetPageTransfer => '转账';

  @override
  String get assetPageHistory => '账单';

  @override
  String get assetPageHistorySoon => '即将支持';

  @override
  String get coinSheetHistoryUnconfirmed => '待确认';

  @override
  String get coinSheetHistoryFailed => '加载失败，点按重试';

  @override
  String get coinSheetHistoryFee => '手续费';

  @override
  String get assetPageSendTabTitle => '转账';

  @override
  String get assetPageScanTitle => '扫描地址二维码';

  @override
  String get assetPageScanCameraOff => '摄像头不可用';

  @override
  String get assetPageProgressSeqno => '正在读取钱包序列号…';

  @override
  String get assetPageProgressSigning => '正在签名交易…';

  @override
  String get assetPageProgressBroadcasting => '正在广播…';

  @override
  String get assetPageProgressConfirming => '广播成功，等待链上确认…';

  @override
  String get assetPageProgressConfirmed => '已在链上确认';

  @override
  String get assetPageProgressTrackTimeout => '确认追踪超时——结果请稍后到区块浏览器查看';

  @override
  String get assetPageProgressTonExecutionFailed =>
      '链上执行失败（合约拒绝或未完成），请到区块浏览器查看详情';

  @override
  String get assetPageProgressTonUnverified => '已上链，执行结果待核实——请稍后到区块浏览器查看';

  @override
  String get assetPageTxReverted => '交易已上链，但执行失败（revert）';

  @override
  String get assetPageReceiveAddress => '收款';

  @override
  String get assetPageReceiveAddressLabel => '转给目标地址';

  @override
  String get assetPagePasteAction => '粘贴';

  @override
  String get assetPageScanAction => '扫码';

  @override
  String get assetPageSendFromLabel => '从我的地址';

  @override
  String get assetPageCopyAction => '复制';

  @override
  String get assetPageAmountLabel => '金额';

  @override
  String get assetPageSend => '发送';

  @override
  String get assetPageSave => '保存';

  @override
  String assetPageBroadcast(String hash) {
    return '已广播：$hash';
  }

  @override
  String assetPageTransferFailed(String error) {
    return '转账失败：$error';
  }

  @override
  String get assetPageAddCoin => '添加合约币';

  @override
  String get assetPageAddCoinNote => '设置合约地址及宿主链';

  @override
  String get assetPageMenuAddWallet => '添加钱包';

  @override
  String get addCoinChainLabel => '宿主链';

  @override
  String get addCoinContractLabel => '合约地址';

  @override
  String get addCoinJettonAddressLabel => 'Jetton 主合约地址';

  @override
  String get addCoinSolanaMintLabel => 'SPL Mint 地址';

  @override
  String get addCoinTokenSymbolLabel => '代币符号（链上不存储，请手动填写）';

  @override
  String get addCoinTokenSymbolRequired => '请填写代币符号';

  @override
  String get addCoinInvalidAddress => '合约地址格式不正确';

  @override
  String get addCoinDuplicate => '该币种（链+合约）已存在';

  @override
  String get loadingOpeningWallet => '正在打开钱包…';

  @override
  String get loadingAccounts => '正在加载钱包…';

  @override
  String get startupFailed => '启动初始化失败，本地数据可能已损坏。你可以试试手气重新加载数据，或者一次性清空数据全新重启。';

  @override
  String get startupFailedRetry => '试试手气';

  @override
  String get startupFailedClearData => '清空数据';

  @override
  String get startupFailedClearDataTitle => '清空数据？';

  @override
  String get startupFailedClearDataMessage => '清空本应用的全部数据全新重启，但你将无法找回从前的内容。';

  @override
  String get walletBackupMnemonic => '复现助记词';

  @override
  String get walletBackupMnemonicSub => '查看本钱包的助记词';

  @override
  String get walletBackupNeedPin => '请先创建锁屏码，保护助记词不被偷看。';

  @override
  String get walletBackupNoPinTitle => '建议设置锁屏码';

  @override
  String get walletSendNoPinTitle => '不设锁屏码转账？';

  @override
  String get walletBackupNoPinWarning =>
      '这很危险！强烈推荐您设置本机锁屏码，否则任何人拿到您的设备就能偷走您的资产。如不设置，请确保只有您能使用本设备。';

  @override
  String get walletBackupSetupPin => '设置锁屏码';

  @override
  String get walletBackupContinueView => '继续查看';

  @override
  String get walletBackupGateTitle => '验证锁屏码';

  @override
  String get walletBackupGateHint => '仅限钱包主人才能查看助记词。请输入您的锁屏码。';

  @override
  String get walletBackupRiskTitle => '复现你的助记词';

  @override
  String get walletBackupRiskHint => '安全并机密保管这些词！绝不要丢失或泄漏！';

  @override
  String get walletBackupShowHint => '长按显示';

  @override
  String get walletDeleteAction => '删除钱包';

  @override
  String get walletDeleteConfirmTitle => '删除钱包？';

  @override
  String walletDeleteConfirmHint(Object name) {
    return '将从本设备移除钱包「$name」。这是不可逆的操作——请确认您已备份助记词/私钥，否则资产将无法找回。输入钱包名称以确认。';
  }

  @override
  String get walletDeleteConfirmHintPlaceholder => '钱包名称';

  @override
  String get walletDeleteConfirmButton => '删除';

  @override
  String get walletDeleteNoPinWarning =>
      '本机尚未设置锁屏码。删除钱包后，任何人拿到您的设备也无法恢复它；且没有锁屏码保护，误触删除的风险更高。强烈建议先设置锁屏码。';

  @override
  String get walletDeleteNoPinSetup => '设置锁屏码';

  @override
  String get walletDeleteNoPinContinue => '确认删除';

  @override
  String get walletDeleteGateTitle => '验证锁屏码';

  @override
  String get walletDeleteGateHint => '删除钱包是高危操作。请输入您的锁屏码。';

  @override
  String get walletDeleteDone => '钱包已删除';

  @override
  String get walletBackupSwitchToQr => '切换成二维码';

  @override
  String get walletBackupSwitchToWords => '切换成助记词';

  @override
  String get walletBackupQrShowHint => '长按显示';

  @override
  String get coinSheetHistoryEmpty => '暂无交易';

  @override
  String get coinSheetHistoryLoadMore => '加载更多';

  @override
  String get coinSheetHistorySelf => '本地址';

  @override
  String get coinSheetFeeLabel => '手续费';

  @override
  String get transferContinueSend => '继续发送';

  @override
  String get sendConfirmPinTitle => '验证锁屏码';

  @override
  String get sendConfirmPinHint => '保护您的资产安全，请输入您的锁屏码。';

  @override
  String get setLockDialogTitleNoPin => '新建锁屏码';

  @override
  String get setLockDialogTitleHasPin => '更改锁屏码';

  @override
  String get wizardInvalidPrivateKey =>
      '无效的私钥。有效私钥必须为64个 hex 字符，或者为压缩型 WIF，无空格，且不为 0、不超过 secp256k1 阶。';

  @override
  String get wizardDuplicatePrivateKey => '该私钥对应的钱包已存在';

  @override
  String get walletBackupPrivateKeyTitle => '复现你的私钥';

  @override
  String get accountBadgePrivateKey => '私钥钱包';

  @override
  String get walletBackupPrivateKeyHint => '安全并机密保管这些词！绝不要丢失或泄漏！';

  @override
  String get walletBackupPrivateKeyAction => '复现私钥';

  @override
  String get walletBackupRevealAction => '复现密钥';

  @override
  String get wizardUncompressedWif =>
      '暂不支持非压缩 WIF (5/9 开头)；请改用压缩 WIF（K/L/c 开头）或 hex 格式的私钥';

  @override
  String get coinSheetHistoryCoinbase => '挖矿奖励';

  @override
  String get wizardInputTooLong => '输入内容超过 512 个字符上限，请检查是否粘贴了多余内容';

  @override
  String get accountBadgeTonNative => 'TON 原生钱包';

  @override
  String get accountBadgeMnemonic => '助记词钱包';

  @override
  String get accountBadgeWatchOnly => '观察钱包';

  @override
  String get wizardScanQrTitle => '扫描二维码';

  @override
  String get coinSheetTonFeeFixedHint => 'TON 手续费是固定的，无需手动调整';

  @override
  String get coinSheetSolanaFeeHint =>
      '基础费 0.000005 SOL；SPL 收款方若无代币账户，另需一次性可退押金';

  @override
  String get coinSheetFeeFallbackNote => '暂无法获取实时行情，费率仅供参考';

  @override
  String get transferAmountInsufficient => '余额不足';

  @override
  String get transferAddressRequired => '请填写收款地址';

  @override
  String get transferAddressInvalid => '地址无效';

  @override
  String get transferAmountRequired => '请填写金额';

  @override
  String transferFeeInsufficient(String coin) {
    return '$coin 余额不够手续费';
  }

  @override
  String get coinSheetTonJettonFeeHint =>
      'TON 合约代币转账需要预扣押金；转给老地址实际耗费约 0.0013 TON、新地址约 0.0022 TON（含钱包部署），未用部分自动退回或留存以备后用';

  @override
  String coinSheetFeeUpdatedAt(String time) {
    return '更新于 $time';
  }

  @override
  String get coinSheetBalanceProbing => '等待更新';

  @override
  String get coinSheetJettonWalletLabel => 'Jetton 钱包地址（查询余额用，非收款地址）';

  @override
  String get wcTitle => 'WalletConnect';

  @override
  String get wcScanConnect => '扫码连接';

  @override
  String get wcNoSessions => '暂无已连接的 dApp';

  @override
  String get wcDisconnect => '断开连接';

  @override
  String get wcDisconnectHint => '断开钱包连接不会撤销已授予的链上代币授权';

  @override
  String get wcConnectRequest => '连接请求';

  @override
  String get wcRequestedChains => '请求链';

  @override
  String get wcRequestedMethods => '请求权限';

  @override
  String get wcApprove => '批准';

  @override
  String get wcReject => '拒绝';

  @override
  String get wcVerifyValid => '域名已验证';

  @override
  String get wcVerifyInvalid => '域名验证失败，谨防钓鱼';

  @override
  String get wcVerifyUnknown => '域名未验证';

  @override
  String get wcUnsupportedWarn => '该请求含本钱包不支持的链或方法，批准后将自动拒绝';

  @override
  String get wcPairFailed => '配对失败';

  @override
  String get wcAccount => '已连接账户';

  @override
  String get wcSignMessageTitle => '签名请求';

  @override
  String get wcSignTransactionTitle => '交易请求';

  @override
  String get wcMessageLabel => '签名内容';

  @override
  String get wcToLabel => '目标地址';

  @override
  String get wcValueLabel => '转账金额';

  @override
  String get wcDataLabel => '调用数据';

  @override
  String get wcGasLabel => 'Gas 上限';

  @override
  String get wcChainLabel => '链';

  @override
  String get wcContractCreation => '创建合约';

  @override
  String get wcRiskTokenApproval => '代币授权：允许 dApp 动用你批准的代币额度';

  @override
  String get wcRiskUnlimitedApproval => '无限额代币授权：dApp 可转走该代币全部余额';

  @override
  String get wcRiskSetApprovalForAll => '授权该集合内全部 NFT';

  @override
  String get wcRiskContractCall => '合约调用，请确认域名可信后再批准';

  @override
  String get wcRiskContractCreation => '将部署新合约';

  @override
  String get wcRiskValueTransfer => '将转出本链原生币';

  @override
  String get wcPinConfirm => '输入锁屏码确认';

  @override
  String get wcPinWrong => '锁屏码错误';

  @override
  String get wcSignSuccess => '签名已返回';

  @override
  String get wcTxSuccess => '交易已广播';

  @override
  String get wcRequestFailed => '请求失败';

  @override
  String get wcAccountMismatch => '请求账户与当前账户不一致';

  @override
  String get wcPendingRequest => '查看待处理请求';

  @override
  String solanaRentBelowMinimum(String min) {
    return '收款地址未激活：转账金额至少需 $min SOL 才能满足链上免租下限，请调整金额（不会自动补足）';
  }

  @override
  String get solanaInsufficientRent => '收款账户余额低于 Solana 免租下限，请提高转账金额';
}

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
  String get chatPageSetLockOffExplain => '清除当前锁屏码，不再自动锁屏';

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
  String get chatPageSetLockNothingChanged => '你没有做任何修改';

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
  String get resetEntrancePinLabel => '锁屏码';

  @override
  String get assetPageRenameTitle => '重命名钱包';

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
  String get coinSheetFaucetRequest => '申请测试币';

  @override
  String get coinSheetFaucetRequesting => '正在申请…';

  @override
  String get coinSheetFaucetQueued => '已提交申请，到账以余额刷新为准';

  @override
  String get coinSheetFaucetOpen => '打开水龙头网页';

  @override
  String get coinSheetFaucetCopied => '收款地址已复制，请粘贴到水龙头页面';

  @override
  String get backupTonNativeNote => '此助记词仅恢复 TON 链资产。';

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
  String get wizardWelcomeHint => '一个钱包管理你的多链资产';

  @override
  String get wizardBackupTitle => '新建助记词';

  @override
  String get wizardBackupHint => '安全并机密保管这些词！绝不要丢失或泄漏！';

  @override
  String get wizardBackupAck => '我已安全并机密保管这些词';

  @override
  String get wizardConfirmTitle => '确认助记词';

  @override
  String get wizardConfirmHint => '输入上一页上创建的助记词（12词，空格分隔）';

  @override
  String get wizardImportTitle => '导入助记词';

  @override
  String get wizardImportHint => '输入你现有钱包的助记词（12或24词，空格分隔）或者私钥（hex或WIF，无空格）';

  @override
  String get wizardNameTitle => '命名你的钱包';

  @override
  String get wizardNameHint => '这个名字只存在本机，随时可改。';

  @override
  String get wizardCreateCardTitle => '创建全新钱包';

  @override
  String get wizardCreateCardSubtitle => '生成专属助记词';

  @override
  String get wizardImportCardTitle => '导入已有钱包';

  @override
  String get wizardImportCardSubtitle => '用助记词恢复账户';

  @override
  String get wizardBack => '上一步';

  @override
  String get wizardNext => '下一步';

  @override
  String get wizardDone => '完成';

  @override
  String get wizardMnemonicLabel => '助记词或私钥';

  @override
  String get wizardAccountNameLabel => '钱包名';

  @override
  String get wizardDefaultAccountName => '我的钱包';

  @override
  String get wizardInvalidMnemonic => '助记词不合法，请检查拼写与顺序';

  @override
  String get wizardDuplicateMnemonic => '该助记词对应的账户已存在，请返回在账户列表中切换';

  @override
  String get wizardMnemonicMismatch => '与生成的助记词不一致，请重新核对';

  @override
  String get wizardMnemonicFormatTitle => '这份助记词两种格式都成立';

  @override
  String get wizardMnemonicFormatHint =>
      'TON 原生与 BIP39 共用同一份词表，24 词短语可能两边都能校验通过。请选择这份钱包原本的格式——两种格式派生出的地址完全不同。';

  @override
  String get wizardMnemonicFormatBip39 => 'BIP39 多链';

  @override
  String get wizardMnemonicFormatTon => 'TON 原生';

  @override
  String get assetPageBtcSegwitLabel => 'SegWit';

  @override
  String get assetPageBtcLegacyLabel => 'Legacy(P2PKH)';

  @override
  String get assetPageBtcP2shLabel => 'P2SH';

  @override
  String get assetPageBtcTaprootLabel => 'Taproot';

  @override
  String get btcSendInvalidAmount => '请输入有效的 BTC 金额';

  @override
  String get btcSendInvalidRecipient => '比特币收款地址无效';

  @override
  String get btcSendWrongNetwork => '该地址属于另一条网络（主网/测试网）';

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
  String get assetPageTonCommentLabel => '附言或 hex 载荷（0x 开头，可选）';

  @override
  String get assetPageTonV5Label => 'V5';

  @override
  String get assetPageTonV4Label => 'V4';

  @override
  String get assetPageReceive => '收款';

  @override
  String get assetPageTransfer => '转账';

  @override
  String get assetPageHistory => '交易历史';

  @override
  String get assetPageHistorySoon => '交易历史即将支持';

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
  String get assetPageProgressSeqno => '正在读取钱包 seqno…';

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
  String get assetPageTxReverted => '交易已上链，但执行失败（revert）';

  @override
  String get assetPageReceiveAddress => '我的收款地址';

  @override
  String get assetPageReceiveAddressLabel => '转给目标地址';

  @override
  String get assetPagePasteAction => '粘贴';

  @override
  String get assetPageScanAction => '扫码';

  @override
  String get wizardScanMnemonicTitle => '扫描助记词二维码';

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
  String assetPageTransferSummary(String from, String to, String amount) {
    return '自 $from 转出 $amount 至 $to';
  }

  @override
  String assetPageTransferSummaryNote(String note) {
    return '备注：$note';
  }

  @override
  String assetPageTransferFailed(String error) {
    return '转账失败：$error';
  }

  @override
  String get assetPageAddCoin => '添加币种';

  @override
  String get assetPageAddCoinNote => '设置新币种的合约地址及宿主链';

  @override
  String get assetPageMenuSettings => '设置钱包';

  @override
  String get assetPageMenuAddWallet => '添加钱包';

  @override
  String get addCoinChainLabel => '宿主链';

  @override
  String get addCoinContractLabel => '合约地址 (0x...)';

  @override
  String get addCoinJettonAddressLabel => 'Jetton 主合约地址';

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
  String get walletBackupNoPinTitle => '尚未设置锁屏码';

  @override
  String get walletBackupNoPinWarning =>
      '强烈推荐您设置本机锁屏码，否则任何人拿到您的设备就能偷走您的资产。如不设置，请确保只有您能使用本设备。';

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
  String get walletBackupShowHint => '长按显示助记词';

  @override
  String get walletBackupSwitchToQr => '切换成二维码';

  @override
  String get walletBackupSwitchToWords => '切换成助记词';

  @override
  String get walletBackupQrShowHint => '长按显示二维码';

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
  String get wizardPrivateKeyDisclosureTitle => '私钥导入说明';

  @override
  String get wizardPrivateKeyDisclosureBody =>
      '检测到 32 字节私钥。导入后同一把私钥将控制 EVM（ETH/Sepolia/Polygon 及其代币）与 BTC（主网/测试网、四种地址格式）资产；TON 不支持。该私钥无法从任何助记词恢复，请务必自行离线备份——任何拿到它的人都能转走这些资产。';

  @override
  String get wizardPrivateKeyDisclosureConfirm => '我已备份并知晓风险，确认导入';

  @override
  String get wizardInvalidPrivateKey =>
      '私钥无效：需为 32 字节十六进制（64 位十六进制字符）或有效的压缩 WIF，且不为 0、不超过 secp256k1 阶';

  @override
  String get wizardDuplicatePrivateKey => '该私钥对应的账户已存在';

  @override
  String get wizardPrivateKeyNote => '私钥账户仅显示 EVM 与 BTC，不显示 TON；请务必自行备份此私钥';

  @override
  String get backupPrivateKeyNote =>
      '这是私钥原文而非助记词，控制上述 EVM/BTC 全部资产，且无法从任何助记词恢复；请离线抄写保管，丢失后 dawn 无法找回';

  @override
  String get walletBackupPrivateKeyTitle => '复现你的私钥';

  @override
  String get accountBadgePrivateKey => '私钥账户';

  @override
  String get walletBackupPrivateKeyHint => '任何人拿到这串私钥就能转走你的资产。请离线抄写，不要截图或联网保存。';

  @override
  String get walletBackupPrivateKeyAction => '复现私钥';

  @override
  String get wizardUncompressedWif =>
      '未压缩 WIF 暂不支持；请改用压缩 WIF（K/L/c 开头）或 32 字节 hex 私钥';
}

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get cancel => 'Cancel';

  @override
  String get ok => 'OK';

  @override
  String get send => 'Send';

  @override
  String get confirm => 'Confirm';

  @override
  String get delete => 'Delete';

  @override
  String get settings => 'Settings';

  @override
  String get close => 'Close';

  @override
  String get more => 'More';

  @override
  String get refresh => 'Refresh';

  @override
  String get refreshBalances => 'Refresh';

  @override
  String get back => 'Back';

  @override
  String get revealPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get setPinDialogSetPin => 'Apply';

  @override
  String get setPinDialogPinTooShort => 'PIN must be at least 6 digits';

  @override
  String get setPinDialogPinDigitsOnly => 'Digits only';

  @override
  String get setPinDialogOldWrong => 'Wrong current PIN';

  @override
  String get verifyPinRequired => 'Enter your PIN to verify';

  @override
  String get verifyPinWrong => 'Wrong PIN';

  @override
  String setPinDialogSetupFailed(String error) {
    return 'Setup failed: $error';
  }

  @override
  String get chatPageSetLockHintNoPin =>
      'Lock screen after being inactive for a while.';

  @override
  String get chatPageSetLockHintHasPin => 'Update or stop the current PIN.';

  @override
  String get chatPageSetLockNewPinLabel => 'Set new PIN (optional)';

  @override
  String get chatPageSetLockNewPinLabelNoPin => 'PIN (at least 6 digits)';

  @override
  String get chatPageSetLockSubmitChange => 'Update';

  @override
  String get chatPageSetLockDurationLabel => 'Lock after inactivity';

  @override
  String get chatPageSetLockOffLabel => 'Stop';

  @override
  String get chatPageSetLockOffExplain => 'Remove PIN and stop auto-lock';

  @override
  String lockDurationSecs(int n) {
    return '$n s';
  }

  @override
  String lockDurationMin(int n) {
    return '$n m';
  }

  @override
  String get chatPageSetLockOldLabel => 'Verify current PIN';

  @override
  String get chatPageSetLockOldRequired => 'Enter current PIN to verify';

  @override
  String get chatPageSetLockSameAsOld =>
      'New PIN must be different than the current one.';

  @override
  String get chatPageSetLockPinRequired => 'Enter a new PIN';

  @override
  String get chatPageSetLockNothingChanged =>
      'You haven\'t changed PIN settings';

  @override
  String chatPageSetLockDone(String duration) {
    return 'PIN set. The app will lock itself everytime after inactivity of $duration.';
  }

  @override
  String get chatPageSetLockCleared =>
      'PIN cleared. Anyone who has access to this device can visit your space.';

  @override
  String get chatPageLockClearConfirm => 'Clear';

  @override
  String get chatPageMenuExit => 'Exit';

  @override
  String get chatPageEdit => 'Edit';

  @override
  String get chatPageExitTitle => 'Exit DAWN Wallet?';

  @override
  String get chatPageExitMessage => 'Exits DAWN Wallet on this device.';

  @override
  String get chatPagePassphraseRevealTip =>
      'Show plain text (auto-hides after 3s)';

  @override
  String get chatPageMenuLocaleLabel => 'Language';

  @override
  String get chatPagePinLabel => 'Lock-screen PIN';

  @override
  String get chatPageBurnHeading => 'Burn-after-read';

  @override
  String get chatPageBurnNote =>
      'Delete new messages automatically once read on a countdown';

  @override
  String get burnOptionOff => 'Do not auto-burn';

  @override
  String get burnSubmit => 'Apply';

  @override
  String burnPreviewDelay(String duration) {
    return '$duration';
  }

  @override
  String burnUnitDays(int count) {
    return '$count d';
  }

  @override
  String burnUnitHours(int count) {
    return '$count h';
  }

  @override
  String burnUnitMinutes(int count) {
    return '$count m';
  }

  @override
  String burnUnitSeconds(int count) {
    return '$count s';
  }

  @override
  String get burnAxisOffLabel => 'Off';

  @override
  String get appPageTitle => 'DAWN Wallet';

  @override
  String get lockPagePinPrompt => 'Enter PIN to unlock';

  @override
  String lockPageLockedSeconds(int seconds) {
    return 'Locked for ${seconds}s';
  }

  @override
  String get lockPageNoPinSet => 'No PIN set';

  @override
  String get lockPageUnlock => 'Unlock';

  @override
  String get lockPageWrongPin => 'Incorrect PIN';

  @override
  String lockPageTooManyAttempts(int seconds) {
    return 'Too many attempts, try again in ${seconds}s';
  }

  @override
  String lockPageUnlockFailed(String error) {
    return 'Unlock failed: $error';
  }

  @override
  String get lockPageForgotPinHint =>
      'Forgot your PIN? You can uninstall and reinstall the app.';

  @override
  String get assetPageMenuAbout => 'About';

  @override
  String get aboutPageTitle => 'About DAWN Wallet';

  @override
  String get aboutTagline =>
      'A new dawn for digital assets: multi-wallets, multi-chains and multi-coins, all in one hand.';

  @override
  String get aboutVersionLabel => 'Version';

  @override
  String get aboutDownloadLabel => 'Download';

  @override
  String get resetEntrancePinLabel => 'PIN';

  @override
  String get assetPageRenameTitle => 'Rename wallet';

  @override
  String get assetPageMyAccounts => 'My wallets';

  @override
  String get assetPageAccountsMnemonicHint =>
      'Tap to switch wallet, long-press to drag & sort';

  @override
  String get assetPageNoAccounts => 'No wallet';

  @override
  String get assetPageMoreChainsSoon => 'Coming soon';

  @override
  String get assetPageTestnetBadge => 'Test';

  @override
  String get coinSheetFaucetTitle => 'Request test coins';

  @override
  String get coinSheetFaucetButton => 'Test coins';

  @override
  String get coinSheetFaucetProgressChallenge => 'Fetching challenge…';

  @override
  String get coinSheetFaucetProgressPow => 'Solving proof of work…';

  @override
  String get coinSheetFaucetProgressPowSlow =>
      'Solving proof of work (may take tens of seconds)…';

  @override
  String get coinSheetFaucetProgressClaim => 'Submitting claim…';

  @override
  String get coinSheetFaucetProgressCopyAddress => 'Copying receiving address…';

  @override
  String get coinSheetFaucetProgressOpenLink => 'Opening faucet page…';

  @override
  String get coinSheetFaucetQueued =>
      'Request submitted, check balance to confirm arrival';

  @override
  String get coinSheetFaucetCopied =>
      'Address copied — paste it into the faucet page';

  @override
  String get assetPageContractBadge => 'Contract';

  @override
  String get assetPageHiddenCoinHint => 'This asset type is hidden.';

  @override
  String assetPageCoinShown(Object coin) {
    return '$coin is shown';
  }

  @override
  String assetPageCoinHidden(Object coin) {
    return '$coin is hidden';
  }

  @override
  String get wizardWelcomeTitle => 'DAWN Wizard';

  @override
  String get wizardWelcomeHint => 'Setup a wallet for your multi-chain assets.';

  @override
  String get wizardBackupTitle => 'Create new wallet';

  @override
  String get wizardBackupHint =>
      'Keep it safe and secret! Never lose or leak it!';

  @override
  String get wizardBackupAck => 'I have kept it safe and secret';

  @override
  String get wizardConfirmTitle => 'Confirm your mnemonic';

  @override
  String get wizardConfirmHint =>
      'Enter the mnemonic created on the previous page';

  @override
  String get wizardImportTitle => 'Import existing wallet';

  @override
  String get wizardNameTitle => 'Name your wallet';

  @override
  String get wizardCreateCardTitle => 'Create';

  @override
  String get wizardCreateCardSubtitle => 'your new wallet';

  @override
  String get wizardImportCardTitle => 'Import';

  @override
  String get wizardImportCardSubtitle => 'from existing wallet';

  @override
  String get wizardWatchCardTitle => 'Watch address';

  @override
  String get wizardWatchCardSubtitle => 'Track balances & history only';

  @override
  String get wizardWatchTitle => 'Add a watch address';

  @override
  String get wizardWatchAddressLabel => 'Public address';

  @override
  String get wizardWatchHint =>
      'EVM (0x), BTC or TON address; balances and history only, no mnemonic or private key';

  @override
  String get wizardInvalidWatchAddress =>
      'Unrecognized address. Enter a valid EVM / BTC / TON address.';

  @override
  String get wizardDuplicateWatchAddress =>
      'This address is already in your watch list';

  @override
  String get wizardBack => 'Back';

  @override
  String get wizardNext => 'Next';

  @override
  String get wizardDone => 'Done';

  @override
  String get wizardMnemonicLabel => 'Mnemonic or private key';

  @override
  String get wizardConfirmMnemonicLabel =>
      'Enter the mnemonic on the previous page';

  @override
  String get wizardConfirmMnemonicHint =>
      'Enter the words on the previous page, in the original order, separated by space or newline';

  @override
  String get wizardImportHint =>
      'Enter your 12 or 24-word mnemonic, or your hex or compressed WIF private key';

  @override
  String get wizardAccountNameLabel => 'Wallet name';

  @override
  String get wizardDefaultAccountName => 'My Wallet';

  @override
  String get wizardInvalidMnemonic =>
      'Invalid mnemonic. A valid mnemonic has 12 or 24 words, seperated by space or newline, and it must be in the original order. Please check spelling and word order.';

  @override
  String get wizardDuplicateMnemonic =>
      'A wallet with this mnemonic already exists in the app.';

  @override
  String get wizardMnemonicMismatch =>
      'Doesn\'t match the generated mnemonic. Please re-check.';

  @override
  String get wizardMnemonicFormatTitle => 'Choose wallet type';

  @override
  String get wizardMnemonicFormatHint =>
      'The mnemonic you entered is valid for both TON native or BIP39 multi-chain wallet. Their addresses and assets differ completely! Please pick the exact type this wallet came from.';

  @override
  String get wizardMnemonicFormatBip39 => 'Multi-chain';

  @override
  String get wizardMnemonicFormatTon => 'TON native';

  @override
  String get assetPageBtcSegwitLabel => 'SegWit';

  @override
  String get assetPageBtcLegacyLabel => 'P2PKH';

  @override
  String get assetPageBtcP2shLabel => 'P2SH';

  @override
  String get assetPageBtcTaprootLabel => 'Taproot';

  @override
  String get btcSendInvalidAmount => 'Enter a valid BTC amount';

  @override
  String get btcSendInvalidRecipient => 'Invalid Bitcoin address';

  @override
  String get btcSendWrongNetwork =>
      'This address belongs to a different network (mainnet/testnet)';

  @override
  String get btcSendInsufficientFunds => 'Insufficient balance (including fee)';

  @override
  String get btcSendRejected => 'The node rejected this transaction';

  @override
  String get btcSendNetworkError =>
      'Network error while preparing the transfer, please retry';

  @override
  String get feeTierSlow => 'Slow';

  @override
  String get feeTierNormal => 'Standard';

  @override
  String get feeTierFast => 'Fast';

  @override
  String get feeTierLow => 'Low';

  @override
  String get feeTierHigh => 'High';

  @override
  String get walletErrorNetwork => 'Network error, please retry';

  @override
  String get walletErrorQuery => 'Failed to fetch data';

  @override
  String get walletErrorBroadcast => 'Broadcast failed';

  @override
  String get walletErrorRequest => 'Request failed';

  @override
  String get walletErrorBadAmount => 'Invalid amount';

  @override
  String get assetPageTonBroadcastOk =>
      'TON transfer broadcast; balance updates after confirmation';

  @override
  String get assetPageTonCommentTitle => 'Comment (Optional)';

  @override
  String get assetPageTonCommentHint =>
      'Plain text or hex payload starting with 0x';

  @override
  String get assetPageTonV5Label => 'V5';

  @override
  String get assetPageTonV4Label => 'V4';

  @override
  String get assetPageReceive => 'Receive';

  @override
  String get assetPageTransfer => 'Transfer';

  @override
  String get assetPageHistory => 'Activity';

  @override
  String get assetPageHistorySoon => 'Coming soon';

  @override
  String get coinSheetHistoryUnconfirmed => 'Unconfirmed';

  @override
  String get coinSheetHistoryFailed => 'Failed to load — tap to retry';

  @override
  String get coinSheetHistoryFee => 'Fee';

  @override
  String get assetPageSendTabTitle => 'Transfer';

  @override
  String get assetPageScanTitle => 'Scan address QR code';

  @override
  String get assetPageScanCameraOff => 'Camera unavailable';

  @override
  String get assetPageProgressSeqno => 'Reading wallet seqno…';

  @override
  String get assetPageProgressSigning => 'Signing transaction…';

  @override
  String get assetPageProgressBroadcasting => 'Broadcasting…';

  @override
  String get assetPageProgressConfirming =>
      'Broadcast ok. Waiting for on-chain confirmation…';

  @override
  String get assetPageProgressConfirmed => 'Confirmed on-chain';

  @override
  String get assetPageProgressTrackTimeout =>
      'Confirmation tracking timed out — check the block explorer later';

  @override
  String get assetPageProgressTonExecutionFailed =>
      'Execution failed on-chain (contract rejected or incomplete) — see the block explorer for details';

  @override
  String get assetPageProgressTonUnverified =>
      'Submitted on-chain; execution result not verified — check the block explorer later';

  @override
  String get assetPageTxReverted =>
      'Mined, but the transaction failed (reverted)';

  @override
  String get assetPageReceiveAddress => 'Receive';

  @override
  String get assetPageReceiveAddressLabel => 'To target address';

  @override
  String get assetPagePasteAction => 'Paste';

  @override
  String get assetPageScanAction => 'Scan';

  @override
  String get assetPageSendFromLabel => 'From my address';

  @override
  String get assetPageCopyAction => 'Copy';

  @override
  String get assetPageAmountLabel => 'Amount';

  @override
  String get assetPageSend => 'Send';

  @override
  String get assetPageSave => 'Save';

  @override
  String assetPageBroadcast(String hash) {
    return 'Broadcast: $hash';
  }

  @override
  String assetPageTransferFailed(String error) {
    return 'Transfer failed: $error';
  }

  @override
  String get assetPageAddCoin => 'Add token';

  @override
  String get assetPageAddCoinNote =>
      'Set the contract address and host chain of the new token';

  @override
  String get assetPageMenuAddWallet => 'Add wallet';

  @override
  String get addCoinChainLabel => 'Block chain';

  @override
  String get addCoinContractLabel => 'Contract address';

  @override
  String get addCoinJettonAddressLabel => 'Jetton master address';

  @override
  String get addCoinSolanaMintLabel => 'SPL mint address';

  @override
  String get addCoinTokenSymbolLabel =>
      'Token symbol (not stored on-chain, enter manually)';

  @override
  String get addCoinTokenSymbolRequired => 'Token symbol is required';

  @override
  String get addCoinInvalidAddress => 'Invalid contract address';

  @override
  String get addCoinDuplicate => 'This token (chain+contract) already exists';

  @override
  String get loadingOpeningWallet => 'Opening wallets…';

  @override
  String get loadingAccounts => 'Loading wallets…';

  @override
  String get startupFailed =>
      'Startup failed — the local data may be damaged. Try your luck to reload the data, or clear the data for a fresh restart.';

  @override
  String get startupFailedRetry => 'Try your luck';

  @override
  String get startupFailedClearData => 'Clear data';

  @override
  String get startupFailedClearDataTitle => 'Clear data?';

  @override
  String get startupFailedClearDataMessage =>
      'Clear all data in the app for a fresh restart, but your previous content will be unrecoverable.';

  @override
  String get walletBackupMnemonic => 'Reveal mnemonic';

  @override
  String get walletBackupMnemonicSub =>
      'View the secret phrase for this wallet';

  @override
  String get walletBackupNeedPin =>
      'Create a PIN for lock screen first — it protects mnemonic access.';

  @override
  String get walletBackupNoPinTitle => 'Reveal without PIN?';

  @override
  String get walletSendNoPinTitle => 'Send without PIN?';

  @override
  String get walletBackupNoPinWarning =>
      'It\'s dangerous! Strongly recommend setting a lock-screen PIN — otherwise anyone who gets this device can steal your assets. If you choose not to, make sure only you can access this device.';

  @override
  String get walletBackupSetupPin => 'Set PIN';

  @override
  String get walletBackupContinueView => 'Reveal';

  @override
  String get walletBackupGateTitle => 'Verify PIN';

  @override
  String get walletBackupGateHint =>
      'Only the owner of this wallet can reveal the mnemonic. Enter your PIN to continue.';

  @override
  String get walletBackupRiskTitle => 'Reveal your mnemonic';

  @override
  String get walletBackupRiskHint =>
      'Keep it safe and secret! Never lose or leak it.';

  @override
  String get walletBackupShowHint => 'Long-press to show';

  @override
  String get walletDeleteAction => 'Delete wallet';

  @override
  String get walletDeleteConfirmTitle => 'Delete wallet?';

  @override
  String walletDeleteConfirmHint(Object name) {
    return 'This wallet \"$name\" will be removed from this device. This cannot be undone — make sure you have backed up the mnemonic/private key, otherwise the assets are unrecoverable. Type the wallet name to confirm.';
  }

  @override
  String get walletDeleteConfirmHintPlaceholder => 'Wallet name';

  @override
  String get walletDeleteConfirmButton => 'Delete';

  @override
  String get walletDeleteNoPinWarning =>
      'No lock PIN is set on this device. Once deleted, this wallet cannot be restored on any device; without PIN protection the risk of accidental deletion is higher. Setting a PIN first is strongly recommended.';

  @override
  String get walletDeleteNoPinSetup => 'Set PIN';

  @override
  String get walletDeleteNoPinContinue => 'Delete';

  @override
  String get walletDeleteGateTitle => 'Verify PIN';

  @override
  String get walletDeleteGateHint =>
      'Deleting a wallet is a high-risk action. Enter your PIN.';

  @override
  String get walletDeleteDone => 'Wallet deleted';

  @override
  String get walletBackupSwitchToQr => 'Switch to QR code';

  @override
  String get walletBackupSwitchToWords => 'Switch to words';

  @override
  String get walletBackupQrShowHint => 'Long-press to show';

  @override
  String get coinSheetHistoryEmpty => 'No transactions yet';

  @override
  String get coinSheetHistoryLoadMore => 'Load more';

  @override
  String get coinSheetHistorySelf => 'This address';

  @override
  String get coinSheetFeeLabel => 'Fee';

  @override
  String get transferContinueSend => 'Send';

  @override
  String get sendConfirmPinTitle => 'Verify PIN';

  @override
  String get sendConfirmPinHint =>
      'To protect your assets, please enter your PIN to continue sending.';

  @override
  String get setLockDialogTitleNoPin => 'Create PIN';

  @override
  String get setLockDialogTitleHasPin => 'Update PIN';

  @override
  String get wizardInvalidPrivateKey =>
      'Invalid private key. A valid key must be 64 hex digits or a compressed WIF, no space, non-zero and below the secp256k1 order.';

  @override
  String get wizardDuplicatePrivateKey =>
      'A wallet with this private key already exists in the app.';

  @override
  String get walletBackupPrivateKeyTitle => 'Reveal your private key';

  @override
  String get accountBadgePrivateKey => 'Private key';

  @override
  String get walletBackupPrivateKeyHint =>
      'Keep it safe and secret! Never lose or leak it.';

  @override
  String get walletBackupPrivateKeyAction => 'Reveal private key';

  @override
  String get walletBackupRevealAction => 'Reveal secret';

  @override
  String get wizardUncompressedWif =>
      'Uncompressed WIF (5/9) is not supported yet. Use a compressed WIF (K/L/c) or a hex private key.';

  @override
  String get coinSheetHistoryCoinbase => 'Mining reward';

  @override
  String get wizardInputTooLong =>
      'Input exceeds the 512-character limit. Please check for extra text.';

  @override
  String get accountBadgeTonNative => 'TON-native wallet';

  @override
  String get accountBadgeMnemonic => 'Mnemonic wallet';

  @override
  String get accountBadgeWatchOnly => 'Watch-only wallet';

  @override
  String get wizardScanQrTitle => 'Scan QR code';

  @override
  String get coinSheetTonFeeFixedHint =>
      'TON network fee is fixed and cannot be adjusted.';

  @override
  String get coinSheetSolanaFeeHint =>
      'Base fee 0.000005 SOL; SPL transfers add a refundable one-time deposit if the recipient has no token account.';

  @override
  String get coinSheetFeeFallbackNote =>
      'Market data unavailable, for reference only';

  @override
  String get transferAmountInsufficient => 'Insufficient\nfunds';

  @override
  String get transferAddressRequired => 'Enter a recipient address';

  @override
  String get transferAddressInvalid => 'Invalid address';

  @override
  String get transferAmountRequired => 'Enter an amount';

  @override
  String transferFeeInsufficient(String coin) {
    return 'Insufficient $coin for fees';
  }

  @override
  String get coinSheetTonJettonFeeHint =>
      'Jetton transfers require an upfront TON deposit; the typical cost is ~0.0013 TON to an existing address or ~0.0022 TON to a new one (including wallet deployment). Unused TON is refunded or retained for later use.';

  @override
  String coinSheetFeeUpdatedAt(String time) {
    return 'Updated at $time';
  }

  @override
  String get coinSheetBalanceProbing => 'Waiting update';

  @override
  String get coinSheetJettonWalletLabel =>
      'Jetton wallet (for balance lookup, not receiving)';

  @override
  String get wcTitle => 'WalletConnect';

  @override
  String get wcScanConnect => 'Scan to connect';

  @override
  String get wcNoSessions => 'No connected dApps';

  @override
  String get wcDisconnect => 'Disconnect';

  @override
  String get wcDisconnectHint =>
      'Disconnecting wallet does not revoke on-chain token approvals';

  @override
  String get wcConnectRequest => 'Connection request';

  @override
  String get wcRequestedChains => 'Requested chains';

  @override
  String get wcRequestedMethods => 'Requested methods';

  @override
  String get wcApprove => 'Approve';

  @override
  String get wcReject => 'Reject';

  @override
  String get wcVerifyValid => 'Domain verified';

  @override
  String get wcVerifyInvalid =>
      'Domain verification failed — beware of phishing';

  @override
  String get wcVerifyUnknown => 'Domain unverified';

  @override
  String get wcUnsupportedWarn =>
      'This request includes unsupported chains or methods and will be rejected';

  @override
  String get wcPairFailed => 'Pairing failed';

  @override
  String get wcAccount => 'Connected Account';

  @override
  String get wcSignMessageTitle => 'Signature request';

  @override
  String get wcSignTransactionTitle => 'Transaction request';

  @override
  String get wcMessageLabel => 'Message';

  @override
  String get wcToLabel => 'To';

  @override
  String get wcValueLabel => 'Amount';

  @override
  String get wcDataLabel => 'Data';

  @override
  String get wcGasLabel => 'Gas limit';

  @override
  String get wcChainLabel => 'Chain';

  @override
  String get wcContractCreation => 'Contract creation';

  @override
  String get wcRiskTokenApproval =>
      'Token approval — allows the dApp to spend the approved amount';

  @override
  String get wcRiskUnlimitedApproval =>
      'Unlimited token approval — the dApp can spend all of this token';

  @override
  String get wcRiskSetApprovalForAll => 'Approves all NFTs in this collection';

  @override
  String get wcRiskContractCall =>
      'Contract call — verify the dApp domain before approving';

  @override
  String get wcRiskContractCreation => 'Creates a new contract';

  @override
  String get wcRiskValueTransfer => 'Transfers native tokens';

  @override
  String get wcPinConfirm => 'Enter PIN to confirm';

  @override
  String get wcPinWrong => 'Incorrect PIN';

  @override
  String get wcSignSuccess => 'Signature sent';

  @override
  String get wcTxSuccess => 'Transaction broadcast';

  @override
  String get wcRequestFailed => 'Request failed';

  @override
  String get wcAccountMismatch => 'Requested account does not match';

  @override
  String get wcPendingRequest => 'Review pending request';

  @override
  String solanaRentBelowMinimum(String min) {
    return 'Recipient address is inactive: send at least $min SOL to meet the rent-exempt minimum (amount will not be topped up automatically)';
  }

  @override
  String get solanaInsufficientRent =>
      'Recipient account is below Solana\'s rent-exempt minimum; increase the transfer amount';
}

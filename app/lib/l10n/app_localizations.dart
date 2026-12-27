import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @refreshBalances.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refreshBalances;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @revealPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get revealPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @setPinDialogSetPin.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get setPinDialogSetPin;

  /// No description provided for @setPinDialogPinTooShort.
  ///
  /// In en, this message translates to:
  /// **'PIN must be at least 6 digits'**
  String get setPinDialogPinTooShort;

  /// No description provided for @setPinDialogPinDigitsOnly.
  ///
  /// In en, this message translates to:
  /// **'Digits only'**
  String get setPinDialogPinDigitsOnly;

  /// No description provided for @setPinDialogOldWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong current PIN'**
  String get setPinDialogOldWrong;

  /// No description provided for @verifyPinRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your PIN to verify'**
  String get verifyPinRequired;

  /// No description provided for @verifyPinWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong PIN'**
  String get verifyPinWrong;

  /// No description provided for @setPinDialogSetupFailed.
  ///
  /// In en, this message translates to:
  /// **'Setup failed: {error}'**
  String setPinDialogSetupFailed(String error);

  /// No description provided for @chatPageSetLockHintNoPin.
  ///
  /// In en, this message translates to:
  /// **'Lock screen after being inactive for a while.'**
  String get chatPageSetLockHintNoPin;

  /// No description provided for @chatPageSetLockHintHasPin.
  ///
  /// In en, this message translates to:
  /// **'Update or stop the current PIN.'**
  String get chatPageSetLockHintHasPin;

  /// No description provided for @chatPageSetLockNewPinLabel.
  ///
  /// In en, this message translates to:
  /// **'Set new PIN (optional)'**
  String get chatPageSetLockNewPinLabel;

  /// No description provided for @chatPageSetLockNewPinLabelNoPin.
  ///
  /// In en, this message translates to:
  /// **'PIN (at least 6 digits)'**
  String get chatPageSetLockNewPinLabelNoPin;

  /// No description provided for @chatPageSetLockSubmitChange.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get chatPageSetLockSubmitChange;

  /// No description provided for @chatPageSetLockDurationLabel.
  ///
  /// In en, this message translates to:
  /// **'Lock after inactivity'**
  String get chatPageSetLockDurationLabel;

  /// No description provided for @chatPageSetLockOffLabel.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get chatPageSetLockOffLabel;

  /// No description provided for @chatPageSetLockOffExplain.
  ///
  /// In en, this message translates to:
  /// **'Remove PIN and stop auto-lock'**
  String get chatPageSetLockOffExplain;

  /// No description provided for @lockDurationSecs.
  ///
  /// In en, this message translates to:
  /// **'{n} s'**
  String lockDurationSecs(int n);

  /// No description provided for @lockDurationMin.
  ///
  /// In en, this message translates to:
  /// **'{n} m'**
  String lockDurationMin(int n);

  /// No description provided for @chatPageSetLockOldLabel.
  ///
  /// In en, this message translates to:
  /// **'Verify current PIN'**
  String get chatPageSetLockOldLabel;

  /// No description provided for @chatPageSetLockOldRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter current PIN to verify'**
  String get chatPageSetLockOldRequired;

  /// No description provided for @chatPageSetLockSameAsOld.
  ///
  /// In en, this message translates to:
  /// **'New PIN must be different than the current one.'**
  String get chatPageSetLockSameAsOld;

  /// Inline error when submit is tapped with both PIN fields empty and no PIN set
  ///
  /// In en, this message translates to:
  /// **'Enter a new PIN'**
  String get chatPageSetLockPinRequired;

  /// Inline error when the change-PIN dialog is submitted with neither the PIN nor the auto-lock delay modified
  ///
  /// In en, this message translates to:
  /// **'You haven\'t changed PIN settings'**
  String get chatPageSetLockNothingChanged;

  /// Top notice after PIN is set (duration = auto-lock delay, e.g. "5 minutes")
  ///
  /// In en, this message translates to:
  /// **'PIN set. The app will lock itself everytime after inactivity of {duration}.'**
  String chatPageSetLockDone(String duration);

  /// No description provided for @chatPageSetLockCleared.
  ///
  /// In en, this message translates to:
  /// **'PIN cleared. Anyone who has access to this device can visit your space.'**
  String get chatPageSetLockCleared;

  /// No description provided for @chatPageLockClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get chatPageLockClearConfirm;

  /// No description provided for @chatPageMenuExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get chatPageMenuExit;

  /// No description provided for @chatPageEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get chatPageEdit;

  /// No description provided for @chatPageExitTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit DAWN Wallet?'**
  String get chatPageExitTitle;

  /// No description provided for @chatPageExitMessage.
  ///
  /// In en, this message translates to:
  /// **'Exits DAWN Wallet on this device.'**
  String get chatPageExitMessage;

  /// No description provided for @chatPagePassphraseRevealTip.
  ///
  /// In en, this message translates to:
  /// **'Show plain text (auto-hides after 3s)'**
  String get chatPagePassphraseRevealTip;

  /// No description provided for @chatPageMenuLocaleLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get chatPageMenuLocaleLabel;

  /// No description provided for @chatPagePinLabel.
  ///
  /// In en, this message translates to:
  /// **'Lock-screen PIN'**
  String get chatPagePinLabel;

  /// No description provided for @chatPageBurnHeading.
  ///
  /// In en, this message translates to:
  /// **'Burn-after-read'**
  String get chatPageBurnHeading;

  /// No description provided for @chatPageBurnNote.
  ///
  /// In en, this message translates to:
  /// **'Delete new messages automatically once read on a countdown'**
  String get chatPageBurnNote;

  /// No description provided for @burnOptionOff.
  ///
  /// In en, this message translates to:
  /// **'Do not auto-burn'**
  String get burnOptionOff;

  /// No description provided for @burnSubmit.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get burnSubmit;

  /// No description provided for @burnPreviewDelay.
  ///
  /// In en, this message translates to:
  /// **'{duration}'**
  String burnPreviewDelay(String duration);

  /// No description provided for @burnUnitDays.
  ///
  /// In en, this message translates to:
  /// **'{count} d'**
  String burnUnitDays(int count);

  /// No description provided for @burnUnitHours.
  ///
  /// In en, this message translates to:
  /// **'{count} h'**
  String burnUnitHours(int count);

  /// No description provided for @burnUnitMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} m'**
  String burnUnitMinutes(int count);

  /// No description provided for @burnUnitSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count} s'**
  String burnUnitSeconds(int count);

  /// No description provided for @burnAxisOffLabel.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get burnAxisOffLabel;

  /// No description provided for @appPageTitle.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet'**
  String get appPageTitle;

  /// No description provided for @lockPagePinPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter PIN to unlock'**
  String get lockPagePinPrompt;

  /// No description provided for @lockPageLockedSeconds.
  ///
  /// In en, this message translates to:
  /// **'Locked for {seconds}s'**
  String lockPageLockedSeconds(int seconds);

  /// No description provided for @lockPageNoPinSet.
  ///
  /// In en, this message translates to:
  /// **'No PIN set'**
  String get lockPageNoPinSet;

  /// No description provided for @lockPageUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get lockPageUnlock;

  /// No description provided for @lockPageWrongPin.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN'**
  String get lockPageWrongPin;

  /// No description provided for @lockPageTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts, try again in {seconds}s'**
  String lockPageTooManyAttempts(int seconds);

  /// No description provided for @lockPageUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Unlock failed: {error}'**
  String lockPageUnlockFailed(String error);

  /// Hint shown on the lock screen only while frozen after repeated wrong attempts
  ///
  /// In en, this message translates to:
  /// **'Forgot your PIN? You can uninstall and reinstall the app.'**
  String get lockPageForgotPinHint;

  /// No description provided for @assetPageMenuAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get assetPageMenuAbout;

  /// No description provided for @aboutPageTitle.
  ///
  /// In en, this message translates to:
  /// **'About DAWN Wallet'**
  String get aboutPageTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'A new dawn for digital assets: multi-wallets, multi-chains and multi-coins, all in one hand.'**
  String get aboutTagline;

  /// No description provided for @aboutVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersionLabel;

  /// No description provided for @aboutDownloadLabel.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get aboutDownloadLabel;

  /// No description provided for @resetEntrancePinLabel.
  ///
  /// In en, this message translates to:
  /// **'PIN'**
  String get resetEntrancePinLabel;

  /// No description provided for @assetPageRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename wallet'**
  String get assetPageRenameTitle;

  /// No description provided for @assetPageMyAccounts.
  ///
  /// In en, this message translates to:
  /// **'My wallets'**
  String get assetPageMyAccounts;

  /// No description provided for @assetPageAccountsMnemonicHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to switch wallet, long-press to drag & sort'**
  String get assetPageAccountsMnemonicHint;

  /// No description provided for @assetPageNoAccounts.
  ///
  /// In en, this message translates to:
  /// **'No wallet'**
  String get assetPageNoAccounts;

  /// No description provided for @assetPageMoreChainsSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get assetPageMoreChainsSoon;

  /// No description provided for @assetPageTestnetBadge.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get assetPageTestnetBadge;

  /// No description provided for @coinSheetFaucetTitle.
  ///
  /// In en, this message translates to:
  /// **'Request test coins'**
  String get coinSheetFaucetTitle;

  /// No description provided for @coinSheetFaucetButton.
  ///
  /// In en, this message translates to:
  /// **'Test coins'**
  String get coinSheetFaucetButton;

  /// No description provided for @coinSheetFaucetProgressChallenge.
  ///
  /// In en, this message translates to:
  /// **'Fetching challenge…'**
  String get coinSheetFaucetProgressChallenge;

  /// No description provided for @coinSheetFaucetProgressPow.
  ///
  /// In en, this message translates to:
  /// **'Solving proof of work…'**
  String get coinSheetFaucetProgressPow;

  /// No description provided for @coinSheetFaucetProgressPowSlow.
  ///
  /// In en, this message translates to:
  /// **'Solving proof of work (may take tens of seconds)…'**
  String get coinSheetFaucetProgressPowSlow;

  /// No description provided for @coinSheetFaucetProgressClaim.
  ///
  /// In en, this message translates to:
  /// **'Submitting claim…'**
  String get coinSheetFaucetProgressClaim;

  /// No description provided for @coinSheetFaucetProgressCopyAddress.
  ///
  /// In en, this message translates to:
  /// **'Copying receiving address…'**
  String get coinSheetFaucetProgressCopyAddress;

  /// No description provided for @coinSheetFaucetProgressOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Opening faucet page…'**
  String get coinSheetFaucetProgressOpenLink;

  /// No description provided for @coinSheetFaucetQueued.
  ///
  /// In en, this message translates to:
  /// **'Request submitted, check balance to confirm arrival'**
  String get coinSheetFaucetQueued;

  /// No description provided for @coinSheetFaucetCopied.
  ///
  /// In en, this message translates to:
  /// **'Address copied — paste it into the faucet page'**
  String get coinSheetFaucetCopied;

  /// No description provided for @assetPageContractBadge.
  ///
  /// In en, this message translates to:
  /// **'Contract'**
  String get assetPageContractBadge;

  /// No description provided for @assetPageHiddenCoinHint.
  ///
  /// In en, this message translates to:
  /// **'This asset type is hidden.'**
  String get assetPageHiddenCoinHint;

  /// No description provided for @assetPageCoinShown.
  ///
  /// In en, this message translates to:
  /// **'{coin} is shown'**
  String assetPageCoinShown(Object coin);

  /// No description provided for @assetPageCoinHidden.
  ///
  /// In en, this message translates to:
  /// **'{coin} is hidden'**
  String assetPageCoinHidden(Object coin);

  /// No description provided for @wizardWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wizard'**
  String get wizardWelcomeTitle;

  /// No description provided for @wizardWelcomeHint.
  ///
  /// In en, this message translates to:
  /// **'Setup a wallet for your multi-chain assets.'**
  String get wizardWelcomeHint;

  /// No description provided for @wizardBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Create new wallet'**
  String get wizardBackupTitle;

  /// No description provided for @wizardBackupHint.
  ///
  /// In en, this message translates to:
  /// **'Keep it safe and secret! Never lose or leak it!'**
  String get wizardBackupHint;

  /// No description provided for @wizardBackupAck.
  ///
  /// In en, this message translates to:
  /// **'I have kept it safe and secret'**
  String get wizardBackupAck;

  /// No description provided for @wizardConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your mnemonic'**
  String get wizardConfirmTitle;

  /// No description provided for @wizardConfirmHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the mnemonic created on the previous page'**
  String get wizardConfirmHint;

  /// No description provided for @wizardImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import existing wallet'**
  String get wizardImportTitle;

  /// No description provided for @wizardNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Name your wallet'**
  String get wizardNameTitle;

  /// No description provided for @wizardCreateCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get wizardCreateCardTitle;

  /// No description provided for @wizardCreateCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'your new wallet'**
  String get wizardCreateCardSubtitle;

  /// No description provided for @wizardImportCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get wizardImportCardTitle;

  /// No description provided for @wizardImportCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'from existing wallet'**
  String get wizardImportCardSubtitle;

  /// No description provided for @wizardWatchCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Watch address'**
  String get wizardWatchCardTitle;

  /// No description provided for @wizardWatchCardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Track balances & history only'**
  String get wizardWatchCardSubtitle;

  /// No description provided for @wizardWatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a watch address'**
  String get wizardWatchTitle;

  /// No description provided for @wizardWatchAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Public address'**
  String get wizardWatchAddressLabel;

  /// No description provided for @wizardWatchHint.
  ///
  /// In en, this message translates to:
  /// **'EVM (0x), BTC or TON address; balances and history only, no mnemonic or private key'**
  String get wizardWatchHint;

  /// No description provided for @wizardInvalidWatchAddress.
  ///
  /// In en, this message translates to:
  /// **'Unrecognized address. Enter a valid EVM / BTC / TON address.'**
  String get wizardInvalidWatchAddress;

  /// No description provided for @wizardDuplicateWatchAddress.
  ///
  /// In en, this message translates to:
  /// **'This address is already in your watch list'**
  String get wizardDuplicateWatchAddress;

  /// No description provided for @wizardBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get wizardBack;

  /// No description provided for @wizardNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get wizardNext;

  /// No description provided for @wizardDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get wizardDone;

  /// No description provided for @wizardMnemonicLabel.
  ///
  /// In en, this message translates to:
  /// **'Mnemonic or private key'**
  String get wizardMnemonicLabel;

  /// No description provided for @wizardConfirmMnemonicLabel.
  ///
  /// In en, this message translates to:
  /// **'Enter the mnemonic on the previous page'**
  String get wizardConfirmMnemonicLabel;

  /// No description provided for @wizardConfirmMnemonicHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the words on the previous page, in the original order, separated by space or newline'**
  String get wizardConfirmMnemonicHint;

  /// No description provided for @wizardImportHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your 12 or 24-word mnemonic, or your hex or compressed WIF private key'**
  String get wizardImportHint;

  /// No description provided for @wizardAccountNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Wallet name'**
  String get wizardAccountNameLabel;

  /// No description provided for @wizardDefaultAccountName.
  ///
  /// In en, this message translates to:
  /// **'My Wallet'**
  String get wizardDefaultAccountName;

  /// No description provided for @wizardInvalidMnemonic.
  ///
  /// In en, this message translates to:
  /// **'Invalid mnemonic. A valid mnemonic has 12 or 24 words, seperated by space or newline, and it must be in the original order. Please check spelling and word order.'**
  String get wizardInvalidMnemonic;

  /// No description provided for @wizardDuplicateMnemonic.
  ///
  /// In en, this message translates to:
  /// **'A wallet with this mnemonic already exists in the app.'**
  String get wizardDuplicateMnemonic;

  /// No description provided for @wizardMnemonicMismatch.
  ///
  /// In en, this message translates to:
  /// **'Doesn\'t match the generated mnemonic. Please re-check.'**
  String get wizardMnemonicMismatch;

  /// No description provided for @wizardMnemonicFormatTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose wallet type'**
  String get wizardMnemonicFormatTitle;

  /// No description provided for @wizardMnemonicFormatHint.
  ///
  /// In en, this message translates to:
  /// **'The mnemonic you entered is valid for both TON native or BIP39 multi-chain wallet. Their addresses and assets differ completely! Please pick the exact type this wallet came from.'**
  String get wizardMnemonicFormatHint;

  /// No description provided for @wizardMnemonicFormatBip39.
  ///
  /// In en, this message translates to:
  /// **'Multi-chain'**
  String get wizardMnemonicFormatBip39;

  /// No description provided for @wizardMnemonicFormatTon.
  ///
  /// In en, this message translates to:
  /// **'TON native'**
  String get wizardMnemonicFormatTon;

  /// No description provided for @assetPageBtcSegwitLabel.
  ///
  /// In en, this message translates to:
  /// **'SegWit'**
  String get assetPageBtcSegwitLabel;

  /// No description provided for @assetPageBtcLegacyLabel.
  ///
  /// In en, this message translates to:
  /// **'P2PKH'**
  String get assetPageBtcLegacyLabel;

  /// No description provided for @assetPageBtcP2shLabel.
  ///
  /// In en, this message translates to:
  /// **'P2SH'**
  String get assetPageBtcP2shLabel;

  /// No description provided for @assetPageBtcTaprootLabel.
  ///
  /// In en, this message translates to:
  /// **'Taproot'**
  String get assetPageBtcTaprootLabel;

  /// No description provided for @btcSendInvalidAmount.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid BTC amount'**
  String get btcSendInvalidAmount;

  /// No description provided for @btcSendInvalidRecipient.
  ///
  /// In en, this message translates to:
  /// **'Invalid Bitcoin address'**
  String get btcSendInvalidRecipient;

  /// No description provided for @btcSendWrongNetwork.
  ///
  /// In en, this message translates to:
  /// **'This address belongs to a different network (mainnet/testnet)'**
  String get btcSendWrongNetwork;

  /// No description provided for @btcSendInsufficientFunds.
  ///
  /// In en, this message translates to:
  /// **'Insufficient balance (including fee)'**
  String get btcSendInsufficientFunds;

  /// No description provided for @btcSendRejected.
  ///
  /// In en, this message translates to:
  /// **'The node rejected this transaction'**
  String get btcSendRejected;

  /// No description provided for @btcSendNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Network error while preparing the transfer, please retry'**
  String get btcSendNetworkError;

  /// No description provided for @feeTierSlow.
  ///
  /// In en, this message translates to:
  /// **'Slow'**
  String get feeTierSlow;

  /// No description provided for @feeTierNormal.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get feeTierNormal;

  /// No description provided for @feeTierFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get feeTierFast;

  /// No description provided for @feeTierLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get feeTierLow;

  /// No description provided for @feeTierHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get feeTierHigh;

  /// No description provided for @walletErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error, please retry'**
  String get walletErrorNetwork;

  /// No description provided for @walletErrorQuery.
  ///
  /// In en, this message translates to:
  /// **'Failed to fetch data'**
  String get walletErrorQuery;

  /// No description provided for @walletErrorBroadcast.
  ///
  /// In en, this message translates to:
  /// **'Broadcast failed'**
  String get walletErrorBroadcast;

  /// No description provided for @walletErrorRequest.
  ///
  /// In en, this message translates to:
  /// **'Request failed'**
  String get walletErrorRequest;

  /// No description provided for @walletErrorBadAmount.
  ///
  /// In en, this message translates to:
  /// **'Invalid amount'**
  String get walletErrorBadAmount;

  /// No description provided for @assetPageTonBroadcastOk.
  ///
  /// In en, this message translates to:
  /// **'TON transfer broadcast; balance updates after confirmation'**
  String get assetPageTonBroadcastOk;

  /// No description provided for @assetPageTonCommentTitle.
  ///
  /// In en, this message translates to:
  /// **'Comment (Optional)'**
  String get assetPageTonCommentTitle;

  /// No description provided for @assetPageTonCommentHint.
  ///
  /// In en, this message translates to:
  /// **'Plain text or hex payload starting with 0x'**
  String get assetPageTonCommentHint;

  /// No description provided for @assetPageTonV5Label.
  ///
  /// In en, this message translates to:
  /// **'V5'**
  String get assetPageTonV5Label;

  /// No description provided for @assetPageTonV4Label.
  ///
  /// In en, this message translates to:
  /// **'V4'**
  String get assetPageTonV4Label;

  /// No description provided for @assetPageReceive.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get assetPageReceive;

  /// No description provided for @assetPageTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get assetPageTransfer;

  /// No description provided for @assetPageHistory.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get assetPageHistory;

  /// No description provided for @assetPageHistorySoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get assetPageHistorySoon;

  /// No description provided for @coinSheetHistoryUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Unconfirmed'**
  String get coinSheetHistoryUnconfirmed;

  /// No description provided for @coinSheetHistoryFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load — tap to retry'**
  String get coinSheetHistoryFailed;

  /// No description provided for @coinSheetHistoryFee.
  ///
  /// In en, this message translates to:
  /// **'Fee'**
  String get coinSheetHistoryFee;

  /// No description provided for @assetPageSendTabTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get assetPageSendTabTitle;

  /// No description provided for @assetPageScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan address QR code'**
  String get assetPageScanTitle;

  /// No description provided for @assetPageScanCameraOff.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get assetPageScanCameraOff;

  /// No description provided for @assetPageProgressSeqno.
  ///
  /// In en, this message translates to:
  /// **'Reading wallet seqno…'**
  String get assetPageProgressSeqno;

  /// No description provided for @assetPageProgressSigning.
  ///
  /// In en, this message translates to:
  /// **'Signing transaction…'**
  String get assetPageProgressSigning;

  /// No description provided for @assetPageProgressBroadcasting.
  ///
  /// In en, this message translates to:
  /// **'Broadcasting…'**
  String get assetPageProgressBroadcasting;

  /// No description provided for @assetPageProgressConfirming.
  ///
  /// In en, this message translates to:
  /// **'Broadcast ok. Waiting for on-chain confirmation…'**
  String get assetPageProgressConfirming;

  /// No description provided for @assetPageProgressConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed on-chain'**
  String get assetPageProgressConfirmed;

  /// No description provided for @assetPageProgressTrackTimeout.
  ///
  /// In en, this message translates to:
  /// **'Confirmation tracking timed out — check the block explorer later'**
  String get assetPageProgressTrackTimeout;

  /// No description provided for @assetPageProgressTonExecutionFailed.
  ///
  /// In en, this message translates to:
  /// **'Execution failed on-chain (contract rejected or incomplete) — see the block explorer for details'**
  String get assetPageProgressTonExecutionFailed;

  /// No description provided for @assetPageProgressTonUnverified.
  ///
  /// In en, this message translates to:
  /// **'Submitted on-chain; execution result not verified — check the block explorer later'**
  String get assetPageProgressTonUnverified;

  /// No description provided for @assetPageTxReverted.
  ///
  /// In en, this message translates to:
  /// **'Mined, but the transaction failed (reverted)'**
  String get assetPageTxReverted;

  /// No description provided for @assetPageReceiveAddress.
  ///
  /// In en, this message translates to:
  /// **'Receive'**
  String get assetPageReceiveAddress;

  /// No description provided for @assetPageReceiveAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'To target address'**
  String get assetPageReceiveAddressLabel;

  /// No description provided for @assetPagePasteAction.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get assetPagePasteAction;

  /// No description provided for @assetPageScanAction.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get assetPageScanAction;

  /// No description provided for @assetPageSendFromLabel.
  ///
  /// In en, this message translates to:
  /// **'From my address'**
  String get assetPageSendFromLabel;

  /// No description provided for @assetPageCopyAction.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get assetPageCopyAction;

  /// No description provided for @assetPageAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get assetPageAmountLabel;

  /// No description provided for @assetPageSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get assetPageSend;

  /// No description provided for @assetPageSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get assetPageSave;

  /// No description provided for @assetPageBroadcast.
  ///
  /// In en, this message translates to:
  /// **'Broadcast: {hash}'**
  String assetPageBroadcast(String hash);

  /// No description provided for @assetPageTransferFailed.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed: {error}'**
  String assetPageTransferFailed(String error);

  /// No description provided for @assetPageAddCoin.
  ///
  /// In en, this message translates to:
  /// **'Add token'**
  String get assetPageAddCoin;

  /// No description provided for @assetPageAddCoinNote.
  ///
  /// In en, this message translates to:
  /// **'Set the contract address and host chain of the new token'**
  String get assetPageAddCoinNote;

  /// No description provided for @assetPageMenuAddWallet.
  ///
  /// In en, this message translates to:
  /// **'Add wallet'**
  String get assetPageMenuAddWallet;

  /// No description provided for @addCoinChainLabel.
  ///
  /// In en, this message translates to:
  /// **'Block chain'**
  String get addCoinChainLabel;

  /// No description provided for @addCoinContractLabel.
  ///
  /// In en, this message translates to:
  /// **'Contract address'**
  String get addCoinContractLabel;

  /// No description provided for @addCoinJettonAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Jetton master address'**
  String get addCoinJettonAddressLabel;

  /// No description provided for @addCoinSolanaMintLabel.
  ///
  /// In en, this message translates to:
  /// **'SPL mint address'**
  String get addCoinSolanaMintLabel;

  /// No description provided for @addCoinTokenSymbolLabel.
  ///
  /// In en, this message translates to:
  /// **'Token symbol (not stored on-chain, enter manually)'**
  String get addCoinTokenSymbolLabel;

  /// No description provided for @addCoinTokenSymbolRequired.
  ///
  /// In en, this message translates to:
  /// **'Token symbol is required'**
  String get addCoinTokenSymbolRequired;

  /// No description provided for @addCoinInvalidAddress.
  ///
  /// In en, this message translates to:
  /// **'Invalid contract address'**
  String get addCoinInvalidAddress;

  /// No description provided for @addCoinDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This token (chain+contract) already exists'**
  String get addCoinDuplicate;

  /// No description provided for @loadingOpeningWallet.
  ///
  /// In en, this message translates to:
  /// **'Opening wallets…'**
  String get loadingOpeningWallet;

  /// No description provided for @loadingAccounts.
  ///
  /// In en, this message translates to:
  /// **'Loading wallets…'**
  String get loadingAccounts;

  /// No description provided for @startupFailed.
  ///
  /// In en, this message translates to:
  /// **'Startup failed — the local data may be damaged. Try your luck to reload the data, or clear the data for a fresh restart.'**
  String get startupFailed;

  /// No description provided for @startupFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Try your luck'**
  String get startupFailedRetry;

  /// No description provided for @startupFailedClearData.
  ///
  /// In en, this message translates to:
  /// **'Clear data'**
  String get startupFailedClearData;

  /// No description provided for @startupFailedClearDataTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear data?'**
  String get startupFailedClearDataTitle;

  /// No description provided for @startupFailedClearDataMessage.
  ///
  /// In en, this message translates to:
  /// **'Clear all data in the app for a fresh restart, but your previous content will be unrecoverable.'**
  String get startupFailedClearDataMessage;

  /// No description provided for @walletBackupMnemonic.
  ///
  /// In en, this message translates to:
  /// **'Reveal mnemonic'**
  String get walletBackupMnemonic;

  /// No description provided for @walletBackupMnemonicSub.
  ///
  /// In en, this message translates to:
  /// **'View the secret phrase for this wallet'**
  String get walletBackupMnemonicSub;

  /// No description provided for @walletBackupNeedPin.
  ///
  /// In en, this message translates to:
  /// **'Create a PIN for lock screen first — it protects mnemonic access.'**
  String get walletBackupNeedPin;

  /// No description provided for @walletBackupNoPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Reveal without PIN?'**
  String get walletBackupNoPinTitle;

  /// No description provided for @walletSendNoPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Send without PIN?'**
  String get walletSendNoPinTitle;

  /// No description provided for @walletBackupNoPinWarning.
  ///
  /// In en, this message translates to:
  /// **'It\'s dangerous! Strongly recommend setting a lock-screen PIN — otherwise anyone who gets this device can steal your assets. If you choose not to, make sure only you can access this device.'**
  String get walletBackupNoPinWarning;

  /// No description provided for @walletBackupSetupPin.
  ///
  /// In en, this message translates to:
  /// **'Set PIN'**
  String get walletBackupSetupPin;

  /// No description provided for @walletBackupContinueView.
  ///
  /// In en, this message translates to:
  /// **'Reveal'**
  String get walletBackupContinueView;

  /// No description provided for @walletBackupGateTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify PIN'**
  String get walletBackupGateTitle;

  /// No description provided for @walletBackupGateHint.
  ///
  /// In en, this message translates to:
  /// **'Only the owner of this wallet can reveal the mnemonic. Enter your PIN to continue.'**
  String get walletBackupGateHint;

  /// No description provided for @walletBackupRiskTitle.
  ///
  /// In en, this message translates to:
  /// **'Reveal your mnemonic'**
  String get walletBackupRiskTitle;

  /// No description provided for @walletBackupRiskHint.
  ///
  /// In en, this message translates to:
  /// **'Keep it safe and secret! Never lose or leak it.'**
  String get walletBackupRiskHint;

  /// No description provided for @walletBackupShowHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press to show'**
  String get walletBackupShowHint;

  /// No description provided for @walletDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete wallet'**
  String get walletDeleteAction;

  /// No description provided for @walletDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete wallet?'**
  String get walletDeleteConfirmTitle;

  /// No description provided for @walletDeleteConfirmHint.
  ///
  /// In en, this message translates to:
  /// **'This wallet \"{name}\" will be removed from this device. This cannot be undone — make sure you have backed up the mnemonic/private key, otherwise the assets are unrecoverable. Type the wallet name to confirm.'**
  String walletDeleteConfirmHint(Object name);

  /// No description provided for @walletDeleteConfirmHintPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Wallet name'**
  String get walletDeleteConfirmHintPlaceholder;

  /// No description provided for @walletDeleteConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get walletDeleteConfirmButton;

  /// No description provided for @walletDeleteNoPinWarning.
  ///
  /// In en, this message translates to:
  /// **'No lock PIN is set on this device. Once deleted, this wallet cannot be restored on any device; without PIN protection the risk of accidental deletion is higher. Setting a PIN first is strongly recommended.'**
  String get walletDeleteNoPinWarning;

  /// No description provided for @walletDeleteNoPinSetup.
  ///
  /// In en, this message translates to:
  /// **'Set PIN'**
  String get walletDeleteNoPinSetup;

  /// No description provided for @walletDeleteNoPinContinue.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get walletDeleteNoPinContinue;

  /// No description provided for @walletDeleteGateTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify PIN'**
  String get walletDeleteGateTitle;

  /// No description provided for @walletDeleteGateHint.
  ///
  /// In en, this message translates to:
  /// **'Deleting a wallet is a high-risk action. Enter your PIN.'**
  String get walletDeleteGateHint;

  /// No description provided for @walletDeleteDone.
  ///
  /// In en, this message translates to:
  /// **'Wallet deleted'**
  String get walletDeleteDone;

  /// No description provided for @walletBackupSwitchToQr.
  ///
  /// In en, this message translates to:
  /// **'Switch to QR code'**
  String get walletBackupSwitchToQr;

  /// No description provided for @walletBackupSwitchToWords.
  ///
  /// In en, this message translates to:
  /// **'Switch to words'**
  String get walletBackupSwitchToWords;

  /// No description provided for @walletBackupQrShowHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press to show'**
  String get walletBackupQrShowHint;

  /// No description provided for @coinSheetHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet'**
  String get coinSheetHistoryEmpty;

  /// No description provided for @coinSheetHistoryLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get coinSheetHistoryLoadMore;

  /// No description provided for @coinSheetHistorySelf.
  ///
  /// In en, this message translates to:
  /// **'This address'**
  String get coinSheetHistorySelf;

  /// No description provided for @coinSheetFeeLabel.
  ///
  /// In en, this message translates to:
  /// **'Fee'**
  String get coinSheetFeeLabel;

  /// No description provided for @transferContinueSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get transferContinueSend;

  /// No description provided for @sendConfirmPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify PIN'**
  String get sendConfirmPinTitle;

  /// No description provided for @sendConfirmPinHint.
  ///
  /// In en, this message translates to:
  /// **'To protect your assets, please enter your PIN to continue sending.'**
  String get sendConfirmPinHint;

  /// No description provided for @setLockDialogTitleNoPin.
  ///
  /// In en, this message translates to:
  /// **'Create PIN'**
  String get setLockDialogTitleNoPin;

  /// No description provided for @setLockDialogTitleHasPin.
  ///
  /// In en, this message translates to:
  /// **'Update PIN'**
  String get setLockDialogTitleHasPin;

  /// No description provided for @wizardInvalidPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Invalid private key. A valid key must be 64 hex digits or a compressed WIF, no space, non-zero and below the secp256k1 order.'**
  String get wizardInvalidPrivateKey;

  /// No description provided for @wizardDuplicatePrivateKey.
  ///
  /// In en, this message translates to:
  /// **'A wallet with this private key already exists in the app.'**
  String get wizardDuplicatePrivateKey;

  /// No description provided for @walletBackupPrivateKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Reveal your private key'**
  String get walletBackupPrivateKeyTitle;

  /// No description provided for @accountBadgePrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private key'**
  String get accountBadgePrivateKey;

  /// No description provided for @walletBackupPrivateKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Keep it safe and secret! Never lose or leak it.'**
  String get walletBackupPrivateKeyHint;

  /// No description provided for @walletBackupPrivateKeyAction.
  ///
  /// In en, this message translates to:
  /// **'Reveal private key'**
  String get walletBackupPrivateKeyAction;

  /// No description provided for @walletBackupRevealAction.
  ///
  /// In en, this message translates to:
  /// **'Reveal secret'**
  String get walletBackupRevealAction;

  /// No description provided for @wizardUncompressedWif.
  ///
  /// In en, this message translates to:
  /// **'Uncompressed WIF (5/9) is not supported yet. Use a compressed WIF (K/L/c) or a hex private key.'**
  String get wizardUncompressedWif;

  /// No description provided for @coinSheetHistoryCoinbase.
  ///
  /// In en, this message translates to:
  /// **'Mining reward'**
  String get coinSheetHistoryCoinbase;

  /// No description provided for @wizardInputTooLong.
  ///
  /// In en, this message translates to:
  /// **'Input exceeds the 512-character limit. Please check for extra text.'**
  String get wizardInputTooLong;

  /// No description provided for @accountBadgeTonNative.
  ///
  /// In en, this message translates to:
  /// **'TON-native wallet'**
  String get accountBadgeTonNative;

  /// No description provided for @accountBadgeMnemonic.
  ///
  /// In en, this message translates to:
  /// **'Mnemonic wallet'**
  String get accountBadgeMnemonic;

  /// No description provided for @accountBadgeWatchOnly.
  ///
  /// In en, this message translates to:
  /// **'Watch-only wallet'**
  String get accountBadgeWatchOnly;

  /// No description provided for @wizardScanQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get wizardScanQrTitle;

  /// No description provided for @coinSheetTonFeeFixedHint.
  ///
  /// In en, this message translates to:
  /// **'TON network fee is fixed and cannot be adjusted.'**
  String get coinSheetTonFeeFixedHint;

  /// No description provided for @coinSheetSolanaFeeHint.
  ///
  /// In en, this message translates to:
  /// **'Base fee 0.000005 SOL; SPL transfers add a refundable one-time deposit if the recipient has no token account.'**
  String get coinSheetSolanaFeeHint;

  /// No description provided for @coinSheetFeeFallbackNote.
  ///
  /// In en, this message translates to:
  /// **'Market data unavailable, for reference only'**
  String get coinSheetFeeFallbackNote;

  /// No description provided for @transferAmountInsufficient.
  ///
  /// In en, this message translates to:
  /// **'Insufficient\nfunds'**
  String get transferAmountInsufficient;

  /// No description provided for @transferAddressRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a recipient address'**
  String get transferAddressRequired;

  /// No description provided for @transferAddressInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid address'**
  String get transferAddressInvalid;

  /// No description provided for @transferAmountRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount'**
  String get transferAmountRequired;

  /// No description provided for @transferFeeInsufficient.
  ///
  /// In en, this message translates to:
  /// **'Insufficient {coin} for fees'**
  String transferFeeInsufficient(String coin);

  /// No description provided for @coinSheetTonJettonFeeHint.
  ///
  /// In en, this message translates to:
  /// **'Jetton transfers require an upfront TON deposit; the typical cost is ~0.0013 TON to an existing address or ~0.0022 TON to a new one (including wallet deployment). Unused TON is refunded or retained for later use.'**
  String get coinSheetTonJettonFeeHint;

  /// No description provided for @coinSheetFeeUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Updated at {time}'**
  String coinSheetFeeUpdatedAt(String time);

  /// No description provided for @coinSheetBalanceProbing.
  ///
  /// In en, this message translates to:
  /// **'Waiting update'**
  String get coinSheetBalanceProbing;

  /// No description provided for @coinSheetJettonWalletLabel.
  ///
  /// In en, this message translates to:
  /// **'Jetton wallet (for balance lookup, not receiving)'**
  String get coinSheetJettonWalletLabel;

  /// No description provided for @wcTitle.
  ///
  /// In en, this message translates to:
  /// **'WalletConnect'**
  String get wcTitle;

  /// No description provided for @wcScanConnect.
  ///
  /// In en, this message translates to:
  /// **'Scan to connect'**
  String get wcScanConnect;

  /// No description provided for @wcNoSessions.
  ///
  /// In en, this message translates to:
  /// **'No connected dApps'**
  String get wcNoSessions;

  /// No description provided for @wcDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get wcDisconnect;

  /// No description provided for @wcDisconnectHint.
  ///
  /// In en, this message translates to:
  /// **'Disconnecting wallet does not revoke on-chain token approvals'**
  String get wcDisconnectHint;

  /// No description provided for @wcConnectRequest.
  ///
  /// In en, this message translates to:
  /// **'Connection request'**
  String get wcConnectRequest;

  /// No description provided for @wcRequestedChains.
  ///
  /// In en, this message translates to:
  /// **'Requested chains'**
  String get wcRequestedChains;

  /// No description provided for @wcRequestedMethods.
  ///
  /// In en, this message translates to:
  /// **'Requested methods'**
  String get wcRequestedMethods;

  /// No description provided for @wcApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get wcApprove;

  /// No description provided for @wcReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get wcReject;

  /// No description provided for @wcVerifyValid.
  ///
  /// In en, this message translates to:
  /// **'Domain verified'**
  String get wcVerifyValid;

  /// No description provided for @wcVerifyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Domain verification failed — beware of phishing'**
  String get wcVerifyInvalid;

  /// No description provided for @wcVerifyUnknown.
  ///
  /// In en, this message translates to:
  /// **'Domain unverified'**
  String get wcVerifyUnknown;

  /// No description provided for @wcUnsupportedWarn.
  ///
  /// In en, this message translates to:
  /// **'This request includes unsupported chains or methods and will be rejected'**
  String get wcUnsupportedWarn;

  /// No description provided for @wcPairFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed'**
  String get wcPairFailed;

  /// No description provided for @wcAccount.
  ///
  /// In en, this message translates to:
  /// **'Connected Account'**
  String get wcAccount;

  /// No description provided for @wcSignMessageTitle.
  ///
  /// In en, this message translates to:
  /// **'Signature request'**
  String get wcSignMessageTitle;

  /// No description provided for @wcSignTransactionTitle.
  ///
  /// In en, this message translates to:
  /// **'Transaction request'**
  String get wcSignTransactionTitle;

  /// No description provided for @wcMessageLabel.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get wcMessageLabel;

  /// No description provided for @wcToLabel.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get wcToLabel;

  /// No description provided for @wcValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get wcValueLabel;

  /// No description provided for @wcDataLabel.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get wcDataLabel;

  /// No description provided for @wcGasLabel.
  ///
  /// In en, this message translates to:
  /// **'Gas limit'**
  String get wcGasLabel;

  /// No description provided for @wcChainLabel.
  ///
  /// In en, this message translates to:
  /// **'Chain'**
  String get wcChainLabel;

  /// No description provided for @wcContractCreation.
  ///
  /// In en, this message translates to:
  /// **'Contract creation'**
  String get wcContractCreation;

  /// No description provided for @wcRiskTokenApproval.
  ///
  /// In en, this message translates to:
  /// **'Token approval — allows the dApp to spend the approved amount'**
  String get wcRiskTokenApproval;

  /// No description provided for @wcRiskUnlimitedApproval.
  ///
  /// In en, this message translates to:
  /// **'Unlimited token approval — the dApp can spend all of this token'**
  String get wcRiskUnlimitedApproval;

  /// No description provided for @wcRiskSetApprovalForAll.
  ///
  /// In en, this message translates to:
  /// **'Approves all NFTs in this collection'**
  String get wcRiskSetApprovalForAll;

  /// No description provided for @wcRiskContractCall.
  ///
  /// In en, this message translates to:
  /// **'Contract call — verify the dApp domain before approving'**
  String get wcRiskContractCall;

  /// No description provided for @wcRiskContractCreation.
  ///
  /// In en, this message translates to:
  /// **'Creates a new contract'**
  String get wcRiskContractCreation;

  /// No description provided for @wcRiskValueTransfer.
  ///
  /// In en, this message translates to:
  /// **'Transfers native tokens'**
  String get wcRiskValueTransfer;

  /// No description provided for @wcPinConfirm.
  ///
  /// In en, this message translates to:
  /// **'Enter PIN to confirm'**
  String get wcPinConfirm;

  /// No description provided for @wcPinWrong.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN'**
  String get wcPinWrong;

  /// No description provided for @wcSignSuccess.
  ///
  /// In en, this message translates to:
  /// **'Signature sent'**
  String get wcSignSuccess;

  /// No description provided for @wcTxSuccess.
  ///
  /// In en, this message translates to:
  /// **'Transaction broadcast'**
  String get wcTxSuccess;

  /// No description provided for @wcRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Request failed'**
  String get wcRequestFailed;

  /// No description provided for @wcAccountMismatch.
  ///
  /// In en, this message translates to:
  /// **'Requested account does not match'**
  String get wcAccountMismatch;

  /// No description provided for @wcPendingRequest.
  ///
  /// In en, this message translates to:
  /// **'Review pending request'**
  String get wcPendingRequest;

  /// No description provided for @solanaRentBelowMinimum.
  ///
  /// In en, this message translates to:
  /// **'Recipient address is inactive: send at least {min} SOL to meet the rent-exempt minimum (amount will not be topped up automatically)'**
  String solanaRentBelowMinimum(String min);

  /// No description provided for @solanaInsufficientRent.
  ///
  /// In en, this message translates to:
  /// **'Recipient account is below Solana\'s rent-exempt minimum; increase the transfer amount'**
  String get solanaInsufficientRent;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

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

  /// No description provided for @settingsScopeAll.
  ///
  /// In en, this message translates to:
  /// **'Apply to all spaces on this device'**
  String get settingsScopeAll;

  /// No description provided for @settingsScopeAllDone.
  ///
  /// In en, this message translates to:
  /// **'Applied to all spaces on this device'**
  String get settingsScopeAllDone;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @setupPageNeedPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Enter a shared passphrase'**
  String get setupPageNeedPassphrase;

  /// No description provided for @upgradeFrozenTitle.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get upgradeFrozenTitle;

  /// No description provided for @upgradeFrozenBody.
  ///
  /// In en, this message translates to:
  /// **'Your app version {current} is no longer supported, you need at least {min}. Please update to continue.'**
  String upgradeFrozenBody(String min, String current);

  /// No description provided for @upgradeFrozenDownload.
  ///
  /// In en, this message translates to:
  /// **'Download update'**
  String get upgradeFrozenDownload;

  /// No description provided for @upgradeCoolingTitle.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get upgradeCoolingTitle;

  /// No description provided for @upgradeCoolingBody.
  ///
  /// In en, this message translates to:
  /// **'Your app version is old, the newest version {latest} is available for download. Please update at your convenient time.'**
  String upgradeCoolingBody(String latest);

  /// No description provided for @upgradeCoolingDownload.
  ///
  /// In en, this message translates to:
  /// **'Download update'**
  String get upgradeCoolingDownload;

  /// No description provided for @upgradeCoolingLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get upgradeCoolingLater;

  /// No description provided for @wizardJoinPassphraseRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the shared passphrase'**
  String get wizardJoinPassphraseRequired;

  /// No description provided for @wizardStartTitle.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet'**
  String get wizardStartTitle;

  /// No description provided for @wizardDetectTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking server status…'**
  String get wizardDetectTitle;

  /// No description provided for @wizardDetectHint.
  ///
  /// In en, this message translates to:
  /// **'Auto-detects if this is the first device'**
  String get wizardDetectHint;

  /// No description provided for @wizardDetectFailed.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach server — retrying…'**
  String get wizardDetectFailed;

  /// No description provided for @wizardProbeConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to {server}…'**
  String wizardProbeConnecting(String server);

  /// No description provided for @wizardMyNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get wizardMyNameLabel;

  /// No description provided for @wizardNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your name'**
  String get wizardNameRequired;

  /// No description provided for @wizardNameInvalidError.
  ///
  /// In en, this message translates to:
  /// **'Only Chinese/English letters, digits, _ , - and emoji are allowed.'**
  String get wizardNameInvalidError;

  /// No description provided for @wizardNameTooLongError.
  ///
  /// In en, this message translates to:
  /// **'At most {max} characters'**
  String wizardNameTooLongError(int max);

  /// No description provided for @wizardMyGenderLabel.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get wizardMyGenderLabel;

  /// No description provided for @wizardGenderMale.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get wizardGenderMale;

  /// No description provided for @wizardGenderFemale.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get wizardGenderFemale;

  /// No description provided for @wizardGenderRequired.
  ///
  /// In en, this message translates to:
  /// **'Select a gender'**
  String get wizardGenderRequired;

  /// No description provided for @wizardAppBarCreate.
  ///
  /// In en, this message translates to:
  /// **'Create a space'**
  String get wizardAppBarCreate;

  /// No description provided for @wizardAppBarJoin.
  ///
  /// In en, this message translates to:
  /// **'Join a space'**
  String get wizardAppBarJoin;

  /// No description provided for @wizardNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get wizardNext;

  /// No description provided for @wizardBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get wizardBack;

  /// No description provided for @wizardDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get wizardDone;

  /// No description provided for @wizardTitleName.
  ///
  /// In en, this message translates to:
  /// **'About me'**
  String get wizardTitleName;

  /// No description provided for @wizardTitleSpaceKind.
  ///
  /// In en, this message translates to:
  /// **'Space type'**
  String get wizardTitleSpaceKind;

  /// No description provided for @wizardSpaceKindHint.
  ///
  /// In en, this message translates to:
  /// **'How many people will this space have?'**
  String get wizardSpaceKindHint;

  /// No description provided for @wizardSpaceKindDuo.
  ///
  /// In en, this message translates to:
  /// **'Duo space'**
  String get wizardSpaceKindDuo;

  /// No description provided for @wizardSpaceKindDuoDesc.
  ///
  /// In en, this message translates to:
  /// **'For just the two of you, no one else can be added later.'**
  String get wizardSpaceKindDuoDesc;

  /// No description provided for @wizardSpaceKindGroup.
  ///
  /// In en, this message translates to:
  /// **'Group space'**
  String get wizardSpaceKindGroup;

  /// No description provided for @wizardSpaceKindGroupDesc.
  ///
  /// In en, this message translates to:
  /// **'For multiple persons, every member can invite new ones.'**
  String get wizardSpaceKindGroupDesc;

  /// No description provided for @wizardSpaceKindRequired.
  ///
  /// In en, this message translates to:
  /// **'Please choose a space type'**
  String get wizardSpaceKindRequired;

  /// No description provided for @wizardSpaceLimit.
  ///
  /// In en, this message translates to:
  /// **'Space limit reached (server maxSpaces), cannot create'**
  String get wizardSpaceLimit;

  /// No description provided for @wizardTitlePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Set passphrase'**
  String get wizardTitlePassphrase;

  /// No description provided for @wizardJoinPassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify passphrase'**
  String get wizardJoinPassphraseTitle;

  /// No description provided for @wizardEnrollExists.
  ///
  /// In en, this message translates to:
  /// **'This server already has a space (created by another device). Use the Join flow with a one-time authorization code from the other person.'**
  String get wizardEnrollExists;

  /// No description provided for @wizardEnrollGoJoin.
  ///
  /// In en, this message translates to:
  /// **'Use Join flow'**
  String get wizardEnrollGoJoin;

  /// No description provided for @wizardEnrollFailed.
  ///
  /// In en, this message translates to:
  /// **'❌ Enrollment failed: {error}'**
  String wizardEnrollFailed(String error);

  /// No description provided for @wizardPassphraseHint.
  ///
  /// In en, this message translates to:
  /// **'The passphrase is the secret key to access the space, shared by you and {mode, select, duo{your companion} other{your companions}}. Memorize it and never leak it!'**
  String wizardPassphraseHint(String mode);

  /// No description provided for @wizardPassphraseMinLengthHint.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get wizardPassphraseMinLengthHint;

  /// No description provided for @wizardPassphraseTooShort.
  ///
  /// In en, this message translates to:
  /// **'Passphrase must be at least 8 characters'**
  String get wizardPassphraseTooShort;

  /// No description provided for @wizardPassphraseConfirmHint.
  ///
  /// In en, this message translates to:
  /// **'Re-enter passphrase'**
  String get wizardPassphraseConfirmHint;

  /// No description provided for @wizardPassphraseMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passphrases do not match'**
  String get wizardPassphraseMismatch;

  /// No description provided for @wizardJoinPassphraseHint.
  ///
  /// In en, this message translates to:
  /// **'The passphrase is the secret key to access the space, shared by you and {mode, select, duo{your companion} other{your companions}}. Don\'t know it? Ask {mode, select, duo{your companion} other{your companions}}.'**
  String wizardJoinPassphraseHint(String mode);

  /// No description provided for @wizardJoinPassphraseWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong passphrase.'**
  String get wizardJoinPassphraseWrong;

  /// No description provided for @welcomeDialogTitleCreate.
  ///
  /// In en, this message translates to:
  /// **'All set!'**
  String get welcomeDialogTitleCreate;

  /// No description provided for @welcomeDialogTitleJoin.
  ///
  /// In en, this message translates to:
  /// **'All set!'**
  String get welcomeDialogTitleJoin;

  /// No description provided for @welcomeDialogMessage.
  ///
  /// In en, this message translates to:
  /// **'Your space is ready, end-to-end encrypted for total privacy. Enter now and start chatting!'**
  String get welcomeDialogMessage;

  /// No description provided for @welcomeDialogStart.
  ///
  /// In en, this message translates to:
  /// **'Enter DAWN Wallet'**
  String get welcomeDialogStart;

  /// No description provided for @setupPageKeyGenFailed.
  ///
  /// In en, this message translates to:
  /// **'❌ Key generation failed: {error}'**
  String setupPageKeyGenFailed(String error);

  /// No description provided for @setupEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet wizard'**
  String get setupEntryTitle;

  /// No description provided for @setupEntryHint.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet keeps your digital assets in your own hands. Create a new wallet from scratch, or restore an existing one with your recovery phrase.'**
  String get setupEntryHint;

  /// No description provided for @setupEntryCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get setupEntryCreate;

  /// No description provided for @setupEntryJoin.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get setupEntryJoin;

  /// No description provided for @setupEntryDemo.
  ///
  /// In en, this message translates to:
  /// **'Take a look around first'**
  String get setupEntryDemo;

  /// No description provided for @setupEntryLegacyServer.
  ///
  /// In en, this message translates to:
  /// **'Server version too old — please upgrade'**
  String get setupEntryLegacyServer;

  /// No description provided for @setupTokenAppTooOld.
  ///
  /// In en, this message translates to:
  /// **'This app is too old for the server ({code}). Please update the app and try again'**
  String setupTokenAppTooOld(String code);

  /// No description provided for @setupTokenRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests — retry in {seconds}s'**
  String setupTokenRateLimited(String seconds);

  /// No description provided for @setupTokenRateLimitedNoWait.
  ///
  /// In en, this message translates to:
  /// **'Too many requests — try again later (this is not a problem with the authorization code)'**
  String get setupTokenRateLimitedNoWait;

  /// No description provided for @setupTokenTitle.
  ///
  /// In en, this message translates to:
  /// **'Authorization'**
  String get setupTokenTitle;

  /// No description provided for @setupTokenHint.
  ///
  /// In en, this message translates to:
  /// **'Authorize this device to join a space. Valid for one-time use within 24 hours.'**
  String get setupTokenHint;

  /// No description provided for @setupTokenInputHint.
  ///
  /// In en, this message translates to:
  /// **'Authorization code'**
  String get setupTokenInputHint;

  /// No description provided for @setupTokenNeedInput.
  ///
  /// In en, this message translates to:
  /// **'Enter the authorization code'**
  String get setupTokenNeedInput;

  /// No description provided for @setupTokenInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid authorization code'**
  String get setupTokenInvalid;

  /// No description provided for @setupTokenExpired.
  ///
  /// In en, this message translates to:
  /// **'Authorization code expired'**
  String get setupTokenExpired;

  /// No description provided for @setupTokenUsed.
  ///
  /// In en, this message translates to:
  /// **'Authorization code already used'**
  String get setupTokenUsed;

  /// No description provided for @setupTokenSpaceAlreadyAdded.
  ///
  /// In en, this message translates to:
  /// **'This device is already connected to this space and cannot connect again'**
  String get setupTokenSpaceAlreadyAdded;

  /// No description provided for @setupTokenOtherServer.
  ///
  /// In en, this message translates to:
  /// **'the invite link is from {other} but this app is connected to {current}; they cannot work with each other.'**
  String setupTokenOtherServer(String other, String current);

  /// Friendly message when startup initialization (local database / server probe) fails — hides technical details (e.g. SqliteException), auto-retrying
  ///
  /// In en, this message translates to:
  /// **'Initialization failed, retrying…'**
  String get setupPageInitFailed;

  /// No description provided for @startupInitFailed.
  ///
  /// In en, this message translates to:
  /// **'Startup failed — your data is safe, please retry'**
  String get startupInitFailed;

  /// No description provided for @startupInitRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get startupInitRetry;

  /// Escape hatch on the startup-failure page: erase all local data and return to onboarding
  ///
  /// In en, this message translates to:
  /// **'Clear local data & start over'**
  String get startupInitClearData;

  /// No description provided for @startupInitClearDataTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear local data?'**
  String get startupInitClearDataTitle;

  /// No description provided for @startupInitClearDataMessage.
  ///
  /// In en, this message translates to:
  /// **'Erases everything stored on this device — secret spaces, messages, attachments, lock screen code and keys — and returns to setup. Use only when retry keeps failing; this cannot be undone.'**
  String get startupInitClearDataMessage;

  /// No description provided for @startupInitClearedRestart.
  ///
  /// In en, this message translates to:
  /// **'Local data cleared. Fully quit and reopen the app.'**
  String get startupInitClearedRestart;

  /// No description provided for @setupPageScanInvite.
  ///
  /// In en, this message translates to:
  /// **'Scan authorization code QR code'**
  String get setupPageScanInvite;

  /// No description provided for @setupPageScannerHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the authorization code QR code'**
  String get setupPageScannerHint;

  /// No description provided for @setupPageNoEscrow.
  ///
  /// In en, this message translates to:
  /// **'❌ No escrow package for the shared passphrase on the server — set it on the first device first'**
  String get setupPageNoEscrow;

  /// No description provided for @setupPageEscrowFailed.
  ///
  /// In en, this message translates to:
  /// **'❌ Shared passphrase join failed: {error}'**
  String setupPageEscrowFailed(String error);

  /// No description provided for @setupJoinEntranceLimitReached.
  ///
  /// In en, this message translates to:
  /// **'This space has reached the server\'s device limit — no new device can be added.'**
  String get setupJoinEntranceLimitReached;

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

  /// No description provided for @chatPageLocaleSwitched.
  ///
  /// In en, this message translates to:
  /// **'Switched to {label}'**
  String chatPageLocaleSwitched(String label);

  /// No description provided for @chatPageSetLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Create PIN'**
  String get chatPageSetLockTitle;

  /// No description provided for @chatPageSetLockHintNoPin.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet will lock itself everytime after keeping inactive for a while, then you must unlock to enter again.'**
  String get chatPageSetLockHintNoPin;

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
  /// **'Change'**
  String get chatPageSetLockSubmitChange;

  /// No description provided for @chatPageSetLockDurationLabel.
  ///
  /// In en, this message translates to:
  /// **'Lock after inactivity'**
  String get chatPageSetLockDurationLabel;

  /// No description provided for @chatPageSetLockTabChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get chatPageSetLockTabChange;

  /// No description provided for @chatPageSetLockClearButton.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get chatPageSetLockClearButton;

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
  /// **'You haven\'t changed anything'**
  String get chatPageSetLockNothingChanged;

  /// Top notice after PIN is set (duration = auto-lock delay, e.g. "5 minutes")
  ///
  /// In en, this message translates to:
  /// **'PIN set. DAWN Wallet will lock itself everytime after inactivity of {duration}.'**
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

  /// No description provided for @chatPageInviteDialogTitleInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get chatPageInviteDialogTitleInvite;

  /// No description provided for @chatPageInviteDialogTitleAttachSelf.
  ///
  /// In en, this message translates to:
  /// **'Add my new device'**
  String get chatPageInviteDialogTitleAttachSelf;

  /// No description provided for @chatPageInviteDialogTitleReinvite.
  ///
  /// In en, this message translates to:
  /// **'Re-invite'**
  String get chatPageInviteDialogTitleReinvite;

  /// No description provided for @chatPageInviteJoinLink.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get chatPageInviteJoinLink;

  /// No description provided for @chatPageInviteRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get chatPageInviteRegenerate;

  /// No description provided for @chatPageInviteDialogHintAttachSelf.
  ///
  /// In en, this message translates to:
  /// **'Authorize my another device to connect to this space. One-time use, valid for 24 hours.'**
  String get chatPageInviteDialogHintAttachSelf;

  /// No description provided for @chatPageInviteDialogHintInvite.
  ///
  /// In en, this message translates to:
  /// **'Send the authorization code below to whoever you\'re inviting to join this space. One-time use, valid for 24 hours.'**
  String get chatPageInviteDialogHintInvite;

  /// No description provided for @chatPageInviteDialogHintReinvite.
  ///
  /// In en, this message translates to:
  /// **'Send the dedicated authorization code below to “{name}” to join this space again. One-time use, valid for 24 hours.'**
  String chatPageInviteDialogHintReinvite(String name);

  /// No description provided for @chatPageInviteDialogReinviteFallbackName.
  ///
  /// In en, this message translates to:
  /// **'them'**
  String get chatPageInviteDialogReinviteFallbackName;

  /// No description provided for @chatPageInviteLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Invite link copied'**
  String get chatPageInviteLinkCopied;

  /// No description provided for @chatPageInviteCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Authorization code copied'**
  String get chatPageInviteCodeCopied;

  /// No description provided for @chatPageInviteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to create the authorization code: {error}'**
  String chatPageInviteFailed(String error);

  /// No description provided for @chatPageTitleBrand.
  ///
  /// In en, this message translates to:
  /// **'My Wallet'**
  String get chatPageTitleBrand;

  /// No description provided for @chatPageMenuChangePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Change shared passphrase'**
  String get chatPageMenuChangePassphrase;

  /// No description provided for @chatPageMenuMyProfile.
  ///
  /// In en, this message translates to:
  /// **'My profile'**
  String get chatPageMenuMyProfile;

  /// No description provided for @chatPageAvatarUploaded.
  ///
  /// In en, this message translates to:
  /// **'✅ My avatar updated'**
  String get chatPageAvatarUploaded;

  /// No description provided for @chatPageAvatarTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Image too large (max 2MB)'**
  String get chatPageAvatarTooLarge;

  /// No description provided for @chatPageAvatarFailed.
  ///
  /// In en, this message translates to:
  /// **'Avatar upload failed: {error}'**
  String chatPageAvatarFailed(String error);

  /// No description provided for @chatPageNameUnset.
  ///
  /// In en, this message translates to:
  /// **'Unset'**
  String get chatPageNameUnset;

  /// No description provided for @chatPageMenuExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get chatPageMenuExit;

  /// No description provided for @chatPageMsgMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get chatPageMsgMoreActions;

  /// No description provided for @chatPageRenameNameTitle.
  ///
  /// In en, this message translates to:
  /// **'My name'**
  String get chatPageRenameNameTitle;

  /// No description provided for @chatPageRenameNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get chatPageRenameNameLabel;

  /// No description provided for @chatPageGroupNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get chatPageGroupNameTitle;

  /// No description provided for @chatPageGroupNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get chatPageGroupNameLabel;

  /// No description provided for @chatPageGenderLabel.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get chatPageGenderLabel;

  /// No description provided for @chatPageRenameEntranceTitle.
  ///
  /// In en, this message translates to:
  /// **'Current device'**
  String get chatPageRenameEntranceTitle;

  /// No description provided for @chatPageRenameEntranceHint.
  ///
  /// In en, this message translates to:
  /// **'Rename the current device, up to 32 characters'**
  String get chatPageRenameEntranceHint;

  /// No description provided for @chatPageRenameEntranceEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Enter the device name'**
  String get chatPageRenameEntranceEmptyError;

  /// No description provided for @chatPageRenameEntranceInvalidError.
  ///
  /// In en, this message translates to:
  /// **'Only Chinese/English letters, digits, _ and - are allowed'**
  String get chatPageRenameEntranceInvalidError;

  /// No description provided for @chatPageRenameEntranceTooLongError.
  ///
  /// In en, this message translates to:
  /// **'At most {max} characters'**
  String chatPageRenameEntranceTooLongError(int max);

  /// No description provided for @chatPageRenameMyselfEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Enter your name'**
  String get chatPageRenameMyselfEmptyError;

  /// No description provided for @chatPageRenameNameInvalidError.
  ///
  /// In en, this message translates to:
  /// **'Only Chinese/English letters, digits, _ , - and emoji are allowed'**
  String get chatPageRenameNameInvalidError;

  /// No description provided for @chatPageRenameNameTooLongError.
  ///
  /// In en, this message translates to:
  /// **'At most {max} characters'**
  String chatPageRenameNameTooLongError(int max);

  /// No description provided for @chatPageRenameSameAsPeerError.
  ///
  /// In en, this message translates to:
  /// **'Can\'t use the same name as someone else — pick another'**
  String get chatPageRenameSameAsPeerError;

  /// No description provided for @chatPageCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get chatPageCopy;

  /// No description provided for @chatPageCopiedText.
  ///
  /// In en, this message translates to:
  /// **'Copied: {text}'**
  String chatPageCopiedText(String text);

  /// No description provided for @chatPageEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get chatPageEdit;

  /// No description provided for @chatPageRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Rename failed: {error}'**
  String chatPageRenameFailed(String error);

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

  /// No description provided for @chatPageEmailSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get chatPageEmailSubmit;

  /// No description provided for @chatPageRenamingSubmit.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get chatPageRenamingSubmit;

  /// No description provided for @chatPageChangePassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Change passphrase'**
  String get chatPageChangePassphraseTitle;

  /// No description provided for @chatPageChangePassphraseSubmit.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get chatPageChangePassphraseSubmit;

  /// No description provided for @chatPageChangePassphraseOldLabel.
  ///
  /// In en, this message translates to:
  /// **'Current passphrase'**
  String get chatPageChangePassphraseOldLabel;

  /// No description provided for @chatPageChangePassphraseNewLabel.
  ///
  /// In en, this message translates to:
  /// **'New passphrase'**
  String get chatPageChangePassphraseNewLabel;

  /// No description provided for @chatPageChangePassphraseConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm new passphrase'**
  String get chatPageChangePassphraseConfirmLabel;

  /// No description provided for @chatPagePassphraseRevealTip.
  ///
  /// In en, this message translates to:
  /// **'Show plain text (auto-hides after 3s)'**
  String get chatPagePassphraseRevealTip;

  /// No description provided for @chatPageChangePassphraseMismatch.
  ///
  /// In en, this message translates to:
  /// **'New passphrases do not match'**
  String get chatPageChangePassphraseMismatch;

  /// No description provided for @chatPageChangePassphraseSame.
  ///
  /// In en, this message translates to:
  /// **'New passphrase cannot be the same as the current one'**
  String get chatPageChangePassphraseSame;

  /// No description provided for @chatPageChangePassphraseOldRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your current passphrase first'**
  String get chatPageChangePassphraseOldRequired;

  /// No description provided for @chatPageChangePassphraseOldWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong current passphrase'**
  String get chatPageChangePassphraseOldWrong;

  /// No description provided for @chatPageChangePassphraseDone.
  ///
  /// In en, this message translates to:
  /// **'✅ Shared passphrase updated — tell {mode, select, duo{your companion} other{your companions}}; new devices must use the new one'**
  String chatPageChangePassphraseDone(String mode);

  /// No description provided for @chatPageChangePassphraseFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to change passphrase: {error}'**
  String chatPageChangePassphraseFailed(String error);

  /// No description provided for @chatPageEscrowRotatedNotice.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, duo{Your companion} other{Your companions}} reset the shared passphrase — use the new one to create authorization codes or change it'**
  String chatPageEscrowRotatedNotice(String mode);

  /// No description provided for @chatPageMenuLocaleLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get chatPageMenuLocaleLabel;

  /// No description provided for @chatPageMenuAttachmentStorage.
  ///
  /// In en, this message translates to:
  /// **'Attachment storage'**
  String get chatPageMenuAttachmentStorage;

  /// No description provided for @chatPageMenuMoreSettings.
  ///
  /// In en, this message translates to:
  /// **'More settings'**
  String get chatPageMenuMoreSettings;

  /// No description provided for @chatPageMoreSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'More settings'**
  String get chatPageMoreSettingsTitle;

  /// No description provided for @chatPageMoreSettingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Attachment storage'**
  String get chatPageMoreSettingsStorage;

  /// No description provided for @chatPageMoreSettingsTombstone.
  ///
  /// In en, this message translates to:
  /// **'Removed messages'**
  String get chatPageMoreSettingsTombstone;

  /// No description provided for @chatPageAttachmentStorageNote.
  ///
  /// In en, this message translates to:
  /// **'Where are attachments — images, videos, audio, files — stored?'**
  String get chatPageAttachmentStorageNote;

  /// No description provided for @chatPageAttachmentStorageSecured.
  ///
  /// In en, this message translates to:
  /// **'Remote only'**
  String get chatPageAttachmentStorageSecured;

  /// No description provided for @chatPageAttachmentStorageSecuredDesc.
  ///
  /// In en, this message translates to:
  /// **'Downloads and decrypts every time it is opened; no plaintext copy is kept on this device. More private.'**
  String get chatPageAttachmentStorageSecuredDesc;

  /// No description provided for @chatPageAttachmentStorageStored.
  ///
  /// In en, this message translates to:
  /// **'Keep locally'**
  String get chatPageAttachmentStorageStored;

  /// No description provided for @chatPageAttachmentStorageStoredDesc.
  ///
  /// In en, this message translates to:
  /// **'Keeps a plaintext copy after the first download, so you can open it directly on this device. More convenient.'**
  String get chatPageAttachmentStorageStoredDesc;

  /// No description provided for @chatPageAttachmentStorageSubmit.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get chatPageAttachmentStorageSubmit;

  /// No description provided for @chatPageAttachmentStorageWarnClear.
  ///
  /// In en, this message translates to:
  /// **'Switching to “Remote only” immediately deletes locally stored attachments'**
  String get chatPageAttachmentStorageWarnClear;

  /// No description provided for @chatPageMenuStyleLabel.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get chatPageMenuStyleLabel;

  /// No description provided for @chatPageUiStylePlain.
  ///
  /// In en, this message translates to:
  /// **'Plain'**
  String get chatPageUiStylePlain;

  /// No description provided for @chatPageUiStylePlainDesc.
  ///
  /// In en, this message translates to:
  /// **'Light pink solid background, clean and calm'**
  String get chatPageUiStylePlainDesc;

  /// No description provided for @chatPageUiStyleGradient.
  ///
  /// In en, this message translates to:
  /// **'Gradient'**
  String get chatPageUiStyleGradient;

  /// No description provided for @chatPageUiStyleGradientDesc.
  ///
  /// In en, this message translates to:
  /// **'Pink-blue gradient in the brand colors'**
  String get chatPageUiStyleGradientDesc;

  /// No description provided for @chatPageMenuBurnLabel.
  ///
  /// In en, this message translates to:
  /// **'Burn-after-read'**
  String get chatPageMenuBurnLabel;

  /// No description provided for @chatPageMenuEntranceList.
  ///
  /// In en, this message translates to:
  /// **'My devices'**
  String get chatPageMenuEntranceList;

  /// No description provided for @wizardJoinInviteHint.
  ///
  /// In en, this message translates to:
  /// **'Invited by “{name}”'**
  String wizardJoinInviteHint(String name, int count);

  /// No description provided for @wizardJoinInviteHintNoName.
  ///
  /// In en, this message translates to:
  /// **'Invited to join a space'**
  String wizardJoinInviteHintNoName(int count);

  /// No description provided for @wizardJoinAttachHint.
  ///
  /// In en, this message translates to:
  /// **'Add a new device of “{name}”'**
  String wizardJoinAttachHint(String name);

  /// No description provided for @wizardJoinReinviteHint.
  ///
  /// In en, this message translates to:
  /// **'Invited by “{name}” to add a new device of “{target}”'**
  String wizardJoinReinviteHint(String name, String target);

  /// No description provided for @wizardJoinReinviteHintNoName.
  ///
  /// In en, this message translates to:
  /// **'Invited to add a new device of “{target}”'**
  String wizardJoinReinviteHintNoName(String target);

  /// No description provided for @chatPageMembersTitle.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, duo{My companion} group{Group companions} other{My space}}'**
  String chatPageMembersTitle(String mode);

  /// No description provided for @chatPageMembersUnnamed.
  ///
  /// In en, this message translates to:
  /// **'Unnamed'**
  String get chatPageMembersUnnamed;

  /// No description provided for @chatPageMembersInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get chatPageMembersInvite;

  /// No description provided for @chatPageMembersReinvite.
  ///
  /// In en, this message translates to:
  /// **'Re-invite'**
  String get chatPageMembersReinvite;

  /// No description provided for @chatPageMemberProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Group companion'**
  String get chatPageMemberProfileTitle;

  /// No description provided for @chatPageReinvitePassphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify passphrase'**
  String get chatPageReinvitePassphraseTitle;

  /// No description provided for @chatPageReinvitePassphraseHint.
  ///
  /// In en, this message translates to:
  /// **'After verification you can re-invite “{name}”'**
  String chatPageReinvitePassphraseHint(String name);

  /// No description provided for @chatPagePassphraseFieldHint.
  ///
  /// In en, this message translates to:
  /// **'Shared passphrase'**
  String get chatPagePassphraseFieldHint;

  /// No description provided for @chatPagePassphraseVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get chatPagePassphraseVerify;

  /// No description provided for @chatPagePassphraseWrong.
  ///
  /// In en, this message translates to:
  /// **'Incorrect passphrase'**
  String get chatPagePassphraseWrong;

  /// No description provided for @chatPagePassphraseEmpty.
  ///
  /// In en, this message translates to:
  /// **'Enter the shared passphrase'**
  String get chatPagePassphraseEmpty;

  /// No description provided for @chatPagePassphraseVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Verification failed, please try again'**
  String get chatPagePassphraseVerifyFailed;

  /// No description provided for @chatPageMembersInviteNew.
  ///
  /// In en, this message translates to:
  /// **'Invite a new companion'**
  String get chatPageMembersInviteNew;

  /// No description provided for @chatPageMembersFullWithMax.
  ///
  /// In en, this message translates to:
  /// **'Space is full ({current}/{max})'**
  String chatPageMembersFullWithMax(int current, int max);

  /// No description provided for @chatPageEntranceListFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load device list.'**
  String get chatPageEntranceListFailed;

  /// No description provided for @chatPageEntranceScopeHint.
  ///
  /// In en, this message translates to:
  /// **'You can connect multiple devices to this space.'**
  String get chatPageEntranceScopeHint;

  /// No description provided for @chatPageEntranceName.
  ///
  /// In en, this message translates to:
  /// **'Current device name'**
  String get chatPageEntranceName;

  /// No description provided for @chatPageEntranceListNew.
  ///
  /// In en, this message translates to:
  /// **'Add my new device'**
  String get chatPageEntranceListNew;

  /// No description provided for @chatPagePinLabel.
  ///
  /// In en, this message translates to:
  /// **'PIN'**
  String get chatPagePinLabel;

  /// No description provided for @chatPagePinMenuValue.
  ///
  /// In en, this message translates to:
  /// **'{duration}'**
  String chatPagePinMenuValue(String duration);

  /// No description provided for @chatPageNotifyLabel.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get chatPageNotifyLabel;

  /// No description provided for @chatPageNotifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get chatPageNotifyTitle;

  /// No description provided for @chatPageNotifyHint.
  ///
  /// In en, this message translates to:
  /// **'If you have new messages and haven\'t been online for a while, a notification will be sent to your email address.'**
  String get chatPageNotifyHint;

  /// No description provided for @chatPageNotifyEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get chatPageNotifyEmailLabel;

  /// No description provided for @chatPageNotifyEmptyError.
  ///
  /// In en, this message translates to:
  /// **'Enter an email address first'**
  String get chatPageNotifyEmptyError;

  /// No description provided for @chatPageNotifyInvalidError.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like an email address'**
  String get chatPageNotifyInvalidError;

  /// No description provided for @chatPageNotifyOnValue.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get chatPageNotifyOnValue;

  /// No description provided for @chatPageNotifyPendingValue.
  ///
  /// In en, this message translates to:
  /// **'Waiting confirm'**
  String get chatPageNotifyPendingValue;

  /// No description provided for @chatPageNotifyOffValue.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get chatPageNotifyOffValue;

  /// No description provided for @chatPageNotifyStatePending.
  ///
  /// In en, this message translates to:
  /// **'A confirmation email is on its way. Please check your email and open the link in it to allowzba email alerts.'**
  String get chatPageNotifyStatePending;

  /// No description provided for @chatPageNotifySent.
  ///
  /// In en, this message translates to:
  /// **'Confirmation sent to {email}. Open the link in it to turn alerts on.'**
  String chatPageNotifySent(String email);

  /// No description provided for @chatPageNotifyDone.
  ///
  /// In en, this message translates to:
  /// **'On. We\'ll email {email} when you have new messages and haven\'t been online for a while.'**
  String chatPageNotifyDone(String email);

  /// No description provided for @chatPageNotifyRemoved.
  ///
  /// In en, this message translates to:
  /// **'Email alerts turned off.'**
  String get chatPageNotifyRemoved;

  /// No description provided for @chatPageNotifyStop.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get chatPageNotifyStop;

  /// No description provided for @chatPageNotifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save: {error}'**
  String chatPageNotifyFailed(String error);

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

  /// No description provided for @chatPageTombstoneHeading.
  ///
  /// In en, this message translates to:
  /// **'Removed messages'**
  String get chatPageTombstoneHeading;

  /// No description provided for @chatPageTombstoneNote.
  ///
  /// In en, this message translates to:
  /// **'How deleted/burned/recalled messages appear?'**
  String get chatPageTombstoneNote;

  /// No description provided for @chatPageTombstoneKeep.
  ///
  /// In en, this message translates to:
  /// **'Show metadata'**
  String get chatPageTombstoneKeep;

  /// No description provided for @chatPageTombstoneKeepDesc.
  ///
  /// In en, this message translates to:
  /// **'Show a time and status bar without content, message flow unbroken'**
  String get chatPageTombstoneKeepDesc;

  /// No description provided for @chatPageTombstoneHide.
  ///
  /// In en, this message translates to:
  /// **'Hide completely'**
  String get chatPageTombstoneHide;

  /// No description provided for @chatPageTombstoneHideDesc.
  ///
  /// In en, this message translates to:
  /// **'Disappear from the message flow entirely, leave no trace'**
  String get chatPageTombstoneHideDesc;

  /// No description provided for @chatPageTombstoneSubmit.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get chatPageTombstoneSubmit;

  /// No description provided for @chatPageBurnFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to set burn-after'**
  String get chatPageBurnFailed;

  /// No description provided for @chatPageBurnAllOff.
  ///
  /// In en, this message translates to:
  /// **'Burn-after-read is disabled for new messages'**
  String get chatPageBurnAllOff;

  /// No description provided for @chatPageBurnAllAfter.
  ///
  /// In en, this message translates to:
  /// **'New messages will be burn after {duration}'**
  String chatPageBurnAllAfter(String duration);

  /// No description provided for @chatPageBurnOneOff.
  ///
  /// In en, this message translates to:
  /// **'Burn-after is disabled on this message'**
  String get chatPageBurnOneOff;

  /// No description provided for @chatPageBurnOneAfter.
  ///
  /// In en, this message translates to:
  /// **'This message will be burn after {duration}'**
  String chatPageBurnOneAfter(String duration);

  /// No description provided for @chatPageActionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete now'**
  String get chatPageActionDelete;

  /// No description provided for @chatPageActionRecall.
  ///
  /// In en, this message translates to:
  /// **'Recall'**
  String get chatPageActionRecall;

  /// No description provided for @chatPageRecallConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Recall message?'**
  String get chatPageRecallConfirmTitle;

  /// No description provided for @chatPageRecallConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Once recalled, your companion will never receive it. This cannot be undone.'**
  String get chatPageRecallConfirmBody;

  /// No description provided for @chatPageRecallConfirmOk.
  ///
  /// In en, this message translates to:
  /// **'Recall'**
  String get chatPageRecallConfirmOk;

  /// No description provided for @chatPageRecallBlocked.
  ///
  /// In en, this message translates to:
  /// **'Already delivered, can\'t recall'**
  String get chatPageRecallBlocked;

  /// No description provided for @chatPageRecallFailed.
  ///
  /// In en, this message translates to:
  /// **'Recall failed, try again later'**
  String get chatPageRecallFailed;

  /// No description provided for @chatPageQuoteGoneNotice.
  ///
  /// In en, this message translates to:
  /// **'The quoted message is no longer available'**
  String get chatPageQuoteGoneNotice;

  /// No description provided for @chatPageActionQuote.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get chatPageActionQuote;

  /// No description provided for @chatPageActionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get chatPageActionSave;

  /// No description provided for @chatPageAttachmentSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get chatPageAttachmentSaved;

  /// No description provided for @chatPageFileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String chatPageFileSaveFailed(Object error);

  /// No description provided for @chatPageActionBurn.
  ///
  /// In en, this message translates to:
  /// **'Burn after'**
  String get chatPageActionBurn;

  /// No description provided for @chatPageDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete message?'**
  String get chatPageDeleteConfirmTitle;

  /// No description provided for @chatPageDeleteConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Removed only on this device (the others aren\'t affected), and it can\'t be undone. Delete?'**
  String get chatPageDeleteConfirmMessage;

  /// No description provided for @chatPageDeleteCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get chatPageDeleteCancel;

  /// No description provided for @chatPageDeleteConfirmOk.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get chatPageDeleteConfirmOk;

  /// No description provided for @chatPagePasteSendImageTitle.
  ///
  /// In en, this message translates to:
  /// **'Send this image?'**
  String get chatPagePasteSendImageTitle;

  /// No description provided for @chatPagePasteSendVideoTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one {Send this video?} other {Send these {count} videos?}}'**
  String chatPagePasteSendVideoTitle(int count);

  /// No description provided for @chatPagePasteSendAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one {Send this audio?} other {Send these {count} audio files?}}'**
  String chatPagePasteSendAudioTitle(int count);

  /// No description provided for @chatPagePasteSendFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one {Send this file?} other {Send these {count} files?}}'**
  String chatPagePasteSendFilesTitle(int count);

  /// No description provided for @chatPagePasteEmpty.
  ///
  /// In en, this message translates to:
  /// **'Clipboard is empty'**
  String get chatPagePasteEmpty;

  /// No description provided for @chatPageSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Send failed: {error}'**
  String chatPageSendFailed(String error);

  /// No description provided for @chatPageMsgFailedTap.
  ///
  /// In en, this message translates to:
  /// **'Tap to resend'**
  String get chatPageMsgFailedTap;

  /// No description provided for @chatPageMsgsUnsent.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync… {count} unsent, will retry when back online'**
  String chatPageMsgsUnsent(int count);

  /// No description provided for @chatPageEntranceUnrecognized.
  ///
  /// In en, this message translates to:
  /// **'This device is not recognized by the server. Local messages only, no sync.'**
  String get chatPageEntranceUnrecognized;

  /// No description provided for @chatPageMsgsSyncing.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync… Service temporarily unavailable, local messages only'**
  String get chatPageMsgsSyncing;

  /// No description provided for @chatPageMsgResending.
  ///
  /// In en, this message translates to:
  /// **'Resending…'**
  String get chatPageMsgResending;

  /// No description provided for @chatPageMsgSpeedingUp.
  ///
  /// In en, this message translates to:
  /// **'Speeding up…'**
  String get chatPageMsgSpeedingUp;

  /// No description provided for @chatPageVoiceStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Recording start failed: {error}'**
  String chatPageVoiceStartFailed(String error);

  /// No description provided for @chatPageVoiceFailed.
  ///
  /// In en, this message translates to:
  /// **'Recording failed: {error}'**
  String chatPageVoiceFailed(String error);

  /// No description provided for @chatPageVoicePermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission denied. Please enable it in system settings.'**
  String get chatPageVoicePermissionDenied;

  /// No description provided for @chatPageVoiceEmpty.
  ///
  /// In en, this message translates to:
  /// **'Recording was empty and was discarded.'**
  String get chatPageVoiceEmpty;

  /// No description provided for @chatPageLongPressToRecord.
  ///
  /// In en, this message translates to:
  /// **'Tap or long-press to record'**
  String get chatPageLongPressToRecord;

  /// No description provided for @chatPageTapToStopRecord.
  ///
  /// In en, this message translates to:
  /// **'Tap to stop recording'**
  String get chatPageTapToStopRecord;

  /// No description provided for @chatPageLongPressToTranscribe.
  ///
  /// In en, this message translates to:
  /// **'Long press to text'**
  String get chatPageLongPressToTranscribe;

  /// No description provided for @chatPageInputHint.
  ///
  /// In en, this message translates to:
  /// **'Type a message…'**
  String get chatPageInputHint;

  /// No description provided for @chatPageAudioMetaMissing.
  ///
  /// In en, this message translates to:
  /// **'Audio metadata missing'**
  String get chatPageAudioMetaMissing;

  /// No description provided for @chatPageAudioPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Audio playback failed: {error}'**
  String chatPageAudioPlayFailed(String error);

  /// No description provided for @chatPageAttachEmoji.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get chatPageAttachEmoji;

  /// No description provided for @chatPageAttachPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get chatPageAttachPaste;

  /// No description provided for @chatPageAttachPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get chatPageAttachPhoto;

  /// No description provided for @chatPageAttachGalleryImage.
  ///
  /// In en, this message translates to:
  /// **'Gallery image'**
  String get chatPageAttachGalleryImage;

  /// No description provided for @chatPageAttachVideoCamera.
  ///
  /// In en, this message translates to:
  /// **'Record video'**
  String get chatPageAttachVideoCamera;

  /// No description provided for @chatPageAttachVideoGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery video'**
  String get chatPageAttachVideoGallery;

  /// No description provided for @chatPageAttachAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Audio file'**
  String get chatPageAttachAudioFile;

  /// No description provided for @chatPageAttachAnyFile.
  ///
  /// In en, this message translates to:
  /// **'Any file'**
  String get chatPageAttachAnyFile;

  /// No description provided for @chatPageAttachScreenshot.
  ///
  /// In en, this message translates to:
  /// **'Screenshot'**
  String get chatPageAttachScreenshot;

  /// No description provided for @chatPageVoiceLabel.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get chatPageVoiceLabel;

  /// No description provided for @voiceTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing…'**
  String get voiceTranscribing;

  /// No description provided for @voiceTranscriptRetry.
  ///
  /// In en, this message translates to:
  /// **'Transcription failed, tap to retry'**
  String get voiceTranscriptRetry;

  /// No description provided for @voiceTranscriptStale.
  ///
  /// In en, this message translates to:
  /// **'Re-transcribe available'**
  String get voiceTranscriptStale;

  /// No description provided for @voiceTranscriptManual.
  ///
  /// In en, this message translates to:
  /// **'Tap to transcribe'**
  String get voiceTranscriptManual;

  /// No description provided for @voiceTranscriptLegacyAudio.
  ///
  /// In en, this message translates to:
  /// **'Legacy voice messages (m4a) can\'t be transcribed — only new recordings can'**
  String get voiceTranscriptLegacyAudio;

  /// No description provided for @voiceTranscriptFailed.
  ///
  /// In en, this message translates to:
  /// **'Transcription failed: {error}'**
  String voiceTranscriptFailed(String error);

  /// No description provided for @voiceTranscriptNoText.
  ///
  /// In en, this message translates to:
  /// **'No speech recognized'**
  String get voiceTranscriptNoText;

  /// No description provided for @voiceTranscriptSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice transcription'**
  String get voiceTranscriptSheetTitle;

  /// No description provided for @voiceTranscriptOptionsLink.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get voiceTranscriptOptionsLink;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @chatPageMenuVoiceTranscriptAuth.
  ///
  /// In en, this message translates to:
  /// **'Voice transcription'**
  String get chatPageMenuVoiceTranscriptAuth;

  /// No description provided for @voiceTranscriptAuthNote.
  ///
  /// In en, this message translates to:
  /// **'how to transcribe voice messages?'**
  String get voiceTranscriptAuthNote;

  /// No description provided for @voiceTranscriptAuthLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get voiceTranscriptAuthLocal;

  /// No description provided for @voiceTranscriptAuthLocalDesc.
  ///
  /// In en, this message translates to:
  /// **'Runs entirely on this device — audio never leaves it'**
  String get voiceTranscriptAuthLocalDesc;

  /// No description provided for @voiceTranscriptAuthServer.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get voiceTranscriptAuthServer;

  /// No description provided for @voiceTranscriptAuthServerDesc.
  ///
  /// In en, this message translates to:
  /// **'Voice messages are sent to our cloud server, and deleted immediately after transcribing'**
  String get voiceTranscriptAuthServerDesc;

  /// No description provided for @voiceTranscriptServerFailed.
  ///
  /// In en, this message translates to:
  /// **'Remote transcription failed: {error}'**
  String voiceTranscriptServerFailed(String error);

  /// No description provided for @voiceTranscriptServerDisabled.
  ///
  /// In en, this message translates to:
  /// **'Remote transcription isn\'t enabled — used the local model instead'**
  String get voiceTranscriptServerDisabled;

  /// No description provided for @voiceTranscriptGroupEngine.
  ///
  /// In en, this message translates to:
  /// **'Where to transcribe'**
  String get voiceTranscriptGroupEngine;

  /// No description provided for @voiceTranscriptTimingLabel.
  ///
  /// In en, this message translates to:
  /// **'When to transcribe'**
  String get voiceTranscriptTimingLabel;

  /// No description provided for @voiceTranscriptEngineLocalShort.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get voiceTranscriptEngineLocalShort;

  /// No description provided for @voiceTranscriptEngineServerShort.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get voiceTranscriptEngineServerShort;

  /// No description provided for @voiceTranscriptAutoOn.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get voiceTranscriptAutoOn;

  /// No description provided for @voiceTranscriptAutoOff.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get voiceTranscriptAutoOff;

  /// No description provided for @voiceTranscriptAutoModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Voice messages are transcribed automatically when they arrive'**
  String get voiceTranscriptAutoModeDesc;

  /// No description provided for @voiceTranscriptManualModeDesc.
  ///
  /// In en, this message translates to:
  /// **'You manually choose which voice messages to transcribe'**
  String get voiceTranscriptManualModeDesc;

  /// No description provided for @voiceTranscriptMenuTranscribe.
  ///
  /// In en, this message translates to:
  /// **'Transcribe'**
  String get voiceTranscriptMenuTranscribe;

  /// No description provided for @voiceTranscriptPreparing.
  ///
  /// In en, this message translates to:
  /// **'Installing voice model on first use'**
  String get voiceTranscriptPreparing;

  /// No description provided for @voiceTranscriptPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to install voice model: {error}'**
  String voiceTranscriptPrepareFailed(String error);

  /// No description provided for @chatPageAttachmentMetaMissing.
  ///
  /// In en, this message translates to:
  /// **'Attachment metadata missing'**
  String get chatPageAttachmentMetaMissing;

  /// No description provided for @chatPageAttachmentUnusable.
  ///
  /// In en, this message translates to:
  /// **'Attachment unavailable'**
  String get chatPageAttachmentUnusable;

  /// No description provided for @chatPageAttachmentRetry.
  ///
  /// In en, this message translates to:
  /// **'Tap to retry'**
  String get chatPageAttachmentRetry;

  /// No description provided for @chatPageSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved: {path}'**
  String chatPageSaved(String path);

  /// No description provided for @chatPageDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {error}'**
  String chatPageDownloadFailed(String error);

  /// No description provided for @chatPageAttachmentTapToDownload.
  ///
  /// In en, this message translates to:
  /// **'Not on this device — tap to download again'**
  String get chatPageAttachmentTapToDownload;

  /// No description provided for @chatPageVideoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Video failed to load — tap to retry'**
  String get chatPageVideoLoadFailed;

  /// No description provided for @chatPageVideoUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'This device can\'t play video — tap to save it'**
  String get chatPageVideoUnsupportedPlatform;

  /// No description provided for @chatPageFileOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open file: {error}'**
  String chatPageFileOpenFailed(String error);

  /// No description provided for @chatPageEntranceRevoked.
  ///
  /// In en, this message translates to:
  /// **'Device revoked — local data cleared, please set up again'**
  String get chatPageEntranceRevoked;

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

  /// No description provided for @lockPageTitle.
  ///
  /// In en, this message translates to:
  /// **'My Wallet'**
  String get lockPageTitle;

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
  /// **'No PIN set (lock screen activates only with a PIN)'**
  String get lockPageNoPinSet;

  /// No description provided for @lockPageUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get lockPageUnlock;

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

  /// Hint shown on the lock screen only while frozen after repeated wrong attempts: the recovery path when the PIN is forgotten (reinstall + rejoin with an invite code and the shared passphrase)
  ///
  /// In en, this message translates to:
  /// **'Forgot your PIN? You can uninstall and reinstall the app, then rejoin your spaces with an invite code and the shared passphrase.'**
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

  /// No description provided for @aboutIntro.
  ///
  /// In en, this message translates to:
  /// **'DAWN Wallet is a minimal home for your digital assets. Everything stays under your control —- your keys, your coins, no account, no trace.'**
  String get aboutIntro;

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

  /// No description provided for @aboutServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get aboutServerLabel;

  /// No description provided for @aboutServerDevNote.
  ///
  /// In en, this message translates to:
  /// **'Development address for debugging only'**
  String get aboutServerDevNote;

  /// No description provided for @aboutRouteLabel.
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get aboutRouteLabel;

  /// No description provided for @aboutRouteProbing.
  ///
  /// In en, this message translates to:
  /// **'Selecting route…'**
  String get aboutRouteProbing;

  /// No description provided for @aboutRouteUnreachable.
  ///
  /// In en, this message translates to:
  /// **'No reachable entry yet'**
  String get aboutRouteUnreachable;

  /// No description provided for @aboutLastSwitchLabel.
  ///
  /// In en, this message translates to:
  /// **'Last switch'**
  String get aboutLastSwitchLabel;

  /// No description provided for @aboutStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get aboutStatusLabel;

  /// No description provided for @aboutStatusChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get aboutStatusChecking;

  /// No description provided for @aboutStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get aboutStatusConnected;

  /// No description provided for @aboutStatusUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Unreachable'**
  String get aboutStatusUnreachable;

  /// No description provided for @aboutDnsPoisonLabel.
  ///
  /// In en, this message translates to:
  /// **'DNS poisoning'**
  String get aboutDnsPoisonLabel;

  /// No description provided for @aboutDnsPoisonValue.
  ///
  /// In en, this message translates to:
  /// **'{host} hijacked to {ip}'**
  String aboutDnsPoisonValue(String host, String ip);

  /// No description provided for @aboutDnsPoisonUnknownIp.
  ///
  /// In en, this message translates to:
  /// **'unknown'**
  String get aboutDnsPoisonUnknownIp;

  /// No description provided for @aboutDnsPoisonNote.
  ///
  /// In en, this message translates to:
  /// **'Your network is hijacking DNS resolution for this domain (the fake address is shown above); the connection was automatically repaired via encrypted DNS (DoH) and the incident was reported to the server. The real address is protected and not shown'**
  String get aboutDnsPoisonNote;

  /// No description provided for @advancedMenuTitle.
  ///
  /// In en, this message translates to:
  /// **'Advanced security'**
  String get advancedMenuTitle;

  /// No description provided for @advancedDestroyEntrance.
  ///
  /// In en, this message translates to:
  /// **'Unbind this device'**
  String get advancedDestroyEntrance;

  /// No description provided for @advancedClearMessages.
  ///
  /// In en, this message translates to:
  /// **'Delete all messages'**
  String get advancedClearMessages;

  /// No description provided for @clearMessagesMessage.
  ///
  /// In en, this message translates to:
  /// **'Deletes all messages and attachments saved in the current device. The device stays usable and will keep receiving new messages. Other devices are unaffected.'**
  String get clearMessagesMessage;

  /// No description provided for @clearMessagesConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get clearMessagesConfirm;

  /// No description provided for @clearMessagesDone.
  ///
  /// In en, this message translates to:
  /// **'All messages deleted.'**
  String get clearMessagesDone;

  /// No description provided for @clearMessagesFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed: {error}'**
  String clearMessagesFailed(String error);

  /// No description provided for @leaveSpaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Unbind this device?'**
  String get leaveSpaceTitle;

  /// No description provided for @leaveSpaceMessage.
  ///
  /// In en, this message translates to:
  /// **'Unbinding erases all local data for the current space, and this device will no longer be able to access this space. This cannot be undone!'**
  String get leaveSpaceMessage;

  /// No description provided for @resetEntranceNameLabel.
  ///
  /// In en, this message translates to:
  /// **'{name}'**
  String resetEntranceNameLabel(String name);

  /// No description provided for @resetEntranceNameHint.
  ///
  /// In en, this message translates to:
  /// **'Type the current device name “{name}”'**
  String resetEntranceNameHint(String name);

  /// No description provided for @resetEntranceNameMismatch.
  ///
  /// In en, this message translates to:
  /// **'Enter the correct device name to confirm'**
  String get resetEntranceNameMismatch;

  /// No description provided for @resetEntranceConfirmWord.
  ///
  /// In en, this message translates to:
  /// **'RESET'**
  String get resetEntranceConfirmWord;

  /// No description provided for @resetEntrancePinLabel.
  ///
  /// In en, this message translates to:
  /// **'PIN'**
  String get resetEntrancePinLabel;

  /// No description provided for @resetEntrancePinHint.
  ///
  /// In en, this message translates to:
  /// **'Enter PIN to proceed'**
  String get resetEntrancePinHint;

  /// No description provided for @resetEntranceServerResidualHint.
  ///
  /// In en, this message translates to:
  /// **'⚠️ Local data erased, but retiring it on the server failed; the others may still see this device'**
  String get resetEntranceServerResidualHint;

  /// No description provided for @spaceListHint.
  ///
  /// In en, this message translates to:
  /// **'Tap another space to switch to it'**
  String get spaceListHint;

  /// No description provided for @spaceListTitle.
  ///
  /// In en, this message translates to:
  /// **'My Wallets'**
  String get spaceListTitle;

  /// No description provided for @spaceListEmpty.
  ///
  /// In en, this message translates to:
  /// **'No spaces joined yet'**
  String get spaceListEmpty;

  /// No description provided for @spaceListAdd.
  ///
  /// In en, this message translates to:
  /// **'Add another space'**
  String get spaceListAdd;

  /// No description provided for @spaceListSwitch.
  ///
  /// In en, this message translates to:
  /// **'My Wallets'**
  String get spaceListSwitch;

  /// No description provided for @promptLockCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify PIN'**
  String get promptLockCodeTitle;

  /// No description provided for @promptLockCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Enter PIN to proceed'**
  String get promptLockCodeHint;

  /// No description provided for @leaveSpaceConfirm.
  ///
  /// In en, this message translates to:
  /// **'Destroy'**
  String get leaveSpaceConfirm;

  /// No description provided for @exitGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave group?'**
  String get exitGroupTitle;

  /// No description provided for @exitGroupMessage.
  ///
  /// In en, this message translates to:
  /// **'Leaving removes this group from all your devices and erases local data immediately. This cannot be undone!'**
  String get exitGroupMessage;

  /// No description provided for @exitGroupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get exitGroupConfirm;

  /// No description provided for @exitGroupNameHint.
  ///
  /// In en, this message translates to:
  /// **'Type the group name “{name}”'**
  String exitGroupNameHint(String name);

  /// No description provided for @exitGroupNameLabel.
  ///
  /// In en, this message translates to:
  /// **'{name}'**
  String exitGroupNameLabel(String name);

  /// No description provided for @exitGroupNameMismatch.
  ///
  /// In en, this message translates to:
  /// **'Enter the correct group name to confirm'**
  String get exitGroupNameMismatch;

  /// Hint for the leave-group gate when the group is unnamed (expected input falls back to the fixed confirmation word, same mechanism as an unnamed device)
  ///
  /// In en, this message translates to:
  /// **'This group has no name yet. Type “{word}” to confirm'**
  String exitGroupConfirmWordHint(String word);

  /// No description provided for @exitGroupConfirmWord.
  ///
  /// In en, this message translates to:
  /// **'LEAVE'**
  String get exitGroupConfirmWord;

  /// No description provided for @exitGroupConfirmWordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Enter the correct confirmation word'**
  String get exitGroupConfirmWordMismatch;

  /// No description provided for @exitGroupFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t leave the group — you\'re still in it'**
  String get exitGroupFailed;

  /// No description provided for @exitGroupMenuItem.
  ///
  /// In en, this message translates to:
  /// **'Leave group'**
  String get exitGroupMenuItem;

  /// Top notice when someone leaves the group voluntarily (member.left broadcast; mirrors member.joined)
  ///
  /// In en, this message translates to:
  /// **'{name} left the group'**
  String chatPageMemberLeftNotice(String name);

  /// Prefix for errors reported by the server; errors decided on this device carry no prefix
  ///
  /// In en, this message translates to:
  /// **'Server: {message}'**
  String errorBackend(String message);

  /// Status word when a member has not joined yet (shared by the space card, space list, and members sheet)
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get memberPending;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Incoming call'**
  String get voiceCallIncoming;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Calling…'**
  String get voiceCallCalling;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get voiceCallConnecting;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get voiceCallAccept;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get voiceCallDecline;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get voiceCallCancel;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Hang up'**
  String get voiceCallHangUp;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get voiceCallMute;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get voiceCallUnmute;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get voiceCallSpeaker;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Speaker off'**
  String get voiceCallSpeakerOff;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Call ended'**
  String get voiceCallEnded;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Call declined'**
  String get voiceCallEndedDeclined;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get voiceCallEndedBusy;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get voiceCallEndedNoAnswer;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Call canceled'**
  String get voiceCallEndedCanceled;

  /// Voice call UI / 语音通话界面文案
  ///
  /// In en, this message translates to:
  /// **'Call failed'**
  String get voiceCallEndedFailed;

  /// Hint under the ringing UI: no background incoming calls, so both sides must be in foreground / 振铃界面下方提示：不做后台呼入，双方都要在前台
  ///
  /// In en, this message translates to:
  /// **'Calls connect only while both sides have DAWN Wallet open'**
  String get voiceCallForegroundOnly;

  /// Call record line in the chat flow, with mm:ss duration / 聊天流里的通话记录行，带 mm:ss 时长
  ///
  /// In en, this message translates to:
  /// **'Call duration {duration}'**
  String voiceCallRecordDuration(String duration);

  /// Button on the fullscreen avatar: opens the picker (an empty avatar goes straight here)
  ///
  /// In en, this message translates to:
  /// **'Change avatar'**
  String get chatPageAvatarChange;

  /// Desktop drag-and-drop overlay main line, shown while files are dragged over the window
  ///
  /// In en, this message translates to:
  /// **'Drop to send'**
  String get chatPageDropHint;

  /// Desktop drag-and-drop overlay subtitle listing the accepted kinds
  ///
  /// In en, this message translates to:
  /// **'Images, videos, audio, files'**
  String get chatPageDropHintSub;

  /// Shown when a dropped/picked file exceeds the server attachment limit; {limit} is a string like '64 MB'
  ///
  /// In en, this message translates to:
  /// **'This file is too large; the server limit is {limit}'**
  String chatPageAttachmentTooLarge(String limit);

  /// Oversized attachment rejected by the server, but the client does not know the limit (old server)
  ///
  /// In en, this message translates to:
  /// **'The file is too large and was rejected by the server'**
  String get chatPageAttachmentTooLargeUnknown;

  /// No description provided for @assetPageRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename account'**
  String get assetPageRenameTitle;

  /// No description provided for @assetPageMyAccounts.
  ///
  /// In en, this message translates to:
  /// **'My accounts'**
  String get assetPageMyAccounts;

  /// No description provided for @assetPageNoAccounts.
  ///
  /// In en, this message translates to:
  /// **'No accounts'**
  String get assetPageNoAccounts;

  /// No description provided for @assetPageMoreChainsSoon.
  ///
  /// In en, this message translates to:
  /// **'More chains coming soon'**
  String get assetPageMoreChainsSoon;

  /// No description provided for @assetPageRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get assetPageRefresh;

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

  /// No description provided for @assetPageReceiveAddress.
  ///
  /// In en, this message translates to:
  /// **'Receive address'**
  String get assetPageReceiveAddress;

  /// No description provided for @assetPageReceiveAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address (0x...)'**
  String get assetPageReceiveAddressLabel;

  /// No description provided for @assetPageAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Amount (ETH)'**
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

  /// No description provided for @coinPageBackToAccount.
  ///
  /// In en, this message translates to:
  /// **'Back to account'**
  String get coinPageBackToAccount;

  /// No description provided for @assetPageAddCoin.
  ///
  /// In en, this message translates to:
  /// **'Add coin'**
  String get assetPageAddCoin;

  /// No description provided for @assetPageSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get assetPageSettings;

  /// No description provided for @addCoinChainLabel.
  ///
  /// In en, this message translates to:
  /// **'Chain'**
  String get addCoinChainLabel;

  /// No description provided for @addCoinContractLabel.
  ///
  /// In en, this message translates to:
  /// **'Contract address (0x...)'**
  String get addCoinContractLabel;

  /// No description provided for @addCoinInvalidAddress.
  ///
  /// In en, this message translates to:
  /// **'Invalid contract address'**
  String get addCoinInvalidAddress;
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

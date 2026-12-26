/// WalletConnect 弹层 UI（老板 2026-12-24 M1）：
/// 连接提案审批弹层 + 会话管理弹层（扫码/断连）。统一走 [showDawnBottomSheet]
/// 与 [SheetFrame]，与钱包其它弹层同款外观与高度约束。
library;

import 'package:flutter/material.dart';

import '../data/app_lock.dart' show AppLockException, AppLockService;
import '../data/local_database.dart' show LocalDatabase;
import '../l10n/app_localizations.dart';
import '../theme/brand_tokens.dart' show BrandTokens;
import '../wallet/wallet_coin_store.dart' show nativeFeeSymbolForChain;
import '../wallet/wallet_store.dart' show WalletAccount;
import '../widgets/address_scan_dialog.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart' show showDawnBottomSheet;
import '../widgets/top_notice.dart' show showTopNoticeOn;
import 'wc_models.dart';
import 'wc_request_models.dart'
    show
        WcRequestInfo,
        WcRiskFlag,
        wcDecodePersonalMessageText,
        wcFormatWei;
import 'wc_service.dart';

String _shortAddress(String address) {
  if (address.length <= 16) return address;
  return '${address.substring(0, 8)}…${address.substring(address.length - 6)}';
}

String _chainLabel(String caip2) {
  for (final chain in kWcSupportedChains) {
    if (chain.caip2 == caip2) return chain.label;
  }
  return caip2;
}

void _showError(BuildContext context, String message) {
  showTopNoticeOn(
    Overlay.of(context, rootOverlay: true),
    message,
    failed: true,
  );
}

/// 弹层标题：与钱包其它弹层同款 22px 品牌深蓝居中。
Widget _sheetTitle(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: Color(0xFF1E2A44),
      ),
    );

/// 域名校验徽标（连接提案与签名/交易请求共用）。
Widget _verifyBadge(
  AppLocalizations l10n,
  String? verifyState,
  ColorScheme colors,
) {
  final verifyLabel = switch (verifyState) {
    'VALID' => l10n.wcVerifyValid,
    'INVALID' || 'SCAM' => l10n.wcVerifyInvalid,
    _ => l10n.wcVerifyUnknown,
  };
  final verifyBadColor = switch (verifyState) {
    'VALID' => Colors.green.shade700,
    'INVALID' || 'SCAM' => colors.error,
    _ => colors.onSurfaceVariant,
  };
  return Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: verifyBadColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        verifyLabel,
        style: TextStyle(fontSize: 11, color: verifyBadColor),
      ),
    ),
  );
}

/// 收到 dApp 连接提案时弹出审批（EVM-only，展示域名校验与请求权限）。
Future<void> showWcProposalSheet(
  BuildContext context, {
  required WcProposalInfo proposal,
  required WalletAccount account,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final colors = Theme.of(context).colorScheme;
  final busy = ValueNotifier(false);

  await showDawnBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SheetFrame(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sheetTitle(l10n.wcConnectRequest),
                const SizedBox(height: 16),
                Text(
                  proposal.name.isEmpty ? proposal.url : proposal.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (proposal.url.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    proposal.url,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (proposal.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    proposal.description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _verifyBadge(l10n, proposal.verifyState, colors),
                const SizedBox(height: 16),
                _InfoRow(
                  label: l10n.wcRequestedChains,
                  value: proposal.chains.map(_chainLabel).join(', '),
                ),
                const SizedBox(height: 8),
                _InfoRow(
                  label: l10n.wcRequestedMethods,
                  value: proposal.methods.join(', '),
                ),
                const SizedBox(height: 8),
                _InfoRow(
                  label: l10n.wcAccount,
                  value: _shortAddress(wcEvmAddress(account)),
                ),
                if (proposal.hasUnsupportedChain ||
                    proposal.hasUnsupportedMethod) ...[
                  const SizedBox(height: 12),
                  Text(
                    l10n.wcUnsupportedWarn,
                    style: TextStyle(fontSize: 12, color: colors.error),
                  ),
                ],
                const SizedBox(height: 20),
                ValueListenableBuilder<bool>(
                  valueListenable: busy,
                  builder: (context, isBusy, _) => Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isBusy
                              ? null
                              : () async {
                                  busy.value = true;
                                  try {
                                    await WcService.instance.reject(proposal);
                                    if (sheetContext.mounted) {
                                      Navigator.pop(sheetContext);
                                    }
                                  } catch (_) {
                                    if (sheetContext.mounted) {
                                      _showError(sheetContext, l10n.wcPairFailed);
                                    }
                                  } finally {
                                    busy.value = false;
                                  }
                                },
                          child: Text(l10n.wcReject),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: isBusy
                              ? null
                              : () async {
                                  busy.value = true;
                                  try {
                                    await WcService.instance.approve(
                                      proposal,
                                      account,
                                    );
                                    if (sheetContext.mounted) {
                                      Navigator.pop(sheetContext);
                                    }
                                  } on WcUnsupportedProposalException {
                                    if (sheetContext.mounted) {
                                      _showError(
                                        sheetContext,
                                        l10n.wcUnsupportedWarn,
                                      );
                                    }
                                  } catch (_) {
                                    if (sheetContext.mounted) {
                                      _showError(sheetContext, l10n.wcPairFailed);
                                    }
                                  } finally {
                                    busy.value = false;
                                  }
                                },
                          child: Text(l10n.wcApprove),
                        ),
                      ),
                    ],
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

/// WalletConnect 会话管理弹层：扫码连接 + 已连接 dApp 列表 + 断连。
Future<void> showWcSessionsSheet(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  await showDawnBottomSheet<void>(
    context: context,
    builder: (sheetContext) => _WcSessionsSheet(l10n: l10n),
  );
}

class _WcSessionsSheet extends StatefulWidget {
  const _WcSessionsSheet({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_WcSessionsSheet> createState() => _WcSessionsSheetState();
}

class _WcSessionsSheetState extends State<_WcSessionsSheet> {
  bool _pairing = false;

  Future<void> _scan() async {
    setState(() => _pairing = true);
    final ctx = context;
    try {
      final scanned = await Navigator.push<String?>(
        ctx,
        MaterialPageRoute<String>(
          builder: (_) =>
              AddressScanDialog(title: widget.l10n.wcScanConnect),
        ),
      );
      final uri = parseWcUri(scanned ?? '');
      if (uri == null) {
        if (scanned != null && scanned.isNotEmpty && ctx.mounted) {
          _showError(ctx, widget.l10n.wcPairFailed);
        }
        return;
      }
      await WcService.instance.pair(uri);
    } catch (_) {
      if (ctx.mounted) _showError(ctx, widget.l10n.wcPairFailed);
    } finally {
      if (mounted) setState(() => _pairing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sheetTitle(widget.l10n.wcTitle),
              const SizedBox(height: 16),
              Flexible(
                child: ValueListenableBuilder<List<WcSessionInfo>>(
                  valueListenable: WcService.instance.sessions,
                  builder: (context, sessions, _) => SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sessions.isEmpty)
                          _WcEmptySessionCard(l10n: widget.l10n)
                        else
                          for (final session in sessions)
                            _WcSessionCard(
                              session: session,
                              l10n: widget.l10n,
                            ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder<WcRequestInfo?>(
                valueListenable: WcService.instance.pendingRequest,
                builder: (context, pending, _) {
                  if (pending == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final account = await WcService.instance
                            .resolveRequestAccount(pending);
                        if (account == null || !context.mounted) return;
                        showWcRequestSheet(
                          context,
                          request: pending,
                          account: account,
                        );
                      },
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: Text(widget.l10n.wcPendingRequest),
                    ),
                  );
                },
              ),
              FilledButton.icon(
                onPressed: _pairing ? null : _scan,
                icon: _pairing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.qr_code_scanner_rounded),
                label: Text(widget.l10n.wcScanConnect),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// WalletConnect 卡片统一外观（老板 2026-12-25）：与资产页钱包卡同款暖金
/// 奶金渐层 + 细金描边 + 柔和深蓝投影，避免默认白底 Card 的扁平感。
BoxDecoration _wcCardDecoration() => BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFCF2), Color(0xFFF9EBC8)],
      ),
      borderRadius: BorderRadius.circular(16),
      border: const Border.fromBorderSide(BorderSide(color: Color(0xFFEBD39B))),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF1E2A44).withValues(alpha: 0.10),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    );

/// 空态卡片：与连接卡片同框，配柔金图标圆底。
class _WcEmptySessionCard extends StatelessWidget {
  const _WcEmptySessionCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('wcEmptySessionCard'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: _wcCardDecoration(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                gradient: BrandTokens.walletCardGradient,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.link_off_rounded,
                size: 21,
                color: BrandTokens.walletCardActiveBorderColor,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.wcNoSessions,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已连接 dApp 卡片：暖金卡面 + 品牌金色图标圆底 + 在线绿点 + 链胶囊 +
/// 绑定地址 + 描边式断连按钮。
class _WcSessionCard extends StatelessWidget {
  const _WcSessionCard({required this.session, required this.l10n});

  final WcSessionInfo session;
  final AppLocalizations l10n;

  Future<void> _disconnect(BuildContext context) async {
    try {
      await WcService.instance.disconnect(session.topic);
    } catch (_) {
      if (context.mounted) _showError(context, l10n.wcPairFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('wcSessionCard'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: _wcCardDecoration(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: BrandTokens.walletCardGradient,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFEBD39B)),
                  ),
                  child: const Icon(
                    Icons.link_rounded,
                    size: 20,
                    color: BrandTokens.walletCardActiveBorderColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E2A44),
                        ),
                      ),
                      if (session.url.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          session.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: const Color(0xFF34A853).withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFF34A853),
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(width: 8, height: 8),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(height: 1, color: const Color(0xFFECDDBB)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final chain in session.chains)
                  _WcChainChip(label: _chainLabel(chain)),
              ],
            ),
            ..._boundAddressRows(session, l10n),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => _disconnect(context),
                icon: const Icon(Icons.link_off_rounded, size: 15),
                label: Text(l10n.wcDisconnect),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(
                    color: colors.error.withValues(alpha: 0.35),
                  ),
                  backgroundColor: colors.error.withValues(alpha: 0.05),
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WcChainChip extends StatelessWidget {
  const _WcChainChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFEFE0BE)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF7A6338),
          ),
        ),
      );
}

/// 会话卡片里的绑定地址行：取会话自身授予的 CAIP-10 账户，
/// 而不是当前选中的钱包账户——这样才能看出该 dApp 连接实际绑在哪个地址。
List<Widget> _boundAddressRows(WcSessionInfo session, AppLocalizations l10n) {
  final addresses = wcSessionEvmAddresses(session.accounts);
  if (addresses.isEmpty) return const [];
  return [
    const SizedBox(height: 8),
    _InfoRow(
      label: l10n.wcAccount,
      value: addresses.map(_shortAddress).join(', '),
    ),
  ];
}

String _nativeSymbol(String caip2) {
  for (final chain in kWcSupportedChains) {
    if (chain.caip2 == caip2) {
      return nativeFeeSymbolForChain(chain.coinKey);
    }
  }
  return '';
}

String? _riskText(WcRiskFlag flag, AppLocalizations l10n) => switch (flag) {
      WcRiskFlag.tokenApproval => l10n.wcRiskTokenApproval,
      WcRiskFlag.unlimitedApproval => l10n.wcRiskUnlimitedApproval,
      WcRiskFlag.setApprovalForAll => l10n.wcRiskSetApprovalForAll,
      WcRiskFlag.contractCreation => l10n.wcRiskContractCreation,
      WcRiskFlag.valueTransfer => l10n.wcRiskValueTransfer,
      WcRiskFlag.contractCall => l10n.wcRiskContractCall,
    };

/// dApp 发起 `personal_sign` / `eth_sendTransaction` 时弹出审批。
/// 已设启动锁的设备须再输一次 PIN，校验通过才允许本地签名/广播。
Future<void> showWcRequestSheet(
  BuildContext context, {
  required WcRequestInfo request,
  required WalletAccount account,
}) async {
  final l10n = AppLocalizations.of(context)!;
  await showDawnBottomSheet<void>(
    context: context,
    builder: (sheetContext) => _WcRequestSheet(
      request: request,
      account: account,
      l10n: l10n,
    ),
  );
}

class _WcRequestSheet extends StatefulWidget {
  const _WcRequestSheet({
    required this.request,
    required this.account,
    required this.l10n,
  });

  final WcRequestInfo request;
  final WalletAccount account;
  final AppLocalizations l10n;

  @override
  State<_WcRequestSheet> createState() => _WcRequestSheetState();
}

class _WcRequestSheetState extends State<_WcRequestSheet> {
  final TextEditingController _pinCtrl = TextEditingController();
  bool _busy = false;
  bool _needPin = false;
  String? _pinError;

  @override
  void initState() {
    super.initState();
    AppLockService(LocalDatabase.shared).isSetup.then((setup) {
      if (mounted) setState(() => _needPin = setup);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _approve() async {
    if (_busy) return;
    final l10n = widget.l10n;
    final request = widget.request;
    setState(() {
      _busy = true;
      _pinError = null;
    });
    try {
      if (_needPin) {
        try {
          await AppLockService(LocalDatabase.shared).unlockVault(_pinCtrl.text);
        } on AppLockException {
          if (mounted) setState(() => _pinError = l10n.wcPinWrong);
          return;
        }
      }
      await WcService.instance.approveRequest(request, widget.account);
      if (!mounted) return;
      final overlay = Overlay.of(context, rootOverlay: true);
      Navigator.pop(context);
      showTopNoticeOn(
        overlay,
        request.isPersonalSign ? l10n.wcSignSuccess : l10n.wcTxSuccess,
        failed: false,
      );
    } on StateError {
      if (mounted) {
        Navigator.pop(context);
        _showError(context, l10n.wcAccountMismatch);
      }
    } catch (_) {
      if (mounted) {
        Navigator.pop(context);
        _showError(context, l10n.wcRequestFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await WcService.instance.rejectRequest(widget.request);
    } catch (_) {
    } finally {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final request = widget.request;
    final colors = Theme.of(context).colorScheme;
    final tx = request.tx;
    final messageText = request.messageHex == null
        ? null
        : wcDecodePersonalMessageText(request.messageHex!);
    final symbol = _nativeSymbol(request.chainId);

    return SheetFrame(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sheetTitle(
                  request.isPersonalSign
                      ? l10n.wcSignMessageTitle
                      : l10n.wcSignTransactionTitle,
                ),
                const SizedBox(height: 16),
                Text(
                  request.dappName.isEmpty ? request.dappUrl : request.dappName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (request.dappUrl.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    request.dappUrl,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _verifyBadge(l10n, request.verifyState, colors),
                const SizedBox(height: 16),
                _InfoRow(
                  label: l10n.wcChainLabel,
                  value: _chainLabel(request.chainId),
                ),
                const SizedBox(height: 8),
                _InfoRow(
                  label: l10n.wcAccount,
                  value: _shortAddress(wcEvmAddress(widget.account)),
                ),
                if (request.isPersonalSign) ...[
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: l10n.wcMessageLabel,
                    value: messageText ??
                        (request.messageHex!.length > 160
                            ? '0x${request.messageHex!.substring(0, 160)}…'
                            : '0x${request.messageHex!}'),
                  ),
                ] else if (tx != null) ...[
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: l10n.wcToLabel,
                    value: tx.to == null
                        ? l10n.wcContractCreation
                        : _shortAddress(tx.to!),
                  ),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: l10n.wcValueLabel,
                    value: '${wcFormatWei(tx.valueWei)} $symbol',
                  ),
                  if (tx.dataHex.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: l10n.wcDataLabel,
                      value: tx.dataHex.length > 66
                          ? '${tx.methodLabel} (0x${tx.dataHex.substring(0, 66)}…)'
                          : '${tx.methodLabel} (0x${tx.dataHex})',
                    ),
                  ],
                  if (tx.gasLimit != null) ...[
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: l10n.wcGasLabel,
                      value: tx.gasLimit.toString(),
                    ),
                  ],
                ],
                if (tx != null && tx.riskFlags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ...[
                    WcRiskFlag.tokenApproval,
                    WcRiskFlag.unlimitedApproval,
                    WcRiskFlag.setApprovalForAll,
                    WcRiskFlag.contractCreation,
                    WcRiskFlag.valueTransfer,
                    WcRiskFlag.contractCall,
                  ].where(tx.riskFlags.contains).map((flag) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${_riskText(flag, l10n)}',
                          style: TextStyle(fontSize: 12, color: colors.error),
                        ),
                      )),
                ],
                // 链上授权提示只在实际发起 approve / setApprovalForAll 时出现
                if (tx != null && tx.isOnChainApproval) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.wcDisconnectHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_needPin) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 12,
                    decoration: InputDecoration(
                      labelText: l10n.wcPinConfirm,
                      errorText: _pinError,
                      counterText: '',
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : _reject,
                        child: Text(l10n.wcReject),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _approve,
                        child: Text(l10n.wcApprove),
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
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

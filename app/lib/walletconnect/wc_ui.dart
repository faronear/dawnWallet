/// WalletConnect 弹层 UI（老板 2026-12-24 M1）：
/// 连接提案审批弹层 + 会话管理弹层（扫码/断连）。统一走 [showDawnBottomSheet]
/// 与 [SheetFrame]，与钱包其它弹层同款外观与高度约束。
library;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../wallet/wallet_store.dart' show WalletAccount;
import '../widgets/address_scan_dialog.dart';
import '../widgets/sheet_close_button.dart';
import '../widgets/sheet_metrics.dart' show showDawnBottomSheet;
import '../widgets/top_notice.dart' show showTopNoticeOn;
import 'wc_models.dart';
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

/// 收到 dApp 连接提案时弹出审批（EVM-only，展示域名校验与请求权限）。
Future<void> showWcProposalSheet(
  BuildContext context, {
  required WcProposalInfo proposal,
  required WalletAccount account,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final colors = Theme.of(context).colorScheme;
  final busy = ValueNotifier(false);

  final verifyLabel = switch (proposal.verifyState) {
    'VALID' => l10n.wcVerifyValid,
    'INVALID' || 'SCAM' => l10n.wcVerifyInvalid,
    _ => l10n.wcVerifyUnknown,
  };
  final verifyBadColor = switch (proposal.verifyState) {
    'VALID' => Colors.green.shade700,
    'INVALID' || 'SCAM' => colors.error,
    _ => colors.onSurfaceVariant,
  };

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
                Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: verifyBadColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      verifyLabel,
                      style: TextStyle(fontSize: 11, color: verifyBadColor),
                    ),
                  ),
                ),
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
Future<void> showWcSessionsSheet(
  BuildContext context, {
  required WalletAccount account,
}) async {
  final l10n = AppLocalizations.of(context)!;
  await showDawnBottomSheet<void>(
    context: context,
    builder: (sheetContext) => _WcSessionsSheet(account: account, l10n: l10n),
  );
}

class _WcSessionsSheet extends StatefulWidget {
  const _WcSessionsSheet({required this.account, required this.l10n});

  final WalletAccount account;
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
    final colors = Theme.of(context).colorScheme;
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
              const SizedBox(height: 16),
              Flexible(
                child: ValueListenableBuilder<List<WcSessionInfo>>(
                  valueListenable: WcService.instance.sessions,
                  builder: (context, sessions, _) => SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sessions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              widget.l10n.wcNoSessions,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          for (final session in sessions)
                            Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      session.name,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (session.url.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        session.url,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Text(
                                      session.chains.map(_chainLabel).join(', '),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: () async {
                                          try {
                                            await WcService.instance
                                                .disconnect(session.topic);
                                          } catch (_) {
                                            if (context.mounted) {
                                              _showError(
                                                context,
                                                widget.l10n.wcPairFailed,
                                              );
                                            }
                                          }
                                        },
                                        child: Text(
                                          widget.l10n.wcDisconnect,
                                          style: TextStyle(
                                            color: colors.error,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.l10n.wcDisconnectHint,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ],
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

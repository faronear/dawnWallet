/// WalletConnect 钱包端服务（老板 2026-12-24 M1，EVM-only）。
///
/// 单例，根部初始化一次；UI 只消费归一化的 [WcProposalInfo] / [WcSessionInfo]
/// 与 ValueNotifier，不直接碰 Reown 的会话类型。M1 只做配对、连接提案审批、
/// 会话列表与断连；签名/交易请求在 M2/M3 接入。
library;

import 'package:flutter/foundation.dart';
import 'package:reown_walletkit/reown_walletkit.dart';

import '../wallet/wallet_store.dart' show WalletAccount;
import 'wc_models.dart';

class WcService {
  WcService._();

  static final WcService instance = WcService._();

  ReownWalletKit? _kit;
  bool _initializing = false;

  /// 当前待用户审批的连接提案（一次只弹一个）。
  final ValueNotifier<WcProposalInfo?> pendingProposal = ValueNotifier(null);

  /// 活跃会话列表（连接/断连/过期时刷新）。
  final ValueNotifier<List<WcSessionInfo>> sessions = ValueNotifier(const []);

  bool get isAvailable => kWcProjectId.isNotEmpty;

  Future<ReownWalletKit> _ensureInit() async {
    final existing = _kit;
    if (existing != null) return existing;
    if (_initializing) {
      while (_kit == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return _kit!;
    }
    if (kWcProjectId.isEmpty) {
      throw StateError('WALLETCONNECT_PROJECTID 未配置');
    }
    _initializing = true;
    try {
      final kit = await ReownWalletKit.createInstance(
        projectId: kWcProjectId,
        metadata: const PairingMetadata(
          name: 'DAWN Wallet',
          description: 'Self-custody multi-chain wallet',
        ),
      );
      _kit = kit;
      _subscribeEvents(kit);
      _refreshSessions();
      return kit;
    } finally {
      _initializing = false;
    }
  }

  void _subscribeEvents(ReownWalletKit kit) {
    kit.onSessionProposal.subscribe(_onProposal);
    kit.onSessionConnect.subscribe(_onSessionConnect);
    kit.onSessionDelete.subscribe(_onSessionDelete);
    kit.onSessionExpire.subscribe(_onSessionExpire);
    kit.onProposalExpire.subscribe(_onProposalExpire);
    kit.onSessionProposalError.subscribe(_onProposalError);
  }

  void _onProposal(SessionProposalEvent? event) {
    if (event == null) return;
    final params = event.params;
    final meta = params.proposer.metadata;
    final parsed = wcParseProposalNamespaces(
      requiredNamespaces: params.requiredNamespaces,
      optionalNamespaces: params.optionalNamespaces,
    );
    pendingProposal.value = WcProposalInfo(
      id: event.id,
      name: meta.name,
      description: meta.description,
      url: meta.url,
      icons: meta.icons,
      chains: parsed.chains,
      methods: parsed.methods,
      events: parsed.events,
      requiredChains: parsed.requiredChains,
      requiredMethods: parsed.requiredMethods,
      requiredEvents: parsed.requiredEvents,
      hasNonEvmRequired: parsed.hasNonEvmRequired,
      verifyState: event.verifyContext?.validation.name,
      verifyUrl: event.verifyContext?.verifyUrl,
    );
  }

  void _onSessionConnect(SessionConnect? _) => _refreshSessions();
  void _onSessionDelete(SessionDelete? _) => _refreshSessions();
  void _onSessionExpire(SessionExpire? _) => _refreshSessions();

  void _onProposalExpire(SessionProposalEvent? event) {
    if (event != null && pendingProposal.value?.id == event.id) {
      pendingProposal.value = null;
    }
  }

  void _onProposalError(SessionProposalErrorEvent? event) {
    if (event != null && pendingProposal.value?.id == event.id) {
      pendingProposal.value = null;
    }
  }

  /// 根部初始化（无 Project ID 时静默跳过，不影响普通启动）。
  Future<void> init() async {
    if (!isAvailable) return;
    await _ensureInit();
  }

  /// 扫二维码或收到 `wc:` 深链后配对。
  Future<void> pair(Uri uri) async {
    final kit = await _ensureInit();
    await kit.pair(uri: uri);
  }

  /// 批准连接：授予 required ∪ optional ∩ 本钱包白名单的 eip155 链/方法/事件
  /// 与当前账户地址；required 无法满足时拒绝并抛错，让 UI 给出明确反馈。
  Future<void> approve(WcProposalInfo proposal, WalletAccount account) async {
    final kit = await _ensureInit();
    final namespaces = buildWcApproveNamespaces(
      requiredNamespaces: {
        'eip155': RequiredNamespace(
          chains: proposal.requiredChains,
          methods: proposal.requiredMethods,
          events: proposal.requiredEvents,
        ),
      },
      optionalNamespaces: {
        'eip155': RequiredNamespace(
          chains: proposal.chains
              .where((c) => !proposal.requiredChains.contains(c))
              .toList(),
          methods: proposal.methods
              .where((m) => !proposal.requiredMethods.contains(m))
              .toList(),
          events: proposal.events
              .where((e) => !proposal.requiredEvents.contains(e))
              .toList(),
        ),
      },
      account: account,
    );
    if (namespaces.isEmpty ||
        proposal.hasUnsupportedMethod ||
        proposal.hasUnsupportedChain) {
      await reject(proposal);
      throw const WcUnsupportedProposalException();
    }
    await kit.approveSession(id: proposal.id, namespaces: namespaces);
    pendingProposal.value = null;
    _refreshSessions();
  }

  /// 拒绝连接提案。
  Future<void> reject(WcProposalInfo proposal) async {
    final kit = await _ensureInit();
    await kit.rejectSession(
      id: proposal.id,
      reason: const ReownSignError(code: 5000, message: 'User rejected'),
    );
    pendingProposal.value = null;
  }

  /// 断开会话（不撤销链上 token 授权，UI 需提示）。
  Future<void> disconnect(String topic) async {
    final kit = await _ensureInit();
    await kit.disconnectSession(
      topic: topic,
      reason: const ReownSignError(code: 6000, message: 'User disconnected'),
    );
    _refreshSessions();
  }

  void _refreshSessions() {
    final kit = _kit;
    if (kit == null) return;
    sessions.value = kit.getActiveSessions().values.map(_toSessionInfo).toList();
  }

  WcSessionInfo _toSessionInfo(SessionData data) {
    final ns = data.namespaces['eip155'];
    return WcSessionInfo(
      topic: data.topic,
      name: data.peer.metadata.name,
      url: data.peer.metadata.url,
      icons: data.peer.metadata.icons,
      chains: ns?.chains ?? const [],
      accounts: ns?.accounts ?? const [],
      expiry: data.expiry,
    );
  }

  void dispose() {
    final kit = _kit;
    if (kit != null) {
      kit.onSessionProposal.unsubscribe(_onProposal);
      kit.onSessionConnect.unsubscribe(_onSessionConnect);
      kit.onSessionDelete.unsubscribe(_onSessionDelete);
      kit.onSessionExpire.unsubscribe(_onSessionExpire);
      kit.onProposalExpire.unsubscribe(_onProposalExpire);
      kit.onSessionProposalError.unsubscribe(_onProposalError);
    }
    _kit = null;
    pendingProposal.value = null;
    sessions.value = const [];
  }
}

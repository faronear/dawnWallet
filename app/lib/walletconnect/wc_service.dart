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
import 'wc_request_models.dart'
    show WcRequestInfo, parseWcRequest, wcParseQuantity;
import 'wc_signer.dart' show wcSendTransaction, wcSignPersonalMessage;

class WcService {
  WcService._();

  static final WcService instance = WcService._();

  ReownWalletKit? _kit;
  bool _initializing = false;

  /// 当前待用户审批的连接提案（一次只弹一个）。
  final ValueNotifier<WcProposalInfo?> pendingProposal = ValueNotifier(null);

  /// 活跃会话列表（连接/断连/过期时刷新）。
  final ValueNotifier<List<WcSessionInfo>> sessions = ValueNotifier(const []);

  /// 待用户审批的 dApp 签名/交易请求（队列头部，一次只弹一个）。
  final ValueNotifier<WcRequestInfo?> pendingRequest = ValueNotifier(null);
  final List<WcRequestInfo> _requestQueue = [];

  bool get isAvailable => kWcProjectId.isNotEmpty;

  Future<ReownWalletKit> _ensureInit() async {
    final existing = _kit;
    if (existing != null) return existing;
    if (_initializing) {
      // 并发调用等待首初始化完成；设上限防死等——首初始化失败时 _kit
      // 永远不会就位，无上限的轮询会永久挂起（补审 2026-12-25）
      for (var waited = 0; _kit == null && waited < 100; waited++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final kit = _kit;
      if (kit == null) {
        throw StateError('WalletConnect init failed');
      }
      return kit;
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
    kit.onSessionRequest.subscribe(_onSessionRequest);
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
  void _onSessionDelete(SessionDelete? event) {
    if (event != null) _dropRequestsForTopic(event.topic);
    _refreshSessions();
  }

  void _onSessionExpire(SessionExpire? event) {
    if (event != null) _dropRequestsForTopic(event.topic);
    _refreshSessions();
  }

  void _onSessionRequest(SessionRequestEvent? event) {
    if (event == null) return;
    final peer = _kit?.getActiveSessions()[event.topic]?.peer.metadata;
    final chainIdNum = int.tryParse(
      event.chainId.startsWith('eip155:')
          ? event.chainId.substring('eip155:'.length)
          : '',
    );
    // 只读链号查询无需打扰用户，直接按会话链答复。
    if (event.method == 'eth_chainId') {
      if (chainIdNum != null) {
        _respond(
          id: event.id,
          topic: event.topic,
          result: '0x${chainIdNum.toRadixString(16)}',
        );
      } else {
        _respondError(
          id: event.id,
          topic: event.topic,
          error: JsonRpcError.invalidParams('Unsupported chain'),
        );
      }
      return;
    }

    final request = parseWcRequest(
      id: event.id,
      topic: event.topic,
      chainId: event.chainId,
      method: event.method,
      params: event.params,
      dappName: peer?.name ?? 'dApp',
      dappUrl: peer?.url ?? '',
    );
    if (request == null) {
      _respondError(
        id: event.id,
        topic: event.topic,
        error: JsonRpcError(
          code: 4200,
          message: 'Unsupported method or chain: ${event.method}',
        ),
      );
      return;
    }
    _requestQueue.add(request);
    _advanceRequest();
  }

  void _advanceRequest() {
    pendingRequest.value = _requestQueue.isEmpty ? null : _requestQueue.first;
  }

  void _dropRequestsForTopic(String topic) {
    final stale = _requestQueue.where((r) => r.topic == topic).toList();
    for (final request in stale) {
      _requestQueue.remove(request);
      _respondError(
        id: request.id,
        topic: request.topic,
        error: JsonRpcError.serverError('Session closed'),
      );
    }
    _advanceRequest();
  }

  Future<void> _respond({
    required int id,
    required String topic,
    dynamic result,
    JsonRpcError? error,
  }) async {
    final kit = _kit;
    if (kit == null) return;
    try {
      await kit.respondSessionRequest(
        topic: topic,
        response: JsonRpcResponse<dynamic>(id: id, result: result, error: error),
      );
    } catch (_) {
      // 会话已断/超时：dApp 侧会自行超时，不阻塞本地流程
    }
  }

  Future<void> _respondError({
    required int id,
    required String topic,
    required JsonRpcError error,
  }) =>
      _respond(id: id, topic: topic, error: error);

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

  /// 用户批准签名/交易请求：本地签名（或签名并广播）后答复 dApp，返回签名或 tx hash。
  /// 账户与会话绑定地址或 dApp 指定的 from 不一致、链/交易链号不匹配时拒绝并抛错。
  Future<String> approveRequest(
    WcRequestInfo request,
    WalletAccount account,
  ) async {
    if (_requestQueue.isEmpty || _requestQueue.first.id != request.id) {
      throw StateError('WalletConnect request is no longer pending');
    }
    final chain = request.supportedChain;
    if (chain == null) {
      throw const WcUnsupportedProposalException();
    }
    final expectedFrom = wcEvmAddress(account).toLowerCase();
    // 会话绑定地址是权限真相：personal_sign 无 tx.from，也必须防止用错钱包签名。
    final boundAddresses = sessionAddresses(request.topic);
    if (boundAddresses.isNotEmpty &&
        !boundAddresses.any((a) => a.toLowerCase() == expectedFrom)) {
      await rejectRequest(
        request,
        code: 4100,
        message: 'Unauthorized: requested account does not match',
      );
      throw StateError('WC account mismatch');
    }
    if (request.tx?.from != null &&
        request.tx!.from!.toLowerCase() != expectedFrom) {
      await rejectRequest(
        request,
        code: 4100,
        message: 'Unauthorized: requested account does not match',
      );
      throw StateError('WC account mismatch');
    }
    if (request.tx?.chainIdHex != null) {
      final requestedChainId = wcParseQuantity(request.tx!.chainIdHex)?.toInt();
      if (requestedChainId != int.tryParse(chain.chainId)) {
        await rejectRequest(
          request,
          code: 4100,
          message: 'Unauthorized: transaction chainId does not match session',
        );
        throw StateError('WC chain mismatch');
      }
    }

    try {
      final result = request.isPersonalSign
          ? await wcSignPersonalMessage(account, request.messageHex!)
          : await wcSendTransaction(account, chain, request.tx!);
      await _respond(id: request.id, topic: request.topic, result: result);
      _requestQueue.removeWhere((r) => r.id == request.id);
      _advanceRequest();
      return result;
    } catch (error) {
      await _respondError(
        id: request.id,
        topic: request.topic,
        error: JsonRpcError.serverError('$error'),
      );
      _requestQueue.removeWhere((r) => r.id == request.id);
      _advanceRequest();
      rethrow;
    }
  }

  /// 用户拒绝签名/交易请求（EIP-1193 4001）。
  Future<void> rejectRequest(
    WcRequestInfo request, {
    int code = 4001,
    String message = 'User rejected the request',
  }) async {
    _requestQueue.removeWhere((r) => r.id == request.id);
    _advanceRequest();
    await _respondError(
      id: request.id,
      topic: request.topic,
      error: JsonRpcError(code: code, message: message),
    );
  }

  /// 指定会话绑定的 EVM 地址（按 topic 查当前会话列表）。
  List<String> sessionAddresses(String topic) {
    for (final session in sessions.value) {
      if (session.topic == topic) return wcSessionEvmAddresses(session.accounts);
    }
    return const [];
  }

  /// 按请求所属会话的绑定地址自动选本地钱包账户；
  /// 会话已失效或本地没有对应账户时回退当前选中的钱包。
  Future<WalletAccount?> resolveRequestAccount(WcRequestInfo request) async {
    for (final address in sessionAddresses(request.topic)) {
      final matched = await wcAccountForAddress(address);
      if (matched != null) return matched;
    }
    return wcCurrentAccount();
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
      kit.onSessionRequest.unsubscribe(_onSessionRequest);
    }
    _kit = null;
    pendingProposal.value = null;
    sessions.value = const [];
    _requestQueue.clear();
    pendingRequest.value = null;
  }
}

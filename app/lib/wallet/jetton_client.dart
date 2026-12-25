/// TON jetton 只读客户端（2026-12-08）：ucc 充合约代币宿主链用。
///
/// 职责：① 校验 jetton master 地址；② 读 symbol/decimals（链上 content 或
/// off-chain URI JSON）；③ 读指定持有者的 jetton 余额。只走 toncenter v2
/// 的 runGetMethod，不构造/签名任何交易——与 ton_client.dart 的只读边界一致。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart';

import 'ton_api_gate.dart';

/// jetton 元数据（添加代币时自动补全）。
class JettonMetadata {
  const JettonMetadata({
    required this.symbol,
    required this.decimals,
    this.name,
  });

  final String symbol;
  final int decimals;
  final String? name;
}

/// TON jetton 只读客户端。主网/测试网各自独立的 toncenter 端点。
class TonJettonClient {
  TonJettonClient({required bool testnet, http.Client? client})
      : _http = client ?? http.Client(),
        _baseUrl = testnet
            ? 'https://testnet.toncenter.com'
            : 'https://toncenter.com' {
    _provider = TonProvider(
      _TonCenterService(baseUrl: _baseUrl, client: _http),
      TonApiType.tonCenter,
    );
    _quick = DefaultTonQuickClient(provider: _provider);
  }

  final http.Client _http;
  final String _baseUrl;
  late final TonProvider _provider;
  late final TonQuickClient _quick;

  /// 实际使用的 toncenter 端点（供 UI 展示余额来源，老板 2026-12-16）。
  String get sourceUrl => _baseUrl;

  /// 释放底层 HTTP 连接（复用实例时由持有方在 dispose 里调）。
  void dispose() => _http.close();

  /// 校验 jetton master 地址：接受 raw（`0:<64hex>`）与四种 friendly
  /// （UQ/EQ/0Q/kQ），统一返回 raw；不合法抛异常。
  /// 纯地址归一化，不依赖实例/网络；做成静态以免只为解析地址就新建
  /// 一个带 http.Client 的实例（2026-12-25 评审）。
  static String normalizeMasterAddress(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) throw const FormatException('empty jetton address');
    return TonAddress(trimmed).toRawAddress();
  }

  /// 读 master 的 jetton content → symbol/decimals。
  /// 链上 content 直接解析；off-chain（URI）拉 JSON；缺字段用 TON jetton
  /// 惯例兜底（9 位小数、symbol 用地址前 4 位）。
  Future<JettonMetadata> fetchMetadata(String masterAddress) async {
    final master = TonAddress(normalizeMasterAddress(masterAddress));
    final data = await _contract(master).getStateStack(
          client: _quick,
          method: 'get_jetton_data',
        );
    final state = MinterWalletState.fromTupple(data.reader());
    final metadata = TokneMetadataUtils.loadContent(state.content);

    if (metadata is JettonOnChainMetadata) {
      final fallbackSymbol = metadata.symbol ?? _fallbackSymbol(masterAddress);
      final fallbackDecimals = metadata.decimals ?? 9;
      // 半链上（semi-chain）content 同时带 chain 字段和 JSON URI
      //（如 USDT）：URI 里的 symbol/name 更权威，decimals 缺则沿用链上值。
      final uri = metadata.uri;
      if (uri != null) {
        return _fetchOffChainMetadata(
          uri,
          masterAddress,
          fallbackSymbol: fallbackSymbol,
          fallbackDecimals: fallbackDecimals,
          fallbackName: metadata.name,
        );
      }
      return JettonMetadata(
        symbol: fallbackSymbol,
        decimals: fallbackDecimals,
        name: metadata.name,
      );
    }
    if (metadata is JettonOffChainMetadata) {
      return _fetchOffChainMetadata(metadata.uri, masterAddress);
    }
    // 无法识别的 content：不能凭空编 symbol，让调用方报错而不是加进假币
    throw const FormatException('unsupported jetton content');
  }

  /// 持有者在 [masterAddress] 下的 jetton wallet 合约地址（raw）。
  /// 转账必须把 transfer 消息发给这个合约，而不是直接发给收款人。
  Future<String> fetchWalletAddress(
    String masterAddress,
    String ownerAddress, {
    bool testnet = false,
  }) async {
    final master = TonAddress(normalizeMasterAddress(masterAddress));
    final owner = TonAddress(ownerAddress);
    final walletResponse = await _contract(master).getStateStack(
      client: _quick,
      method: 'get_wallet_address',
      stack: [TupleItemSlice(beginCell().storeAddress(owner).endCell())],
    );
    return walletResponse.reader().readAddress().toRawAddress();
  }

  /// 持有者在 [masterAddress] 下的 jetton 余额（最小单位）。
  /// 流程：master.get_wallet_address(owner) → jetton wallet.get_wallet_data()。
  /// 持有者从未收款时 wallet 合约未部署，runGetMethod 会失败——返回 0。
  /// [onWalletAddress]：算出 wallet 地址后回传（raw 格式），供 UI 显示
  /// 「该代币的 jetton 钱包地址」；不额外发 RPC，复用这次 get_wallet_address。
  Future<BigInt> fetchBalance(
    String masterAddress,
    String ownerAddress, {
    bool testnet = false,
    void Function(String)? onWalletAddress,
  }) async {
    final walletAddress = await fetchWalletAddress(
      masterAddress,
      ownerAddress,
      testnet: testnet,
    );
    onWalletAddress?.call(walletAddress);
    try {
      final data = await _contract(TonAddress(walletAddress)).getStateStack(
            client: _quick,
            method: 'get_wallet_data',
          );
      return JettonWalletState.fromTuple(data.reader()).balance;
    } catch (_) {
      // 未部署的 jetton wallet：余额就是 0
      return BigInt.zero;
    }
  }

  /// 只用 get 方法的轻量合约壳——不需要 owner 私钥（不签名、不发送）。
  _GetOnlyContract _contract(TonAddress address) => _GetOnlyContract(address);

  Future<JettonMetadata> _fetchOffChainMetadata(
    String uri,
    String masterAddress, {
    String? fallbackSymbol,
    int fallbackDecimals = 9,
    String? fallbackName,
  }) async {
    final parsed = Uri.tryParse(uri);
    if (parsed == null || !parsed.isAbsolute) {
      throw const FormatException('invalid jetton metadata URI');
    }
    final response = await _http.get(parsed).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('jetton metadata HTTP ${response.statusCode}');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final symbol = json['symbol']?.toString();
    final decimals = json['decimals'];
    final int parsedDecimals = decimals is int
        ? decimals
        : (decimals is String ? int.tryParse(decimals) : null) ??
            fallbackDecimals;
    if (parsedDecimals < 0 || parsedDecimals > 30) {
      throw const FormatException('invalid jetton decimals');
    }
    return JettonMetadata(
      symbol: (symbol == null || symbol.isEmpty)
          ? (fallbackSymbol ?? _fallbackSymbol(masterAddress))
          : symbol,
      decimals: parsedDecimals,
      name: json['name']?.toString() ?? fallbackName,
    );
  }

  static String _fallbackSymbol(String address) {
    final raw = address.replaceFirst(RegExp(r'^0:'), '');
    return raw.length >= 4 ? raw.substring(0, 4).toUpperCase() : 'JETTON';
  }
}

/// 只实现 ContractProvider 的 address 契约；get 方法由 mixin 提供。
class _GetOnlyContract with ContractProvider {
  const _GetOnlyContract(this.address);

  @override
  final TonAddress address;
}

/// toncenter v2 的 HTTP 服务（无 API key，沿用 ton_client.dart 的免 key 路线）。
class _TonCenterService with TonServiceProvider {
  _TonCenterService({required this.baseUrl, required this.client});

  final String baseUrl;
  final http.Client client;

  @override
  TonApiType get api => TonApiType.tonCenter;

  @override
  Future<TonServiceResponse> doRequest(
    TonRequestDetails params, {
    Duration? timeout,
  }) async {
    final uri = params.encodeUrl(baseUrl);
    final limit = timeout ?? const Duration(seconds: 20);
    // 与 ton_client 共用节流闸：jetton 查询和 TON 余额打的是同一个 toncenter
    // 额度，免费档连发必 429（2026-12-13：列表里 TON 代币经常失败的原因）
    final response = await TonApiGate.instance.run(
      uri.host,
      // 请求头必须在闭包里现算：key 被判定无效后闸门会重试一次，这一
      // 次要走免 key（2026-12-14；放外面会一直带着坏 key）
      () {
        final headers = <String, String>{
          // 有 API key 时带上 X-API-Key：免费档从 1 req/s 提到 10 req/s
          ...params.headers,
          ...TonApiGate.headersFor(uri.host),
        };
        return params.requestMethod.isPost
            ? client
                .post(uri, headers: headers, body: params.encodeBody())
                .timeout(limit)
            : client.get(uri, headers: headers).timeout(limit);
      },
      rateLimited: (response) => response.statusCode == 429,
      // 401/403 = key 无效（配错网络/已失效）：让闸门免 key 重试。
      // 但只把 401 写入坏 key 名单——403 可能是 CDN/WAF 封禁而非 key
      // 无效，拉黑会让本会话 TON 查询全降到 1 req/s（评审 #4）
      // 401/403 都可能是 key 无效（配错网络/已失效），但只把 401 写入
      // 坏 key 名单——403 可能是 CDN/WAF 封禁，拉黑会让本会话 TON 查询
      // 全降到 1 req/s。不被认可时闸门不做重复重试（2026-12-14 评审）
      authRejected: (response) =>
          response.statusCode == 401 || response.statusCode == 403,
      markBadKeyOn: (response) => response.statusCode == 401,
    );
    return params.toResponse(response.bodyBytes, statusCode: response.statusCode);
  }
}

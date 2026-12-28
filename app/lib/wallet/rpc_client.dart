/// 以太坊 RPC 客户端封装（2026-12-03，阶段1）。
///
/// 职责：查余额、取 nonce、gas 估算、签名并广播转账（EIP-155 由 web3dart 内建）。
/// 持久化与派生不在这里（见 wallet_store / wallet_core）。
///
/// RPC 端点来源：MVP 用免费匿名公共端点（顺序即优先级）；测试/自建传 [rpcUrl] 覆盖。
library;

import 'dart:typed_data';

import 'package:http/http.dart' show Client;
import 'package:wallet/wallet.dart' show EthereumAddress, EtherAmount;
import 'package:web3dart/json_rpc.dart' as eth_json;
import 'package:web3dart/web3dart.dart' as eth;

import 'wallet_core.dart';
import 'wallet_error.dart';

/// MVP 默认公共 RPC（匿名、免 key）。
const List<String> defaultEthereumRpcs = [
  'https://ethereum-rpc.publicnode.com',
  'https://eth.llamarpc.com',
  'https://cloudflare-eth.com',
];

/// Alchemy API key（编译期烘入，来自 --dart-define-from-file=localConfig.*.json
/// 的 APIKEY_ALCHEMY，老板 2026-12-13）。非空时该链直接走 Alchemy——
/// 免费档 30M CU/月 + 300 CU/s，远高于匿名公共端点。
/// key 属机密，不硬编码、不入 git（localConfig.*.json 已 gitignore）。
const String kAlchemyApiKey = String.fromEnvironment('APIKEY_ALCHEMY');

/// Alchemy 端点的子域与我们的 chain 名不是一一对应（2026-12-13 评审 P0：
/// 用 `$network.g.alchemy.com` 直拼时 mainnet/sepolia/polygon 三个子域
/// 根本不存在，实测 TLS 握手失败 → 配了 key 反而三条链全挂）。
/// 这张表就是唯一真相，新增链只在此登记。
const Map<String, String> _alchemySubdomains = {
  'mainnet': 'eth-mainnet',
  'sepolia': 'eth-sepolia',
  'polygon': 'polygon-mainnet',
  'polygon-amoy': 'polygon-amoy',
  'bsc': 'bnb-mainnet',
};

/// Alchemy 按 chain 注入端点：key 未配置或该链未登记返回 null（调用方原样
/// 用公共端点）。
String? alchemyRpcUrl(String network) {
  final subdomain = _alchemySubdomains[network];
  if (kAlchemyApiKey.isEmpty || subdomain == null) return null;
  return 'https://$subdomain.g.alchemy.com/v2/$kAlchemyApiKey';
}

/// Sepolia 测试网公共 RPC（匿名、免 key；顺序即优先级）。
const List<String> sepoliaRpcs = [
  'https://ethereum-sepolia-rpc.publicnode.com',
  'https://rpc.sepolia.org',
  'https://sepolia.gateway.tenderly.co',
];

/// Polygon 主网公共 RPC（匿名、免 key；顺序即优先级）。
/// 2026-12-06 实测：polygon-rpc.com 已死（403 + 非标准 error 响应会让
/// web3dart 的 JsonRPC.call 抛类型错误）、ankr 需授权、llamarpc 无响应——
/// 只留实测可用的端点。
const List<String> polygonRpcs = [
  'https://polygon-bor-rpc.publicnode.com',
  'https://1rpc.io/matic',
];

/// Polygon Amoy 测试网公共 RPC（匿名、免 key；顺序即优先级）。
/// 2026-12-06 实测：rpc-amoy.polygon.technology 在本机代理环境握手失败，
/// publicnode 稳定可用，打头。
const List<String> polygonAmoyRpcs = [
  'https://polygon-amoy-bor-rpc.publicnode.com',
  'https://rpc-amoy.polygon.technology',
];

/// BNB Smart Chain 主网公共 RPC（匿名、免 key；2026-12-26 实测均返回
/// eth_chainId=0x38）。Alchemy 公开端点打头，publicnode 兜底。
const List<String> bscRpcs = [
  'https://bnb-mainnet.g.alchemy.com/public',
  'https://bsc-rpc.publicnode.com',
];

/// BNB Smart Chain 主网 chain id（EIP-155 签名重放保护用）。
const int bscChainId = 56;

/// 以太坊主网 chain id（EIP-155 签名重放保护用）。
const int ethereumMainnetChainId = 1;

/// Sepolia 测试网 chain id（签名重放保护用）。
const int sepoliaChainId = 11155111;

/// Polygon 主网 chain id（签名重放保护用）。
const int polygonChainId = 137;

/// Polygon Amoy 测试网 chain id（签名重放保护用）。
const int polygonAmoyChainId = 80002;

/// 按链名构造 [EthRpcClient]：选对 RPC 端点与 chainId
/// （主网/sepolia/polygon/polygon-amoy/bsc）。
///
/// 配了 Alchemy key 时它是首选端点（免费档 30M CU/月，见 [alchemyRpcUrl]），
/// 挂了/报错自动回落该链的公共端点列表（见 [EthRpcClient]）。
/// 未知链回退主网（调用方应先拦掉未上线链）。转账签名必须带对的 chainId，
/// 否则主网签名广播到测试网（或反之）会被节点拒绝。
EthRpcClient rpcClientForChain(String chain) {
  switch (chain) {
    case 'sepolia':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('sepolia'),
        urls: sepoliaRpcs,
        chainId: sepoliaChainId,
      );
    case 'polygon':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('polygon'),
        urls: polygonRpcs,
        chainId: polygonChainId,
      );
    case 'polygon-amoy':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('polygon-amoy'),
        urls: polygonAmoyRpcs,
        chainId: polygonAmoyChainId,
      );
    case 'bsc':
      return EthRpcClient(
        rpcUrl: alchemyRpcUrl('bsc'),
        urls: bscRpcs,
        chainId: bscChainId,
      );
    default:
      // 主网默认
      return EthRpcClient(rpcUrl: alchemyRpcUrl('mainnet'));
  }
}

/// ERC-20 最小 ABI（balanceOf / decimals / symbol / transfer）。
const String erc20AbiJson =
    '[{"constant":true,"inputs":[{"name":"account","type":"address"}],'
    '"name":"balanceOf","outputs":[{"name":"","type":"uint256"}],'
    '"payable":false,"stateMutability":"view","type":"function"},'
    '{"constant":true,"inputs":[],"name":"decimals","outputs":'
    '[{"name":"","type":"uint8"}],"payable":false,"stateMutability":"view",'
    '"type":"function"},{"constant":true,"inputs":[],"name":"symbol",'
    '"outputs":[{"name":"","type":"string"}],"payable":false,'
    '"stateMutability":"view","type":"function"},{"constant":false,'
    '"inputs":[{"name":"to","type":"address"},{"name":"amount","type":"uint256"}],'
    '"name":"transfer","outputs":[{"name":"","type":"bool"}],"payable":false,'
    '"stateMutability":"nonpayable","type":"function"}]';

/// 单个请求的超时：端点半死不活时 20s 内必须换下一个。
const Duration _rpcRequestTimeout = Duration(seconds: 20);

/// EVM JSON-RPC 客户端：**一组端点 + 自动回落**（2026-12-13 评审后补）。
///
/// 端点顺序：首选（配了 Alchemy key 时是 Alchemy）→ 公共端点列表。某端点
/// 连不上/超时/报错就换下一个，能用的那个提为后续首选——避免每次请求都先
/// 撞一遍死端点。合约 revert 这类「节点已作答」的失败也会多试一次，代价只是
/// 失败路径多一次往返，换来的是端点故障时钱包不至于整页查询失败。
///
/// 写交易同样走回落：nonce/gasPrice 在重试前就已定死，web3dart 对同一 payload
/// 的签名是确定性的（RFC6979），重试广播的是同一笔交易，幂等。
class EthRpcClient {
  EthRpcClient({
    String? rpcUrl,
    List<String> urls = defaultEthereumRpcs,
    this.chainId = ethereumMainnetChainId,
    Client? httpClient,
  })  : _urls = _dedupe([?rpcUrl, ...urls]),
        _http = httpClient ?? Client() {
    if (_urls.isEmpty) {
      throw ArgumentError('At least one RPC endpoint is required');
    }
  }

  /// 端点顺序（首位 = 当前首选；失败回落会就地调整）。
  final List<String> _urls;
  final Client _http;
  final Map<String, eth.Web3Client> _clients = {};
  final int chainId;

  /// 去重并保持顺序；必须是可增长列表（回落时要把能用的端点挪到首位）。
  static List<String> _dedupe(List<String> urls) => urls.toSet().toList();

  /// 这个错误是不是「key 无效/没权限」（2026-12-14 实测）：
  /// Alchemy 对错 key 回 HTTP 401 + `{"error":{"code":-32600,
  /// "message":"Must be authenticated!"}}`；web3dart 只把 body 里的 error
  /// 转成 [eth_json.RPCError]、丢掉 HTTP 状态码，所以只能按 code/message
  /// 判。非 RPCError 的路径（网关/代理回 HTML 等）再退回字符串匹配。
  ///
  /// 注意 -32600 是 JSON-RPC 的通用 "Invalid Request" 码（畸形请求/批量
  /// 禁用等也用它），**不能单凭 code 判认证失败**——必须与认证语义的
  /// message 联合，否则普通 Invalid Request 会被误杀：错误码退化成
  /// network + Alchemy 端点被误剔除（2026-12-14 评审）。
  static bool _isAuthRejected(Object error) {
    if (error is eth_json.RPCError) {
      final message = error.message.toLowerCase();
      // 只看 message 语义，不看 errorCode：-32600 是 JSON-RPC 通用的
      // "Invalid Request" 码（畸形请求也用它），单凭 code 会误杀。
      // 也不能加 'unauthorized'——合约 revert 的文案常是
      // "execution reverted: Unauthorized"，与认证无关（实测踩过）。
      return message.contains('must be authenticated') ||
          message.contains('api key does not exist') ||
          message.contains('invalid app id');
    }
    // 非 RPCError（网关/代理回 HTML 401 页等）：两个词同时出现才算，
    // 避免错误文本里恰好含 "401" 数字（URL/块高等）的误伤（评审 #6）
    final text = error.toString().toLowerCase();
    return text.contains('401') && text.contains('unauthorized');
  }

  /// 日志/错误详情里掩掉 URL 路径中的 API key（`/v2/<key>` → `/v2/***`）。
  /// 同一失败链路的两个出口（assert 日志、WalletError.detail）都要过这里，
  /// 别只掩一半（2026-12-14 评审 #3/#4/#5）。
  static String _maskApiKey(String text) =>
      text.replaceAll(RegExp(r'/v2/.*'), '/v2/***');

  /// 按 URL 懒建 Web3Client（共用同一个 http.Client）。
  eth.Web3Client _clientFor(String url) =>
      _clients.putIfAbsent(url, () => eth.Web3Client(url, _http));

  /// 依次尝试各端点，成功后把该端点提为后续首选。
  ///
  /// [nodeError]：节点已作答（RPCError，如合约 revert、insufficient funds）
  /// 时抛的错误码——这不是网络故障，用 network 误导排查（2026-12-13 评审）。
  /// 查询类调用用默认 queryFailed，广播类调用传 broadcastFailed。
  Future<T> _run<T>(
    Future<T> Function(eth.Web3Client client) action, {
    WalletErrorCode nodeError = WalletErrorCode.queryFailed,
  }) async {
    Object? lastError;
    StackTrace? lastStack;
    var sawNodeReply = false;
    // 快照遍历：并发调用里别的请求成功会调整 _urls（提为首选），直接按下标
    // 遍历会被改乱——漏试或重复端点（2026-12-13 评审）
    final urls = List.of(_urls);
    for (var attempt = 0; attempt < urls.length; attempt++) {
      final url = urls[attempt];
      try {
        final result = await action(_clientFor(url)).timeout(_rpcRequestTimeout);
        if (_urls.first != url) {
          _urls
            ..remove(url)
            ..insert(0, url); // 认下这个能用的端点，下次直接命中
        }
        return result;
      } catch (error, stack) {
        lastError = error;
        lastStack = stack;
        final authRejected = _isAuthRejected(error);
        // 认证失败不是「节点对这次查询作了答」：不参与 nodeError 分类
        if (!authRejected && error is eth_json.RPCError) sawNodeReply = true;
        // Alchemy key 无效/配错网络：本会话内剔除该端点，后续请求直接走
        // 公共端点。2026-12-14 实测：Alchemy 回 HTTP 401 + JSON-RPC error
        // -32600 `Must be authenticated!`，web3dart 拿不到状态码、只把它
        // 包成 RPCError——所以判定必须看 code/message，不能找字符串 401。
        if (authRejected && url.contains('g.alchemy.com')) {
          _urls.remove(url);
          assert(() {
            // 剔除是静默降级，debug 下留一条痕便于误杀排查；URL 里带着
            // API key（/v2/<key>），打日志前必须掩掉
            // ignore: avoid_print
            print('EthRpcClient: alchemy endpoint removed due to auth failure: '
                '${_maskApiKey(url)}');
            return true;
          }());
        }
      }
    }
    // WalletError.detail 会上传到日志/错误展示：lastError 的 toString 里
    // 也可能带着 /v2/<key> 的完整 URI（如 ClientException），同样要掩
    Error.throwWithStackTrace(
      WalletError(
        sawNodeReply ? nodeError : WalletErrorCode.network,
        _maskApiKey('$lastError'),
      ),
      lastStack!,
    );
  }

  /// 余额。
  Future<EtherAmount> getBalance(String addressHex) => _run(
        (client) => client.getBalance(EthereumAddress.fromHex(addressHex)),
      );

  /// 交易计数（nonce = 该地址已发出的交易数，取 pending 含未上链交易）。
  Future<int> getTransactionCount(String addressHex) => _run(
        (client) => client.getTransactionCount(
          EthereumAddress.fromHex(addressHex),
          atBlock: eth.BlockNum.pending(),
        ),
      );

  /// 当前 gas 价格。
  Future<EtherAmount> getGasPrice() => _run((client) => client.getGasPrice());

  /// 当前首选端点（API key 已掩），供 UI 展示数据来源。
  String get currentUrlMasked => _maskApiKey(_urls.first);

  /// EIP-1559 费率历史：最近 10 块的 baseFee + 小费 p10/p50/p90。
  Future<Map<String, dynamic>> getFeeHistory() => _run(
        (client) => client.getFeeHistory(
          10,
          atBlock: eth.BlockNum.current(),
          rewardPercentiles: const [10, 50, 90],
        ),
      );

  /// 估算一笔普通转账的 gas（eth_estimateGas）。正常 EOA 收款方返回 21000；
  /// 异常账户（如实测 Sepolia 某账户需 ~20 万）返回实际所需值，供费轴展示
  /// 与发送共用（老板 2026-12-19）。失败抛错，调用方决定回退口径。
  Future<BigInt> estimateTransferGas({
    required String fromHex,
    required String toHex,
    required BigInt amountWei,
  }) async {
    // 2026-12-19 实测：eth_estimateGas 会校验「from 余额 >= value」，余额不足
    // 直接 OutOfFunds 失败。而异常收款方（实测某地址需 207647 gas）的 gas 与
    // value 强相关——value=0 只估到 15000，会严重低估手续费。
    // 策略：先带真实 from+value 估（最准）；失败（余额不足）时去掉 from 重试
    // ——节点不做 sender 余额检查，但仍按真实 value 走完整预演，拿到 207647。
    try {
      return await _run<BigInt>(
        (client) => client.estimateGas(
          sender: EthereumAddress.fromHex(fromHex),
          to: EthereumAddress.fromHex(toHex),
          value: EtherAmount.inWei(amountWei),
        ),
      );
    } catch (_) {
      // 余额不足等原因失败：去掉 from 绕开余额检查，保留真实 value 重试
      return _run<BigInt>(
        (client) => client.estimateGas(
          to: EthereumAddress.fromHex(toHex),
          value: EtherAmount.inWei(amountWei),
        ),
      );
    }
  }

  /// 估算一笔 ERC-20 transfer 的 gas（eth_estimateGas 预演合约调用）。
  /// 正常代币 ≈ 5 万上下（合约不同有差异），供费轴展示与发送共用
  /// （老板 2026-12-19：所有币种都给最准的估算）。失败抛错。
  Future<BigInt> estimateTokenTransferGas({
    required String fromHex,
    required String contractHex,
    required String toHex,
    required BigInt amount,
  }) async {
    final contract = _erc20Contract(contractHex);
    final data = contract.function('transfer').encodeCall([
      EthereumAddress.fromHex(toHex),
      amount,
    ]);
    // 不传 gasPrice（理由同 estimateTransferGas，审查 P3）。
    return _run<BigInt>(
      (client) => client.estimateGas(
        sender: EthereumAddress.fromHex(fromHex),
        to: EthereumAddress.fromHex(contractHex),
        data: data,
      ),
    );
  }

  /// 签名并发送 ETH 转账。返回 tx hash。
  ///
  /// [wallet] 出自 wallet_core.deriveEthereumCredentials；[toHex] 收款地址；
  /// [amountWei] 转账金额（wei，整数避免浮点误差）；[gasLimit] 留空先
  /// `eth_estimateGas` 估算（正常 EOA 转账即 21000），估算失败回退 21000——
  /// 防对方账户异常（如实测 Sepolia 某账户需 ~20 万 gas）导致白烧手续费
  /// （老板 2026-12-19）；合约调用由调用方传实际估算值。
  Future<String> sendTransfer({
    required EthWallet wallet,
    required String toHex, // 带 0x 或裸 40 位 hex（EthereumAddress.fromHex 均接受）
    required BigInt amountWei,
    BigInt? gasLimit,
    /// 调用方选定的 gas price（wei）；null = 由节点当前 eth_gasPrice 决定
    BigInt? gasPriceWei,
  }) async {
    final nonce = await getTransactionCount(wallet.address.with0x);
    final gasPrice = gasPriceWei != null
        ? EtherAmount.inWei(gasPriceWei)
        : await getGasPrice();
    // 发送前估算 gas（老板 2026-12-19）：普通 EOA 转账估出来就是 21000，行为
    // 不变；对方账户异常（如实测 Sepolia 某账户需 ~20 万）时自动给足，避免
    // 广播成功但执行失败、白烧 21000 gas 手续费。估算失败（端点不支持/超时）
    // 回退标准 21000，不因估算环节阻断发送。不传 gasPrice：带它节点会预校验
    // 「余额够 gas×price」，低余额用户预演失败→回退常量，失去真预估意义
    // （与 estimateTransferGas 同口径，审查 P3）。
    var maxGas = gasLimit?.toInt() ?? 21000;
    if (gasLimit == null) {
      try {
        final estimated = await _run<BigInt>(
          (client) => client.estimateGas(
            sender: EthereumAddress.fromHex(wallet.address.with0x),
            to: EthereumAddress.fromHex(toHex),
            value: EtherAmount.inWei(amountWei),
          ),
        );
        // 估算值加 10% 余量，防执行时状态漂移导致差一点不够
        maxGas = (estimated.toDouble() * 1.1).ceil();
      } catch (_) {
        // 回退 21000
      }
    }
    final tx = eth.Transaction(
      to: EthereumAddress.fromHex(toHex),
      value: EtherAmount.inWei(amountWei),
      gasPrice: gasPrice,
      maxGas: maxGas,
      nonce: nonce,
    );
    return _run(
      (client) => client.sendTransaction(
        wallet.privateKey,
        tx,
        chainId: chainId,
      ),
      // 节点已作答的拒绝（revert/不足额等）不是网络故障
      nodeError: WalletErrorCode.broadcastFailed,
    );
  }

  /// 按 dApp 提供的交易字段签名并广播（WalletConnect `eth_sendTransaction`）。
  /// 未给的 gas / gasPrice / nonce 由 web3dart 向节点补齐；EIP-1559 字段优先于
  /// legacy gasPrice（两者同给时清掉 gasPrice，避免构造出混合交易）。
  Future<String> sendWcTransaction({
    required EthWallet wallet,
    EthereumAddress? to,
    BigInt? valueWei,
    Uint8List? data,
    BigInt? gasLimit,
    BigInt? gasPriceWei,
    BigInt? maxFeePerGasWei,
    BigInt? maxPriorityFeePerGasWei,
    BigInt? nonce,
  }) async {
    final isEip1559 = maxFeePerGasWei != null || maxPriorityFeePerGasWei != null;
    final tx = eth.Transaction(
      from: wallet.address,
      to: to,
      value: valueWei != null ? EtherAmount.inWei(valueWei) : null,
      data: data,
      maxGas: gasLimit != null ? _bigIntToInt(gasLimit) : null,
      gasPrice: !isEip1559 && gasPriceWei != null
          ? EtherAmount.inWei(gasPriceWei)
          : null,
      maxFeePerGas: maxFeePerGasWei != null
          ? EtherAmount.inWei(maxFeePerGasWei)
          : null,
      maxPriorityFeePerGas: maxPriorityFeePerGasWei != null
          ? EtherAmount.inWei(maxPriorityFeePerGasWei)
          : null,
      nonce: nonce != null ? _bigIntToInt(nonce) : null,
    );
    return _run(
      (client) => client.sendTransaction(
        wallet.privateKey,
        tx,
        chainId: chainId,
      ),
      nodeError: WalletErrorCode.broadcastFailed,
    );
  }

  int _bigIntToInt(BigInt value) {
    if (value > BigInt.from(0x7fffffffffffffff)) {
      throw ArgumentError.value(value, 'value', '超出 int 范围');
    }
    return value.toInt();
  }

  /// 交易回执；null = 该交易还没进块（**轮询由调用方控制节奏**，本方法
  /// 只是单次 eth_getTransactionReceipt）。
  Future<eth.TransactionReceipt?> waitForReceipt(String hash) =>
      _run((client) => client.getTransactionReceipt(hash));

  /// ERC-20 合约句柄（[contractHex] 合约地址，with0x 形式）。
  eth.DeployedContract _erc20Contract(String contractHex) {
    final address = EthereumAddress.fromHex(contractHex);
    return eth.DeployedContract(
        eth.ContractAbi.fromJson(erc20AbiJson, 'ERC20'), address);
  }

  /// 代币 symbol（合约读取）。
  Future<String> getTokenSymbol(String contractHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _run(
      (client) => client.call(
          contract: contract, function: contract.function('symbol'), params: []),
    );
    return result.first as String;
  }

  /// 代币 name（合约读取）；部分老合约未实现 name()，失败返回 null。
  Future<String?> getTokenName(String contractHex) async {
    try {
      final contract = _erc20Contract(contractHex);
      final result = await _run(
        (client) => client.call(
            contract: contract, function: contract.function('name'), params: []),
      );
      final name = result.first as String;
      return name.isEmpty ? null : name;
    } catch (_) {
      return null; // name() 缺失或 revert 不是错误，symbol 才是必需项
    }
  }

  /// 代币 decimals（合约读取）。
  Future<int> getTokenDecimals(String contractHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _run(
      (client) => client.call(
        contract: contract,
        function: contract.function('decimals'),
        params: [],
      ),
    );
    return (result.first as BigInt).toInt();
  }

  /// 代币余额（最小单位，BigInt；展示时按 decimals 换算）。
  Future<BigInt> getTokenBalance(String contractHex, String addressHex) async {
    final contract = _erc20Contract(contractHex);
    final result = await _run(
      (client) => client.call(
        contract: contract,
        function: contract.function('balanceOf'),
        params: [EthereumAddress.fromHex(addressHex)],
      ),
    );
    return result.first as BigInt;
  }

  /// 签名并发送 ERC-20 转账（合约 transfer 调用）。返回 tx hash。
  ///
  /// [amount] 为代币最小单位（amountToken × 10^decimals）。
  Future<String> sendTokenTransfer({
    required EthWallet wallet,
    required String contractHex,
    required String toHex,
    required BigInt amount,
    /// 调用方选定的 gas price（wei）；null = 由节点当前 eth_gasPrice 决定
    BigInt? gasPriceWei,
    /// 调用方已有的 gas 估算值；null = 不额外设限（web3dart 按默认估算）
    BigInt? gasLimit,
  }) async {
    final contract = _erc20Contract(contractHex);
    final nonce = await getTransactionCount(wallet.address.with0x);
    final gasPrice = gasPriceWei != null
        ? EtherAmount.inWei(gasPriceWei)
        : await getGasPrice();
    final tx = eth.Transaction.callContract(
      contract: contract,
      function: contract.function('transfer'),
      parameters: [EthereumAddress.fromHex(toHex), amount],
      gasPrice: gasPrice,
      maxGas: gasLimit?.toInt(),
      nonce: nonce,
    );
    return _run(
      (client) => client.sendTransaction(
        wallet.privateKey,
        tx,
        chainId: chainId,
      ),
      // 节点已作答的拒绝（revert/不足额等）不是网络故障
      nodeError: WalletErrorCode.broadcastFailed,
    );
  }

  /// 释放各端点的 Web3Client 与共用的 http.Client。
  void dispose() {
    for (final client in _clients.values) {
      client.dispose(); // 只关事件过滤器/ws，不碰共用 http.Client
    }
    _http.close();
  }
}

/// wei ↔ ether 换算（1 ether = 10^18 wei）。
extension WeiFormatting on BigInt {
  /// 显示用小数字符串（ether），截断到 [fractionDigits] 位（不四舍五入，钱包惯例），
  /// 小数末尾的 0 省略不显示（老板 2026-12-09：1.100000 → 1.1；整数则不带小数点）。
  String toEtherString({int fractionDigits = 6}) {
    final weiPerEther = BigInt.from(10).pow(18);
    final whole = this ~/ weiPerEther;
    final frac =
        (this % weiPerEther) * BigInt.from(10).pow(fractionDigits) ~/
            weiPerEther;
    var fracStr = frac.toString().padLeft(fractionDigits, '0');
    fracStr = fracStr.replaceAll(RegExp(r'0+$'), ''); // 去小数尾零
    return fracStr.isEmpty ? '$whole' : '$whole.$fracStr';
  }

  /// ether 字符串 → wei（输入错误抛 FormatException，UI 层捕获提示）。
  static BigInt fromEtherString(String ether) {
    final trimmed = ether.trim();
    if (trimmed.isEmpty) throw const FormatException('empty amount');
    final parts = trimmed.split('.');
    if (parts.length > 2) throw const FormatException('too many dots');
    final whole = parts[0].isEmpty ? '0' : parts[0];
    if (whole.startsWith('-') || int.tryParse(whole) == null && whole != '0') {
      // 负号/非数字交由 BigInt.parse 抛 FormatException
    }
    final frac = (parts.length == 2 ? parts[1] : '').padRight(18, '0');
    if (parts.length == 2 && parts[1].length > 18) {
      throw const FormatException('too many fraction digits');
    }
    return BigInt.parse('$whole$frac');
  }
}

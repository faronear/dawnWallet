/// Solana 链的密钥派生、RPC 客户端与转账构建（老板 2026-12-26）。
///
/// 与 EVM/BTC/TON 并列的第四条链族：
/// - 地址 = Ed25519 公钥的 base58（32 字节，区分大小写），SLIP-44 coin type 501，
///   路径 `m/44'/501'/<index>'/0'`（Phantom/Solflare 同款）；
/// - 原生币 SOL 精度 9 位（lamports），基础费 5000 lamports/签名 + 可选优先费；
/// - SPL 代币没有链上 symbol/name：添加时由用户填符号，decimals 从 mint 读；
///   余额挂在 ATA（关联代币账户），收款方没有 ATA 时转账附带幂等创建指令
///   （需额外一次性 rent 押金，由发送方垫付）。
///
/// 派生是同步纯计算（复用 TON 已有的 blockchain_utils SLIP-0010 Ed25519），
/// 与 wallet_core.deriveAllAddresses 的 isolate 调用兼容；签名用 solana SDK
/// 的 Ed25519HDKeyPair.fromPrivateKeyBytes，只在发送时构造。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:solana/encoder.dart' show Instruction;
import 'package:solana/solana.dart' as sol;

import 'wallet_coin_store.dart' show isTestnetChain;
import 'wallet_error.dart';

/// Solana 主网公共 RPC（匿名、免 key；顺序即优先级）。
const List<String> solanaMainnetRpcs = [
  'https://api.mainnet-beta.solana.com',
  'https://solana-rpc.publicnode.com',
];

/// Solana Devnet 公共 RPC（匿名、免 key）。
const List<String> solanaDevnetRpcs = [
  'https://api.devnet.solana.com',
];

/// 链对应的全部 RPC 端点（按优先级，供自动回落）。
List<String> solanaRpcUrls(String chain) =>
    isTestnetChain(chain) ? solanaDevnetRpcs : solanaMainnetRpcs;

/// 链对应的首选 RPC 端点（UI 展示数据来源）。
String solanaRpcUrl(String chain) => solanaRpcUrls(chain).first;

/// 单条签名历史摘要（来自 getSignaturesForAddress）。
class SolanaSignatureInfo {
  const SolanaSignatureInfo({
    required this.signature,
    required this.slot,
    required this.err,
    required this.blockTime,
    required this.memo,
  });

  final String signature;
  final int slot;
  final Map<String, dynamic>? err;
  final int? blockTime;
  final String? memo;

  bool get failed => err != null;
}

/// 签名确认状态。
class SolanaSignatureStatus {
  const SolanaSignatureStatus({
    required this.slot,
    required this.confirmationStatus,
    required this.err,
  });

  final int slot;
  final String? confirmationStatus;
  final Map<String, dynamic>? err;

  bool get confirmed =>
      confirmationStatus == 'confirmed' || confirmationStatus == 'finalized';
}

/// Solana JSON-RPC 业务层错误（HTTP 200 但 error 字段非空）：invalid params、
/// sendTransaction preflight 模拟失败等与端点本身无关，换端点重试不仅掩盖
/// 真因，还会把同一笔已签名交易原样重发到第二端点（评审 2026-12-26 #7）。
///
/// 例外：429/503 是端点级限流/过载，换端点重试才有意义（429 表示交易未被
/// 该端点接受，对 sendTransaction 换端点也是安全的），由 [retryable] 区分。
class SolanaRpcError implements Exception {
  const SolanaRpcError(this.code, this.message);

  final int code;
  final dynamic message;

  /// 端点级限流/过载，允许在端点列表里继续回落。
  bool get retryable => code == 429 || code == 503;

  /// preflight 模拟报「账户余额低于免租下限」（-32002），例如给未激活地址
  /// 转少量 SOL。与 [SolanaRentBelowMinimumException] 共用同一友好文案。
  bool get isInsufficientRent =>
      code == -32002 &&
      '$message'.toLowerCase().contains('insufficient funds for rent');

  @override
  String toString() => 'Solana RPC error $code: $message';
}

/// 收款方当前余额加转账额仍低于 Solana 免租下限（0 字节系统账户）时抛出。
/// 只提示所需最低金额，绝不替用户改金额补足。
class SolanaRentBelowMinimumException implements Exception {
  const SolanaRentBelowMinimumException(this.minimumLamports);

  final int minimumLamports;
}

/// Solana JSON-RPC 客户端：一组端点 + 自动回落（与 EthRpcClient 同口径）。
class SolanaRpcClient {
  SolanaRpcClient({
    String? rpcUrl,
    List<String>? urls,
    http.Client? httpClient,
  })  : _urls = _dedupe([
          ?rpcUrl,
          ...?urls,
          if (rpcUrl == null && urls == null) ...solanaMainnetRpcs,
        ]),
        _http = httpClient ?? http.Client();

  final List<String> _urls;
  final http.Client _http;
  static const Duration _timeout = Duration(seconds: 20);

  static List<String> _dedupe(List<String> urls) => urls.toSet().toList();

  /// 当前首选端点（UI 展示数据来源）。
  String get currentUrl => _urls.first;

  Future<dynamic> _call(String method, [List<dynamic> params = const []]) async {
    Object? lastError;
    final urls = List.of(_urls); // 快照遍历，避免并发调整 _urls 打乱下标
    for (final url in urls) {
      try {
        final response = await _http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'jsonrpc': '2.0',
                'id': 1,
                'method': method,
                'params': params,
              }),
            )
            .timeout(_timeout);
        if (response.statusCode != 200) {
          throw Exception('HTTP ${response.statusCode}');
        }
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        if (decoded.containsKey('error')) {
          final err = decoded['error'];
          final code = err is Map<String, dynamic>
              ? ((err['code'] as num?)?.toInt() ?? 0)
              : 0;
          throw SolanaRpcError(
            code,
            err is Map<String, dynamic> ? (err['message'] ?? err) : err,
          );
        }
        if (_urls.first != url) {
          _urls
            ..remove(url)
            ..insert(0, url);
        }
        return decoded['result'];
      } on SolanaRpcError catch (error) {
        // 业务错误不换端点，只有 429/503 限流允许回落（评审 2026-12-26 #7）
        if (!error.retryable) rethrow;
        lastError = error;
      } catch (error) {
        lastError = error;
      }
    }
    throw WalletError(WalletErrorCode.network, '$lastError');
  }

  /// 原生 SOL 余额（lamports）。
  Future<int> getBalanceLamports(String address) async {
    final result = await _call('getBalance', [
      address,
      {'commitment': 'confirmed'},
    ]) as Map<String, dynamic>;
    return (result['value'] as num).toInt();
  }

  /// SPL 代币余额（最小单位）。取 owner 在该 mint 下第一个 token account
  /// （通常是 ATA）的 tokenAmount.amount。
  Future<BigInt> getTokenBalanceRaw(String owner, String mint) async {
    final result = await _call('getTokenAccountsByOwner', [
      owner,
      {'mint': mint},
      {'encoding': 'jsonParsed', 'commitment': 'confirmed'},
    ]) as Map<String, dynamic>;
    final accounts = result['value'] as List<dynamic>? ?? const [];
    if (accounts.isEmpty) return BigInt.zero;
    final parsed = accounts.first['account']['data']['parsed']
        as Map<String, dynamic>;
    return BigInt.parse(
      (parsed['info']['tokenAmount'] as Map<String, dynamic>)['amount']
          as String,
    );
  }

  /// 指定账户是否已存在（用于判断推导出的 ATA 是否需要附带创建指令；
  /// 不能只查「owner 有没有该 mint 的 token account」，旧版非 ATA 账户会误判）。
  Future<bool> hasTokenAccount(String address) async {
    final result = await _call('getAccountInfo', [
      address,
      {'encoding': 'base64', 'commitment': 'confirmed'},
    ]) as Map<String, dynamic>;
    return result['value'] != null;
  }

  /// 0 字节系统账户的当前免租下限（lamports）。费率会随网络升级变化，
  /// 不要硬编码——官方要求向 RPC 现查。
  Future<int> getMinimumBalanceForRentExemption(int dataLen) async =>
      await _call('getMinimumBalanceForRentExemption', [
        dataLen,
        {'commitment': 'confirmed'},
      ]) as int;

  /// 从 SPL mint account 读取 decimals（Borsh 布局偏移 44 的 u8）。
  Future<int> getMintDecimals(String mint) async {
    final result = await _call('getAccountInfo', [
      mint,
      {'encoding': 'base64', 'commitment': 'confirmed'},
    ]) as Map<String, dynamic>;
    final value = result['value'] as Map<String, dynamic>?;
    if (value == null) throw const FormatException('mint account not found');
    final data = value['data'] as List<dynamic>;
    final bytes = base64.decode(data.first as String);
    if (bytes.length < 45) throw const FormatException('invalid mint account');
    return bytes[44];
  }

  /// 最近 blockhash（交易签名与防重放）。
  Future<String> getLatestBlockhash() async {
    final result = await _call('getLatestBlockhash', [
      {'commitment': 'confirmed'},
    ]) as Map<String, dynamic>;
    return (result['value'] as Map<String, dynamic>)['blockhash'] as String;
  }

  /// 广播已签名交易（base64），返回交易签名（base58）。
  Future<String> sendEncodedTransaction(String encoded) async =>
      await _call('sendTransaction', [
        encoded,
        {'encoding': 'base64', 'preflightCommitment': 'confirmed'},
      ]) as String;

  /// 单次查询签名状态；null = 节点尚未见到。
  Future<SolanaSignatureStatus?> getSignatureStatus(String signature) async {
    final result = await _call('getSignatureStatuses', [
      [signature],
      {'searchTransactionHistory': true},
    ]) as Map<String, dynamic>;
    final list = result['value'] as List<dynamic>? ?? const [];
    if (list.isEmpty || list.first == null) return null;
    final status = list.first as Map<String, dynamic>;
    return SolanaSignatureStatus(
      slot: (status['slot'] as num).toInt(),
      confirmationStatus: status['confirmationStatus'] as String?,
      err: status['err'] as Map<String, dynamic>?,
    );
  }

  /// 轮询确认（最多 [timeout]，每 2s 一次）；返回是否确认成功。
  Future<bool> waitForConfirmation(
    String signature, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      try {
        final status = await getSignatureStatus(signature);
        if (status != null) {
          if (status.err != null) return false;
          if (status.confirmed) return true;
        }
      } catch (_) {
        // 单次查询失败继续轮询，最终超时由调用方按「未核实」处理
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  /// 地址签名历史（按时间倒序，游标为上一个签名）。
  Future<List<SolanaSignatureInfo>> getSignaturesForAddress(
    String address, {
    int limit = 20,
    String? before,
  }) async {
    final result = await _call('getSignaturesForAddress', [
      address,
      {
        'limit': limit,
        'before': ?before,
        'commitment': 'confirmed',
      },
    ]) as List<dynamic>;
    return result.map((entry) {
      final map = entry as Map<String, dynamic>;
      return SolanaSignatureInfo(
        signature: map['signature'] as String,
        slot: (map['slot'] as num).toInt(),
        err: map['err'] as Map<String, dynamic>?,
        blockTime: (map['blockTime'] as num?)?.toInt(),
        memo: map['memo'] as String?,
      );
    }).toList();
  }

  /// 单笔交易详情（jsonParsed），用于历史金额/手续费/对方地址解析。
  Future<Map<String, dynamic>?> getTransaction(String signature) async {
    final result = await _call('getTransaction', [
      signature,
      {
        'encoding': 'jsonParsed',
        'commitment': 'confirmed',
        'maxSupportedTransactionVersion': 1,
      },
    ]) as Map<String, dynamic>?;
    return result;
  }

  void dispose() => _http.close();
}

/// 原生 SOL 转账前预检免租下限：Solana 要求新创建的收款系统账户余额达到
/// 免租下限，否则 preflight 会报 -32002「account (1) with insufficient
/// funds for rent」。不达限时抛 [SolanaRentBelowMinimumException] 交 UI 提示，
/// 不自动补足金额、也不白发签名。
Future<void> ensureSolanaRentExemptRecipient({
  required SolanaRpcClient client,
  required String toAddress,
  required int amountLamports,
}) async {
  // 两路 RPC 相互独立，并行拉取省一趟往返（2026-12-28 评审 P3）
  final (minimum, recipientBalance) = await (
    client.getMinimumBalanceForRentExemption(0),
    client.getBalanceLamports(toAddress),
  ).wait;
  if (recipientBalance + amountLamports < minimum) {
    throw SolanaRentBelowMinimumException(minimum);
  }
}

/// 签名并广播 SOL 原生转账，返回交易签名。
Future<String> sendSolanaTransfer({
  required SolanaRpcClient client,
  required List<int> privateKeyBytes,
  required String toAddress,
  required BigInt amountLamports,
}) async {
  final signer = await sol.Ed25519HDKeyPair.fromPrivateKeyBytes(
    privateKey: privateKeyBytes,
  );
  final instruction = sol.SystemInstruction.transfer(
    fundingAccount: signer.publicKey,
    recipientAccount: sol.Ed25519HDPublicKey.fromBase58(toAddress),
    lamports: amountLamports.toInt(),
  );
  final message = sol.Message(instructions: [instruction]);
  final blockhash = await client.getLatestBlockhash();
  final signed = await signer.signMessage(
    message: message,
    recentBlockhash: blockhash,
  );
  return client.sendEncodedTransaction(signed.encode());
}

/// 签名并广播 SPL 代币转账（自动为收款方幂等创建 ATA），返回交易签名。
Future<String> sendSolanaTokenTransfer({
  required SolanaRpcClient client,
  required List<int> privateKeyBytes,
  required String mintAddress,
  required String toAddress,
  required BigInt amountRaw,
  required int decimals,
}) async {
  final signer = await sol.Ed25519HDKeyPair.fromPrivateKeyBytes(
    privateKey: privateKeyBytes,
  );
  final mint = sol.Ed25519HDPublicKey.fromBase58(mintAddress);
  final recipient = sol.Ed25519HDPublicKey.fromBase58(toAddress);
  final senderAta = await sol.findAssociatedTokenAddress(
    owner: signer.publicKey,
    mint: mint,
  );
  final recipientAta = await sol.findAssociatedTokenAddress(
    owner: recipient,
    mint: mint,
  );
  final instructions = <Instruction>[];
  if (!await client.hasTokenAccount(recipientAta.toBase58())) {
    // 收款方推导出的 ATA 未初始化：由发送方垫付一次性 rent 押金创建（幂等）
    instructions.add(
      sol.AssociatedTokenAccountInstruction.createAccountIdempotent(
        funder: signer.publicKey,
        address: recipientAta,
        owner: recipient,
        mint: mint,
      ),
    );
  }
  instructions.add(
    sol.TokenInstruction.transferChecked(
      amount: amountRaw.toInt(),
      decimals: decimals,
      source: senderAta,
      mint: mint,
      destination: recipientAta,
      owner: signer.publicKey,
    ),
  );
  final message = sol.Message(instructions: instructions);
  final blockhash = await client.getLatestBlockhash();
  final signed = await signer.signMessage(
    message: message,
    recentBlockhash: blockhash,
  );
  return client.sendEncodedTransaction(signed.encode());
}

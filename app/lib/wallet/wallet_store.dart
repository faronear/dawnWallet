/// 助记词账户的持久化存储（2026-12-03，阶段1）。
///
/// 安全模型（todo.md 概念：一份助记词 = 一个账户）：
/// - **助记词明文**只存 flutter_secure_storage（iOS Keychain / Android Keystore /
///   桌面等价物），绝不进 SQLite / SharedPreferences / 日志；
/// - 派生索引（卡号序号）等非敏感元数据跟助记词同条目放 JSON；
/// - 余额缓存不在这里；派生地址缓存（公开数据）2026-12-12 起也存这里——
///   与助记词同条目保证一致性，且省去每次开 app 的几十~几百 ms 派生
///   （读取处用助记词指纹校验，助记词变更即失效重算）。
///
/// 复用 SecureStore（data/secure_store.dart）的前缀与平台配置；wallet 前缀
/// 独立于聊天密钥（`accounts.` 段），互不可见。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../data/secure_store.dart';
import 'coin_sheet_draft_store.dart';
import 'coin_sheet_history_store.dart';
import 'coin_sheet_runtime_store.dart';
import 'faucet_feedback_store.dart';
import 'send_progress_store.dart';
import 'wallet_core.dart';

class WalletStore {
  WalletStore._();

  /// Keychain 里账户整包 JSON 的 key（wallet_coin_store 迁移旧隐藏币数据用）。
  static const accountsKey = _accountsKey;

  static const _accountsKey = 'accounts';

  /// 内存缓存：读一次 Keychain 后进程内复用（写入总是整包覆盖）。
  static Map<String, WalletAccount>? _cache;

  /// 清内存缓存（整机清空后调用；Keychain 条目由调用方负责删除）。
  static void clearInMemory() => _cache = null;

  /// 该币生效的 TON 抽屉版本（0=V5R1 1=V4R2）：草稿优先，没落过选择器时
  /// 按账户助记词格式取默认值——多链 BIP39 账户 V5、原生 TON 账户 V4。
  ///
  /// 默认值只在这里定义（2026-12-14 老板拍板）：币种弹层、资产页原生卡、
  /// jetton 卡都走这一处，别在调用点各写一份三元表达式。用户改选后一律
  /// 以草稿为准（0 也是有效值，别当成"未设置"）。
  static int tonVersionFor(WalletAccount account, String coinKey) =>
      CoinSheetDraftStore.tonVersionFor(
        buildProgressKey(account.id, coinKey),
        tonNative: account.credentialType == credentialTypeTonNative,
      );

  /// 清掉全部进程级会话缓存（硬重置本地数据后调用，2026-12-14 评审）：
  /// 弹层草稿/余额槽/转账与领水反馈都是按「账户id|」前缀分键的静态 store，
  /// 重置删掉了账户却没人清它们，旧键会留在内存里，下一次弹层 dispose 还会
  /// 把旧草稿写回新库。[clearInMemory] 只管账户缓存，这里补齐其余四个。
  static void clearSessionCaches() {
    CoinSheetDraftStore.clearAll();
    CoinSheetFormDraftStore.clearAll();
    CoinSheetRuntimeStore.clearAll();
    CoinSheetHistoryStore.clearAll();
    SendProgressStore.clearAll();
    FaucetFeedbackStore.clearAll();
  }

  /// 派生地址缓存的指纹：只取能改变派生结果的两个输入。
  /// 当前 [deriveAllAddresses] 只用 mnemonic（index 固定 0），但把 passphrase
  /// 一并纳入，将来若接入第 25 词也能自动让旧缓存失效、不会读到错地址。
  /// 不落助记词原文——Keychain 里本就有，这里只存不可逆短哈希做自校验。
  /// 地址缓存结构版本：结构变了（字段增删/语义变）就 +1，让老缓存自动作废
  /// 重算一次，不用给每个调用方加「字段缺失」判断（2026-12-13 加 TON 两版
  /// 地址写法时碰到过：加字段后老缓存缺值，弹层会一直走现算）。v3 = 2026-
  /// 12-14 加 BTC P2SH-P2WPKH 地址；v4 = 2026-12-14 加 Taproot 地址；
  /// v5 = 2026-12-26 加 Solana 地址。
  static const String derivedSchemaVersion = 'v5';

  static String derivedFingerprint(String mnemonic, String passphrase) =>
      sha256
          .convert(utf8.encode('$derivedSchemaVersion\u0000$mnemonic\u0000$passphrase'))
          .toString();

  /// 观察地址账户的地址缓存指纹：只看公开地址与所属链，与助记词派生隔离。
  static String watchDerivedFingerprint(String address, String chain) => sha256
      .convert(utf8.encode('watchOnly\u0000$derivedSchemaVersion\u0000$chain\u0000$address'))
      .toString();

  /// 读取全部账户（id → 账户）。无账户返回空 map。
  static Future<Map<String, WalletAccount>> loadAccounts() async {
    if (_cache != null) return _cache!;
    final raw = await SecureStore.read(_accountsKey);
    if (raw == null || raw.isEmpty) {
      _cache = {};
      return _cache!;
    }
    final list = (jsonDecode(raw) as List)
        .map((e) => WalletAccount.fromJson(e as Map<String, dynamic>))
        .toList();
    _cache = {for (final a in list) a.id: a};
    return _cache!;
  }

  /// 新增/更新账户（按 id 覆盖）。
  static Future<void> saveAccount(WalletAccount account) async {
    final accounts = await loadAccounts();
    accounts[account.id] = account;
    await _flush(accounts);
  }

  /// 整包保存（拖拽排序用：顺序变了要一次写回全部账户）。
  static Future<void> saveAll(List<WalletAccount> accounts) async {
    await _flush({for (final a in accounts) a.id: a});
  }

  /// 删除账户。同时清掉该账户在所有进程级会话缓存里的状态（弹层草稿/
  /// 余额槽/转账与领水反馈，2026-12-14）：键都以「账户id|」开头，统一按
  /// 前缀清理，删账户不会留下幽灵状态。
  static Future<void> deleteAccount(String id) async {
    final accounts = await loadAccounts();
    accounts.remove(id);
    await _flush(accounts);
    await CoinSheetDraftStore.clearAccount(id);
    CoinSheetFormDraftStore.clearAccount(id);
    CoinSheetRuntimeStore.clearAccount(id);
    CoinSheetHistoryStore.clearAccount(id);
    SendProgressStore.clearAccount(id);
    FaucetFeedbackStore.clearAccount(id);
  }

  static Future<void> _flush(Map<String, WalletAccount> accounts) async {
    final raw = jsonEncode(accounts.values.map((a) => a.toJson()).toList());
    await SecureStore.write(_accountsKey, raw);
    _cache = accounts;
  }

  /// 队列尾指针（老板 2026-12-12 审查 P3）：updateAccount 的读-改-写必须
  /// 串行化，否则两个并发更新会各自基于旧快照整包覆盖，互相丢字段。
  static Future<void> _updateQueue = Future.value();

  /// 原子更新单个账户（老板 2026-12-12 审查 P3）：读-改-写在队列里串行
  /// 执行，回调拿到的总是最新快照，并发保存不再互相覆盖（改名/排序/
  /// 派生缓存回写共用此入口）。账户不存在时回调返回 null 即跳过写入。
  static Future<void> updateAccount(
    String id,
    WalletAccount? Function(WalletAccount) mutate,
  ) {
    _updateQueue = _updateQueue.then((_) async {
      final accounts = await loadAccounts();
      final current = accounts[id];
      if (current == null) return; // 账户期间被删
      final updated = mutate(current);
      if (updated == null) return;
      accounts[id] = updated;
      await _flush(accounts);
    });
    return _updateQueue;
  }
}

/// 账户凭据类型（2026-12-26 由 mnemonicFormat 重命名；旧字段名只涵盖助记词，
/// 而私钥/观察地址账户根本没有助记词）：bip39 = 标准多链助记词账户；
/// tonNative = TON 原生助记词（wallet.ton.org/Tonkeeper 同源），仅 TON 链；
/// privateKey = 32 字节 secp256k1 私钥 hex（2026-12-15），EVM + BTC 两用，
/// TON 不显示；watchOnly = 仅公开地址、无任何凭据（2026-12-26），只读不可交易。
/// 四者是「一个账户一份根凭据（或无凭据）」的并列账号，共用 Keychain
/// 里的 accounts 条目——`mnemonic` 对私钥账户存的是规范化 64 位小写 hex，
/// 对观察账户为空串。
const String credentialTypeBip39 = 'bip39';
const String credentialTypeTonNative = 'tonNative';
const String credentialTypePrivateKey = 'privateKey';
const String credentialTypeWatchOnly = 'watchOnly';

/// 私钥账户（[mnemonic] 存 hex 而非助记词）的单一判定入口。
bool isPrivateKeyAccount(WalletAccount account) =>
    account.credentialType == credentialTypePrivateKey;

/// 观察地址账户（[mnemonic] 为空、只存公开地址，不能签名/交易）的单一判定入口。
bool isWatchOnlyAccount(WalletAccount account) =>
    account.credentialType == credentialTypeWatchOnly;

/// 一个账户的持久化元数据。凭据本体也在 JSON 里（整包进 Keychain；
/// 观察账户的 [mnemonic] 为空串，只有公开地址）。
class WalletAccount {
  const WalletAccount({
    required this.id,
    required this.name,
    required this.mnemonic,
    required this.nextIndex,
    this.passphrase = '',
    this.order = 0,
    this.createdAt,
    this.derivedAddresses,
    this.derivedFingerprint,
    this.credentialType = credentialTypeBip39,
    this.watchAddress = '',
    this.watchChain = '',
  });

  /// 从 JSON 构建。[createdAt] 缺省（老条目）时回退 Unix epoch（无法确知）。
  factory WalletAccount.fromJson(Map<String, dynamic> json) {
    final ms = (json['createdAt'] as num?)?.toInt();
    return WalletAccount(
      id: json['id'] as String,
      name: json['name'] as String,
      mnemonic: json['mnemonic'] as String,
      nextIndex: (json['nextIndex'] as num?)?.toInt() ?? 0,
      passphrase: (json['passphrase'] as String?) ?? '',
      order: (json['order'] as num?)?.toInt() ?? 0,
      createdAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
      derivedAddresses: _parseDerivedCache(json['derivedAddresses']),
      derivedFingerprint: json['derivedFingerprint'] as String?,
      // 兼容 2026-12-26 之前落盘的旧键 'mnemonicFormat'，存量账户无损升级
      credentialType:
          (json['credentialType'] as String?) ??
          (json['mnemonicFormat'] as String?) ??
          credentialTypeBip39,
      watchAddress: (json['watchAddress'] as String?) ?? '',
      watchChain: (json['watchChain'] as String?) ?? '',
    );
  }

  /// 账户标识：助记词指纹（创建时生成一次的短随机串，非助记词哈希——
  /// 避免登录态里出现"同一助记词"的可关联性）。
  final String id;

  /// 用户可编辑的账户名（资产页左上角）。
  final String name;

  /// 凭据本体：助记词明文（英文词组，空格分隔）或私钥 hex；
  /// 观察账户为空串。只存在于 Keychain。
  final String mnemonic;

  /// 下一个卡号序号（BIP44 index；0 = 默认卡号已派生）。
  final int nextIndex;

  /// BIP39 第 25 词（passphrase），默认空。
  final String passphrase;

  /// 排序序号（我的账户列表拖拽排序；0 = 未排序，按创建时间兜底）。
  final int order;

  /// 创建时刻（资产卡片右侧展示 yyyy-mm-dd）。老条目缺省为 null → 显示 '—'。
  final DateTime? createdAt;

  /// 长期保存的派生地址缓存（公开数据，与助记词同条目）。读取处必须用
  /// [derivedFingerprint] 自校验后才可信；null = 尚未缓存或指纹不匹配。
  final DerivedAddressSet? derivedAddresses;

  /// 写入地址缓存时的助记词指纹（见 WalletStore.derivedFingerprint）。
  final String? derivedFingerprint;

  /// 账户凭据类型：[credentialTypeBip39] / [credentialTypeTonNative] /
  /// [credentialTypePrivateKey] / [credentialTypeWatchOnly]。
  /// 持久化键在 2026-12-26 由 'mnemonicFormat' 更名为 'credentialType'，
  /// [WalletAccount.fromJson] 同时兼容旧键。
  final String credentialType;

  /// 观察地址（仅 watchOnly 账户；公开数据，[mnemonic] 为空串）。
  final String watchAddress;

  /// 观察地址所属链（如 `ethereum` / `bitcoin` / `ton-testnet`）。
  final String watchChain;

  /// 复制账户并覆盖指定字段。只改 name 等单字段时用 copyWith，
  /// 避免手写整包漏字段（曾漏 order 把账户排序重置成 0，老板 2026-12-08）。
  WalletAccount copyWith({
    String? id,
    String? name,
    String? mnemonic,
    int? nextIndex,
    String? passphrase,
    int? order,
    DateTime? createdAt,
    DerivedAddressSet? derivedAddresses,
    String? derivedFingerprint,
    String? credentialType,
    String? watchAddress,
    String? watchChain,
  }) =>
      WalletAccount(
        id: id ?? this.id,
        name: name ?? this.name,
        mnemonic: mnemonic ?? this.mnemonic,
        nextIndex: nextIndex ?? this.nextIndex,
        passphrase: passphrase ?? this.passphrase,
        order: order ?? this.order,
        createdAt: createdAt ?? this.createdAt,
        derivedAddresses: derivedAddresses ?? this.derivedAddresses,
        derivedFingerprint: derivedFingerprint ?? this.derivedFingerprint,
        credentialType: credentialType ?? this.credentialType,
        watchAddress: watchAddress ?? this.watchAddress,
        watchChain: watchChain ?? this.watchChain,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mnemonic': mnemonic,
        'nextIndex': nextIndex,
        'passphrase': passphrase,
        'order': order,
        'createdAt': createdAt?.millisecondsSinceEpoch,
        if (derivedAddresses != null) 'derivedAddresses': derivedAddresses!.toJson(),
        if (derivedFingerprint != null) 'derivedFingerprint': derivedFingerprint,
        if (credentialType != credentialTypeBip39) 'credentialType': credentialType,
        if (watchAddress.isNotEmpty) 'watchAddress': watchAddress,
        if (watchChain.isNotEmpty) 'watchChain': watchChain,
      };
}

/// 解析持久化的派生地址缓存（老板 2026-12-12 审查 P3）：任何解析失败
///（格式变更/截断写入/缺键）都降级为 null——缓存是纯优化数据，坏了就当
/// 没存过重新派生，绝不能让 loadAccounts 抛异常导致账户加载失败。
DerivedAddressSet? _parseDerivedCache(dynamic json) {
  if (json is! Map<String, dynamic>) return null;
  try {
    return DerivedAddressSet.fromJson(json);
  } catch (_) {
    return null;
  }
}

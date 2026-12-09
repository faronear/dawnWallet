/// 助记词账户的持久化存储（2026-12-03，阶段1）。
///
/// 安全模型（todo.md 概念：一份助记词 = 一个账户）：
/// - **助记词明文**只存 flutter_secure_storage（iOS Keychain / Android Keystore /
///   桌面等价物），绝不进 SQLite / SharedPreferences / 日志；
/// - 派生索引（卡号序号）等非敏感元数据跟助记词同条目放 JSON；
/// - 余额/地址缓存等公开数据不在这里（将来归本地库）。
///
/// 复用 SecureStore（data/secure_store.dart）的前缀与平台配置；wallet 前缀
/// 独立于聊天密钥（`accounts.` 段），互不可见。
library;

import 'dart:convert';

import '../data/secure_store.dart';

class WalletStore {
  WalletStore._();

  static const _accountsKey = 'accounts';

  /// 内存缓存：读一次 Keychain 后进程内复用（写入总是整包覆盖）。
  static Map<String, WalletAccount>? _cache;

  /// 清内存缓存（整机清空后调用；Keychain 条目由调用方负责删除）。
  static void clearInMemory() => _cache = null;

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

  /// 删除账户。
  static Future<void> deleteAccount(String id) async {
    final accounts = await loadAccounts();
    accounts.remove(id);
    await _flush(accounts);
  }

  static Future<void> _flush(Map<String, WalletAccount> accounts) async {
    final raw = jsonEncode(accounts.values.map((a) => a.toJson()).toList());
    await SecureStore.write(_accountsKey, raw);
    _cache = accounts;
  }
}

/// 一个助记词账户的持久化元数据。助记词本体也在 JSON 里（整包进 Keychain）。
class WalletAccount {
  const WalletAccount({
    required this.id,
    required this.name,
    required this.mnemonic,
    required this.nextIndex,
    this.passphrase = '',
    this.hiddenCoins = const [],
    this.order = 0,
    this.createdAt,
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
      hiddenCoins: (json['hidden_coins'] as List?)
          ?.map((e) => e as String)
          .toList() ??
          const [],
      order: (json['order'] as num?)?.toInt() ?? 0,
      createdAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  /// 账户标识：助记词指纹（创建时生成一次的短随机串，非助记词哈希——
  /// 避免登录态里出现"同一助记词"的可关联性）。
  final String id;

  /// 用户可编辑的账户名（资产页左上角）。
  final String name;

  /// 助记词明文（英文词组，空格分隔）。只存在于 Keychain。
  final String mnemonic;

  /// 下一个卡号序号（BIP44 index；0 = 默认卡号已派生）。
  final int nextIndex;

  /// BIP39 第 25 词（passphrase），默认空。
  final String passphrase;

  /// 用户隐藏的币种 key（`chain:合约地址` 或 `chain:symbol`，见 WalletCoin.key）。
  /// 每个账户独立——隐藏只影响该账户的资产列表展示。
  final List<String> hiddenCoins;

  /// 排序序号（我的账户列表拖拽排序；0 = 未排序，按创建时间兜底）。
  final int order;

  /// 创建时刻（资产卡片右侧展示 yyyy-mm-dd）。老条目缺省为 null → 显示 '—'。
  final DateTime? createdAt;

  /// 复制账户并覆盖指定字段。只改 hiddenCoins 等单字段时用 copyWith，
  /// 避免手写整包漏字段（曾漏 order 把账户排序重置成 0，老板 2026-12-08）。
  WalletAccount copyWith({
    String? id,
    String? name,
    String? mnemonic,
    int? nextIndex,
    String? passphrase,
    List<String>? hiddenCoins,
    int? order,
    DateTime? createdAt,
  }) =>
      WalletAccount(
        id: id ?? this.id,
        name: name ?? this.name,
        mnemonic: mnemonic ?? this.mnemonic,
        nextIndex: nextIndex ?? this.nextIndex,
        passphrase: passphrase ?? this.passphrase,
        hiddenCoins: hiddenCoins ?? this.hiddenCoins,
        order: order ?? this.order,
        createdAt: createdAt ?? this.createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mnemonic': mnemonic,
        'nextIndex': nextIndex,
        'passphrase': passphrase,
        'hidden_coins': hiddenCoins,
        'order': order,
        'createdAt': createdAt?.millisecondsSinceEpoch,
      };
}

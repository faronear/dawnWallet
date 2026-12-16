/// 弹层表单草稿（2026-12-14）：翻页不再依赖 keepAlive——虚拟副本可以无限
/// 翻，保活会让访问过的每一页（连同 3 个 TextEditingController 和可能的
/// HTTP 连接池）常驻。翻走时页面被销毁，这里记住用户填了一半的东西，翻回
/// 或重开时恢复；不含任何链上状态（余额/进度另有 SendProgressStore 等进程
/// 级 store）。
///
/// 草稿拆两层（2026-12-14 重构）：
/// - 币种级 `账户|coin.key`：地址格式/合约版本**选择器**、tab、费率档位。
///   选择器必须在币种级——读草稿时还不知道地址，键里带地址就查不到它；
/// - 地址级 `账户|coin.key|地址`（见 [CoinSheetFormDraftStore]）：转账表单
///   内容（收款地址/金额/附言），随 SegWit/Legacy、V5/V4 各存各的。
///
/// 持久化（2026-12-14 老板拍板）：**选择器**（地址格式/合约版本）落
/// LocalDatabase AppState（纯 UI 元数据，不进 Keychain），下次启动弹层
/// 停在上次选的抽屉；表单内容与 tab/费率档是会话级的，不落盘。
library;

import 'dart:convert';

import '../data/local_database.dart';
import 'fee_tier.dart';

/// 币种级草稿：地址类型选择器 + 弹层 UI 偏好。
class CoinSheetDraft {
  CoinSheetDraft();

  /// 底部标签 0=收款 1=转账 2=历史。
  int? tab;

  /// BTC 费率档位。
  FeeTier? feeTier;

  /// 自定义档的费率（BTC sat/vB，可为小数）：只存档位的话，恢复出 custom
  /// 却没有数字，只能回退 normal（2026-12-15 审查：用户拖出来的费率不该随
  /// 弹层丢掉）。
  double? customFeeRate;

  /// 自定义档的 EVM gas price（gwei）；与 [customFeeRate] 按链二选一使用。
  double? customEvmFeeGwei;

  /// 自定义档的 TON jetton 押金（TON）；与上面两个按链二选一使用。
  double? customTonDeposit;

  /// BTC 收款地址格式 0=SegWit 1=Legacy 2=P2SH。
  int? btcAddressType;

  /// TON 合约版本 0=V5 1=V4。
  int? tonContractVersion;
}

/// 地址级草稿：转账表单内容（随地址类型各存各的）。
class CoinSheetFormDraft {
  CoinSheetFormDraft();

  /// 转账表单：对方地址 / 金额 / TON 附言。
  String? to;
  String? amount;
  String? comment;
}

class CoinSheetDraftStore {
  CoinSheetDraftStore._();

  static final Map<String, CoinSheetDraft> _records = {};

  /// 选择器持久化在 LocalDatabase AppState（纯 UI 元数据，不进 Keychain，
  /// 与 wallet.hiddenCoins 同款读写模式）。
  static const _persistKey = 'wallet.coinSheetDrawers';
  static LocalDatabase get _db => LocalDatabase.shared;

  /// 取该币的草稿；没有就建一份（空草稿 = 各字段用默认值）。
  static CoinSheetDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetDraft.new);

  static CoinSheetDraft? get(String key) => _records[key];

  static void clear(String key) => _records.remove(key);

  /// 启动时把持久化的选择器读进内存（main 里调用；表单内容不持久化）。
  static Future<void> load() async {
    final row = await (_db.select(_db.appState)
          ..where((s) => s.key.equals(_persistKey)))
        .getSingleOrNull();
    if (row == null || row.value.isEmpty) return;
    final raw = jsonDecode(row.value) as Map<String, dynamic>;
    raw.forEach((key, v) {
      final map = v as Map<String, dynamic>;
      final draft = ensure(key);
      draft.btcAddressType = (map['btc'] as num?)?.toInt();
      draft.tonContractVersion = (map['ton'] as num?)?.toInt();
    });
  }

  /// 该币生效的 TON 合约版本（0=V5 1=V4）：草稿优先，没存过按账户助记词
  /// 格式取默认值——原生 TON 助记词账户默认 V4R2（wallet.ton.org 同源口径，
  /// 派生层的友好地址也取 V4），多链 BIP39 账户默认 V5R1（Tonkeeper 风格）。
  ///
  /// 弹层（[ensure] 之后的 initState）与资产页共用这一处判断（2026-12-14
  /// 评审）：此前资产页恒默认 0，于是**还没落过选择器**时，原生账户的卡片
  /// 去查 V5，而弹层/领水/转账的默认落点是 V4——首笔收款进 V4 后卡片恒
  /// 显示 0，直到用户打开一次弹层把选择器落盘。
  ///
  /// 注意只有「没存过」才走这里的默认值：用户把原生账户改成 V5 优先并
  /// 持久化后，草稿里就是 0（不是 null），两边一致跟着草稿走（0 也优先于
  /// 默认值，别把它当成"未设置"）。
  static int tonVersionFor(String key, {required bool tonNative}) =>
      _records[key]?.tonContractVersion ?? (tonNative ? 1 : 0);

  /// 持久化写回串行化（2026-12-14 评审）：[persistSelector] 是「读整表 →
  /// 改自己那份 → 写回整表」，弹层翻走时相邻页接连 dispose、切抽屉也会
  /// 连写，两笔交错就会互相覆盖丢写。全部写回排成一条队列。
  static Future<void> _writeQueue = Future<void>.value();

  /// 队列代次：硬重置后自增，把重置前排队、尚未执行的写回作废（否则它们
  /// 会带着旧账户键写进新的持久化层）。
  static int _generation = 0;

  static Future<void> _enqueue(void Function(Map<String, dynamic> map) mutate) {
    final generation = _generation;
    final next = _writeQueue.then((_) async {
      if (generation != _generation) return;
      final map = await _loadPersisted();
      mutate(map);
      await _db.into(_db.appState).insertOnConflictUpdate(
            AppStateCompanion.insert(key: _persistKey, value: jsonEncode(map)),
          );
    });
    // 写失败不抛给调用方（纯 UI 元数据，dispose 里是 fire-and-forget，
    // 异常逃成未捕获异步错误只会污染日志与测试），但队列要继续可用。
    // 返回同样被兜住的 future：即便未来有调用方 await，也不会收到原始异常
    // （2026-12-14 评审）。
    _writeQueue = next.catchError((_) {});
    return _writeQueue;
  }

  /// 把 [key] 的选择器写进持久化层（抽屉切换/弹层销毁时调用；
  /// fire-and-forget）。写回时重读当前草稿——排队期间用户可能又切了，落盘
  /// 要最新值。选择器都为空的币（EVM 等）删掉条目，别让持久化表为每个
  /// 打开过的币留一条空记录（2026-12-14 评审）。
  static Future<void> persistSelector(String key) => _enqueue((map) {
        final draft = _records[key];
        if (draft == null ||
            (draft.btcAddressType == null &&
                draft.tonContractVersion == null)) {
          map.remove(key);
          return;
        }
        map[key] = {
          if (draft.btcAddressType != null) 'btc': draft.btcAddressType,
          if (draft.tonContractVersion != null) 'ton': draft.tonContractVersion,
        };
      });

  /// 读出持久化的选择器表（整包 JSON）。
  static Future<Map<String, dynamic>> _loadPersisted() async {
    final row = await (_db.select(_db.appState)
          ..where((s) => s.key.equals(_persistKey)))
        .getSingleOrNull();
    if (row == null || row.value.isEmpty) return {};
    return jsonDecode(row.value) as Map<String, dynamic>;
  }

  /// 清掉某账户的全部草稿（账户删除/登出处调用）；持久化层同步清理。
  static Future<void> clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
    return _enqueue(
      (map) => map.removeWhere((key, _) => key.startsWith('$accountId|')),
    );
  }

  /// 清空全部草稿（硬重置本地数据时调用，2026-12-14 评审）：持久化层随删库
  /// 一起没了，这里清内存并把排队中的写回作废。
  static void clearAll() {
    _records.clear();
    _generation++;
  }
}

/// 地址级表单内容草稿，键 `账户|coin.key|地址`。
class CoinSheetFormDraftStore {
  CoinSheetFormDraftStore._();

  static final Map<String, CoinSheetFormDraft> _records = {};

  static CoinSheetFormDraft ensure(String key) =>
      _records.putIfAbsent(key, CoinSheetFormDraft.new);

  static CoinSheetFormDraft? get(String key) => _records[key];

  /// 清掉某地址的表单草稿（发送成功后清空表单用）。
  static void clear(String key) => _records.remove(key);

  /// 清掉某账户的全部表单草稿（账户删除/登出处调用）。
  static void clearAccount(String accountId) {
    _records.removeWhere((key, _) => key.startsWith('$accountId|'));
  }

  /// 清空全部表单草稿（硬重置本地数据时调用，2026-12-14 评审）。
  static void clearAll() => _records.clear();
}

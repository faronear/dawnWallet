/// 钱包网络操作的失败分类（2026-12-13 评审）。
///
/// client 层（rpc/ton/btc/faucet）只抛「错误码 + 技术细节」，**不拼任何面向
/// 用户的自然语言**——文案由 UI 层按 [WalletErrorCode] 取 l10n。这样中英文
/// 界面都不会冒出中文报错，也不会出现「底层异常原文直接弹给用户」。
///
/// [detail] 是给排查用的技术信息（HTTP 码、节点返回体），可以拼在文案后面，
/// 但不能作为主文案。
library;

enum WalletErrorCode {
  /// 连不上端点 / 超时 / 所有端点都失败。
  network,

  /// 查询类失败（余额、UTXO、交易回执、seqno…）。
  queryFailed,

  /// 广播被节点拒绝或广播失败。
  broadcastFailed,

  /// 提交类请求失败（faucet 领水等非链上写操作）。
  requestFailed,

  /// 金额格式/范围不合法。
  badAmount,
}

class WalletError implements Exception {
  const WalletError(this.code, [this.detail]);

  final WalletErrorCode code;
  final String? detail;

  @override
  String toString() => detail == null ? code.name : '${code.name}: $detail';
}

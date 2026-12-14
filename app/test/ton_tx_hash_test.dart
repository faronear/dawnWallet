// TON 交易哈希格式（2026-12-14 评审 P1）：toncenter v2 的
// transaction_id.hash 是 base64（含 / + =），直接拼进 tonviewer 的 URL
// 路径会被 308 折叠、丢掉首个 / 后 404——实测 50 笔里 37 笔含 / 或 +。
// 这里锁住「归一成 hex」这个行为。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/ton_client.dart';

void main() {
  test('base64 交易哈希转成 64 位 hex（含 / 的典型样本）', () {
    // 一条真实交易的 transaction_id.hash（首字符就是 /）
    const base64Hash = '/zktO7akerhsofoVaIhRqSsxusMPMYbyTCGHN9htcvc=';
    expect(
      tonTxHashToHex(base64Hash),
      'ff392d3bb6a47ab86ca1fa15688851a92b31bac30f3186f24c218737d86d72f7',
    );
  });

  test('已经是 hex 的原样返回', () {
    const hex = 'ff392d3bb6a47ab86ca1fa15688851a92b31bac30f3186f24c218737d86d72f7';
    expect(tonTxHashToHex(hex), hex);
  });

  test('既不是 base64 也不是 32 字节：原样返回，不抛异常', () {
    expect(tonTxHashToHex('not-a-hash'), 'not-a-hash');
  });
}

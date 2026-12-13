// 领水设备标识（2026-12-13 评审 P2）：随机 32 位 hex，且必须「可注入」——
// 服务端按 device 维度限流，调用方负责持久化，模块只负责生成与兜底。
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/wallet/ton_faucet.dart';

void main() {
  test('generateFaucetDeviceUid：32 位小写 hex', () {
    for (var i = 0; i < 20; i++) {
      final uid = generateFaucetDeviceUid();
      expect(uid.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(uid), isTrue, reason: uid);
    }
  });

  test('每次生成都不同（避免退化成常量）', () {
    final uids = {for (var i = 0; i < 50; i++) generateFaucetDeviceUid()};
    expect(uids.length, 50);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/jetton_client.dart';
import 'package:dawn_wallet/wallet/ton_api_gate.dart';

/// jetton master 地址归一化（添加代币时把 UQ/EQ/0Q/kQ 都存成 raw，
/// 余额查询/去重统一用同一写法）。
void main() {
  const usdtFriendly = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
  const usdtRaw =
      '0:b113a994b5024a16719f69139328eb759596c38a25f59028b146fecdc3621dfe';
  const nonBounceable = 'UQB2bKg_KT6FZb_CBt4QwrxsiPDwr_JNhGrbNF3fLBakI-8M';
  const nonBounceableRaw =
      '0:766ca83f293e8565bfc206de10c2bc6c88f0f0aff24d846adb345ddf2c16a423';
  // 任意 TON friendly 地址即可（只用来构造 get_wallet_address 的入参）
  const ownerFriendly = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';

  test('EQ / UQ / 0:raw 都归一到同一 raw 账户哈希', () {
    final client = TonJettonClient(testnet: false);
    expect(client.normalizeMasterAddress(usdtFriendly), usdtRaw);
    expect(client.normalizeMasterAddress(usdtRaw), usdtRaw);
    expect(client.normalizeMasterAddress(nonBounceable), nonBounceableRaw);
  });

  test('空串/非 TON 地址（EVM 0x 合约）拒绝', () {
    final client = TonJettonClient(testnet: false);
    expect(() => client.normalizeMasterAddress(''), throwsA(anything));
    expect(
      () => client.normalizeMasterAddress(
          '0xdAC17F958D2ee523a2206206994597C13D831ec7'),
      throwsA(anything),
    );
  });

  // key 错配自愈（2026-12-14）：jetton 与 TON 余额打的是同一个 toncenter，
  // key 无效时必须同样「标记 host + 免 key 重试一次」，不能一直带着坏 key。
  test('key 无效（401）：jetton 请求也免 key 重试一次', () async {
    TonApiGate.instance.resetForTest();
    addTearDown(TonApiGate.instance.resetForTest);
    TonApiGate.keyOverridesForTest['toncenter.com'] = 'bogus';

    final keysSeen = <String?>[];
    final mock = MockClient((request) async {
      keysSeen.add(request.headers['X-API-Key']);
      return http.Response(
        '{"ok":false,"error":"API key does not exist","code":401}',
        401,
        headers: {'content-type': 'application/json'},
      );
    });
    final client = TonJettonClient(testnet: false, client: mock);
    addTearDown(client.dispose);

    await expectLater(
      client.fetchBalance(usdtFriendly, ownerFriendly),
      throwsA(anything),
    );
    expect(keysSeen.length, 2, reason: '一撞 401 就免 key 重试一次');
    expect(keysSeen.first, 'bogus');
    expect(keysSeen.last, isNull, reason: '重试那一次不能再带坏 key');
  });
}

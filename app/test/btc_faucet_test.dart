// Bitcoin testnet3 水龙头（Satloot）：取 challenge → 解 PoW → POST claim。
// 这里用低难度 challenge（8 位，毫秒级）锁住协议与表单字段。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dawn_wallet/wallet/btc_faucet.dart';
import 'package:dawn_wallet/wallet/faucet_feedback_store.dart';
import 'package:dawn_wallet/wallet/wallet_error.dart';

const _address = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

void main() {
  test('完整领水流程：表单字段正确、返回 txid', () async {
    final requests = <http.Request>[];
    final mock = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/challenge')) {
        return http.Response(
          '{"token":"tok-1","sig":"sig-1","bits":8}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      final form = Uri.splitQueryString(request.body);
      expect(form['address'], _address);
      expect(form['amount_sat'], '$btcFaucetPayoutSat');
      expect(form['token'], 'tok-1');
      expect(form['sig'], 'sig-1');
      expect(int.tryParse(form['nonce'] ?? ''), isNotNull);
      return http.Response(
        '{"ok":true,"txid":"deadbeef","amount_sat":10000}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final steps = <FaucetStep>[];
    final txid = await requestBtcTestnetFaucet(
      _address,
      client: mock,
      onStep: steps.add,
    );
    expect(txid, 'deadbeef');
    expect(requests.length, 2);
    expect(requests.last.method, 'POST');
    expect(steps, [
      FaucetStep.challenge,
      FaucetStep.pow,
      FaucetStep.claim,
    ]);
  });

  test('服务端限流（429 + ok:false）→ requestFailed 带原因', () async {
    final mock = MockClient((request) async {
      if (request.url.path.endsWith('/challenge')) {
        return http.Response(
          '{"token":"tok-2","sig":"sig-2","bits":8}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        '{"ok":false,"error":"cooldown active"}',
        429,
        headers: {'content-type': 'application/json'},
      );
    });

    await expectLater(
      requestBtcTestnetFaucet(_address, client: mock),
      throwsA(
        isA<WalletError>()
            .having((e) => e.code, 'code', WalletErrorCode.requestFailed)
            .having(
              (e) => e.detail,
              'detail',
              allOf(
                contains('cooldown active'),
                startsWith('${FaucetStep.claim.name}: HTTP 429'),
              ),
            ),
      ),
    );
  });

  test('200 但 ok:false → 错误明细语言无关（无中文，文案由 UI 层 l10n）', () async {
    final mock = MockClient((request) async {
      if (request.url.path.endsWith('/challenge')) {
        return http.Response(
          '{"token":"tok-3","sig":"sig-3","bits":8}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        '{"ok":false,"error":"cooldown active"}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await expectLater(
      requestBtcTestnetFaucet(_address, client: mock),
      throwsA(
        isA<WalletError>()
            .having((e) => e.code, 'code', WalletErrorCode.requestFailed)
            .having(
              (e) => e.detail,
              'detail',
              '${FaucetStep.claim.name}: cooldown active',
            ),
      ),
    );
  });
}

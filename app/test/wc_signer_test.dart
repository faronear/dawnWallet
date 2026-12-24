// WalletConnect 本地签名适配单测（老板 2026-12-24 M2/M3）。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/wallet/wallet_store.dart';
import 'package:dawn_wallet/walletconnect/wc_models.dart';
import 'package:dawn_wallet/walletconnect/wc_request_models.dart';
import 'package:dawn_wallet/walletconnect/wc_signer.dart';

const _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

WalletAccount _account() => WalletAccount(
      id: 'acc-1',
      name: 'T',
      mnemonic: _mnemonic,
      nextIndex: 1,
      order: 0,
    );

void main() {
  test('personal_sign 走 EIP-191 前缀、v 为 27/28 且输出 65 字节 hex', () async {
    final account = _account();
    final messageBytes = utf8.encode('Hello DAWN');
    final sigHex = await wcSignPersonalMessage(
      account,
      wcEncodeHex(messageBytes),
    );
    expect(sigHex.startsWith('0x'), isTrue);
    final sig = wcHexToBytes(sigHex)!;
    expect(sig.length, 65);
    expect(sig[64], anyOf(27, 28));

    final expected = wcEncodeHex(
      wcEvmWallet(account).privateKey.signPersonalMessageToUint8List(
        Uint8List.fromList(messageBytes),
      ),
    );
    expect(sigHex, '0x$expected');
  });

  test('非法消息 hex 抛 FormatException', () async {
    await expectLater(
      wcSignPersonalMessage(_account(), 'not-hex'),
      throwsFormatException,
    );
  });
}

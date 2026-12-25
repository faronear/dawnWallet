// WalletConnect 请求解析与风险标记单测（老板 2026-12-24 M2/M3）。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dawn_wallet/walletconnect/wc_request_models.dart';

const _address = '0x1111111111111111111111111111111111111111';
const _spender = '0x2222222222222222222222222222222222222222';
final _bytes = utf8.encode('Hello DAWN');
final _helloHex = wcEncodeHex(_bytes);

void main() {
  group('personal_sign 解析', () {
    test('兼容 [messageHex, address] 与 [address, messageHex]', () {
      expect(
        wcParsePersonalMessageParam(['0x$_helloHex', _address]),
        _helloHex,
      );
      expect(
        wcParsePersonalMessageParam([_address, '0x$_helloHex']),
        _helloHex,
      );
    });

    test('非 hex 明文按 UTF-8 编码', () {
      expect(wcParsePersonalMessageParam(['Hello DAWN']), _helloHex);
      expect(wcParsePersonalMessageParam(['你好']), wcEncodeHex(utf8.encode('你好')));
    });

    test('仅地址或空参数返回 null', () {
      expect(wcParsePersonalMessageParam([_address]), isNull);
      expect(wcParsePersonalMessageParam(const []), isNull);
    });

    test('可打印 UTF-8 文本解码，含控制字符返回 null', () {
      expect(wcDecodePersonalMessageText(wcEncodeHex(utf8.encode('你好'))), '你好');
      expect(
        wcDecodePersonalMessageText(wcEncodeHex([0x00, 0x01])),
        isNull,
      );
    });
  });

  group('wcParseQuantity / wcFormatWei', () {
    test('十六进制与十进制数量解析', () {
      expect(wcParseQuantity('0x1234'), BigInt.from(0x1234));
      expect(wcParseQuantity('1000'), BigInt.from(1000));
      expect(wcParseQuantity(42), BigInt.from(42));
      expect(wcParseQuantity('0xzz'), isNull);
      expect(wcParseQuantity('-1'), isNull);
    });

    test('wei 格式化不丢精度', () {
      expect(wcFormatWei(BigInt.from(10).pow(18)), '1');
      expect(wcFormatWei(BigInt.parse('1500000000000000000')), '1.5');
      expect(wcFormatWei(BigInt.parse('123456789012345678')), '0.123456');
      expect(wcFormatWei(BigInt.zero), '0');
    });
  });

  group('parseWcRequest', () {
    test('personal_sign 归一化', () {
      final req = parseWcRequest(
        id: 7,
        topic: 't',
        chainId: 'eip155:1',
        method: 'personal_sign',
        params: ['0x$_helloHex', _address],
        dappName: 'Demo',
        dappUrl: 'https://demo.reown.com',
      );
      expect(req, isNotNull);
      expect(req!.isPersonalSign, isTrue);
      expect(req.messageHex, _helloHex);
      expect(req.supportedChain?.caip2, 'eip155:1');
    });

    test('eth_sendTransaction 归一化并识别无限授权', () {
      final unlimitedData =
          '095ea7b3${_spender.substring(2).padLeft(64, '0')}${'f' * 64}';
      final req = parseWcRequest(
        id: 8,
        topic: 't',
        chainId: 'eip155:11155111',
        method: 'eth_sendTransaction',
        params: [
          {
            'from': _address,
            'to': _spender,
            'value': '0x0',
            'data': '0x$unlimitedData',
            'gas': '0x5208',
          },
        ],
        dappName: 'Demo',
        dappUrl: 'https://demo.reown.com',
      );
      expect(req, isNotNull);
      expect(req!.isSendTransaction, isTrue);
      expect(req.tx?.valueWei, BigInt.zero);
      expect(req.tx?.gasLimit, BigInt.from(21000));
      expect(req.tx?.methodLabel, 'ERC-20 approve');
      expect(req.tx?.riskFlags, contains(WcRiskFlag.tokenApproval));
      expect(req.tx?.riskFlags, contains(WcRiskFlag.unlimitedApproval));
      expect(req.tx?.isOnChainApproval, isTrue);
    });

    test('有限额 ERC-20 approve 同样带 tokenApproval 授权标记', () {
      final finiteData =
          '095ea7b3${_spender.substring(2).padLeft(64, '0')}${'0' * 63}1';
      final req = parseWcRequest(
        id: 11,
        topic: 't',
        chainId: 'eip155:1',
        method: 'eth_sendTransaction',
        params: [
          {
            'from': _address,
            'to': _spender,
            'data': '0x$finiteData',
          },
        ],
        dappName: 'Demo',
        dappUrl: 'https://demo.reown.com',
      );
      expect(req!.tx?.riskFlags, contains(WcRiskFlag.tokenApproval));
      expect(req.tx!.riskFlags,
          isNot(contains(WcRiskFlag.unlimitedApproval)));
      expect(req.tx!.riskFlags, isNot(contains(WcRiskFlag.contractCall)));
      expect(req.tx!.isOnChainApproval, isTrue);
    });

    test('setApprovalForAll 与合约创建识别', () {
      final setAllData =
          'a22cb465${_spender.substring(2).padLeft(64, '0')}${'0' * 63}1';
      final req = parseWcRequest(
        id: 9,
        topic: 't',
        chainId: 'eip155:1',
        method: 'eth_sendTransaction',
        params: [
          {'from': _address, 'to': _spender, 'data': '0x$setAllData'},
        ],
        dappName: 'Demo',
        dappUrl: 'https://demo.reown.com',
      );
      expect(req!.tx?.riskFlags, contains(WcRiskFlag.setApprovalForAll));
      expect(req.tx!.isOnChainApproval, isTrue);

      final create = parseWcRequest(
        id: 10,
        topic: 't',
        chainId: 'eip155:1',
        method: 'eth_sendTransaction',
        params: [
          {'from': _address, 'data': '0x60806040'},
        ],
        dappName: 'Demo',
        dappUrl: 'https://demo.reown.com',
      );
      expect(create!.tx?.riskFlags, contains(WcRiskFlag.contractCreation));
    });

    test('不支持的链/方法与畸形参数返回 null', () {
      expect(
        parseWcRequest(
          id: 1,
          topic: 't',
          chainId: 'eip155:42161',
          method: 'personal_sign',
          params: ['0x$_helloHex'],
          dappName: 'Demo',
          dappUrl: '',
        ),
        isNull,
      );
      expect(
        parseWcRequest(
          id: 2,
          topic: 't',
          chainId: 'eip155:1',
          method: 'eth_signTypedData_v4',
          params: ['{}'],
          dappName: 'Demo',
          dappUrl: '',
        ),
        isNull,
      );
      expect(
        parseWcRequest(
          id: 3,
          topic: 't',
          chainId: 'eip155:1',
          method: 'eth_sendTransaction',
          params: [
            {'to': 'not-an-address'},
          ],
          dappName: 'Demo',
          dappUrl: '',
        ),
        isNull,
      );
    });
  });
}

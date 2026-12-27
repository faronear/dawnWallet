// Solana 接入回归测试（老板 2026-12-26）：派生一致性、base58 地址校验、
// 金额换算、RPC 客户端与回落、原生/SPL 交易签名构建、历史解析、注册表与映射。
// 全程不触网（http.testing.MockClient）。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solana/base58.dart' show base58decode;
import 'package:solana/solana.dart' as sol;

import 'package:dawn_wallet/wallet/cmc_price_provider.dart';
import 'package:dawn_wallet/wallet/coingecko_price_provider.dart';
import 'package:dawn_wallet/wallet/history_client.dart';
import 'package:dawn_wallet/wallet/recipient_address.dart';
import 'package:dawn_wallet/wallet/solana_client.dart';
import 'package:dawn_wallet/wallet/solana_core.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';
import 'package:dawn_wallet/wallet/wallet_core.dart';
import 'package:dawn_wallet/wallet/wallet_error.dart';
import 'package:dawn_wallet/wallet/watch_address.dart';

const String _mnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

String _rpcOk(String method, Object result) => jsonEncode({
      'jsonrpc': '2.0',
      'id': 1,
      'result': result,
    });

void main() {
  group('Solana 派生与地址', () {
    test('同步 SLIP-0010 派生与 solana SDK BIP39 派生同址、且与私钥一致', () async {
      final privateKey = deriveSolanaPrivateKeyBytes(_mnemonic);
      expect(privateKey.length, 32);
      final address = solanaAddressFromPrivateKeyBytes(privateKey);
      expect(deriveSolanaAddress(_mnemonic), address);
      expect(deriveSolanaAddress(_mnemonic, index: 1),
          isNot(address));

      final keyPair = await sol.Ed25519HDKeyPair.fromMnemonic(
        _mnemonic,
        account: 0,
        change: 0,
      );
      expect(address, keyPair.publicKey.toBase58());
      expect(isValidSolanaAddress(address), isTrue);
    });

    test('isValidSolanaAddress：base58 32 字节才算有效', () {
      final valid = deriveSolanaAddress(_mnemonic);
      expect(isValidSolanaAddress(valid), isTrue);
      expect(isValidSolanaAddress(' $valid '), isTrue);
      expect(isValidSolanaAddress(''), isFalse);
      expect(isValidSolanaAddress('not-a-solana-address'), isFalse);
      // BTC legacy base58check 解码是 25 字节，不能当 Solana 地址
      expect(
        isValidSolanaAddress('1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa'),
        isFalse,
      );
      // 含 0/O/I/l 的非法 base58
      expect(isValidSolanaAddress('0OIl' * 11), isFalse);
    });

    test('recipient_address / detectWatchAddress 识别 Solana 地址', () {
      final address = deriveSolanaAddress(_mnemonic);
      final solCoin = WalletCoin(
        chain: 'solana',
        symbol: 'SOL',
        name: 'Solana',
        custom: false,
      );
      expect(isValidRecipientAddress(address, solCoin), isTrue);
      expect(isValidRecipientAddress('0x0000000000000000000000000000000000000001', solCoin),
          isFalse);
      final watch = detectWatchAddress(address);
      expect(watch, isNotNull);
      expect(watch!.chain, 'solana');
      expect(derivedForWatchAddress(watch).solana, address);
    });

    test('注册表：SOL 主网/Devnet 内置、精度 9、图标与链名', () {
      final coins = WalletCoinStore.builtinCoins;
      final main = coins.firstWhere((c) => c.chain == 'solana');
      final devnet = coins.firstWhere((c) => c.chain == 'solana-devnet');
      expect(main.symbol, 'SOL');
      expect(main.decimals, solanaDecimals);
      expect(main.iconAsset, 'assets/coins/sol.png');
      expect(main.isTestnet, isFalse);
      expect(devnet.isTestnet, isTrue);
      expect(chainDisplayName('solana'), 'Solana');
      expect(chainDisplayName('solana-devnet'), 'Solana Devnet');
      expect(cmcIdFor(main), 5426);
      expect(coinGeckoIdFor(main), 'solana');
      expect(cmcIdFor(devnet), isNull);
      expect(coinGeckoIdFor(devnet), isNull);
    });
  });

  group('金额换算', () {
    test('lamports ↔ SOL 与 9 位精度截断', () {
      expect(lamportsToSolString(0), '0');
      expect(lamportsToSolString(solanaLamportsPerSol), '1');
      expect(lamportsToSolString(1500000000), '1.5');
      expect(lamportsToSolString(1234567), '0.001234');
      expect(parseSolAmountToLamports('1.5'), BigInt.from(1500000000));
      expect(parseSolAmountToLamports('0.000000001'), BigInt.one);
      expect(() => parseSolAmountToLamports('0.0000000001'),
          throwsFormatException);
      expect(() => parseSolAmountToLamports('1.2.3'), throwsFormatException);
    });
  });

  group('SolanaRpcClient', () {
    test('余额、SPL 余额、mint decimals、blockhash、签名状态', () async {
      final methods = <String>[];
      final client = SolanaRpcClient(
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          methods.add(method);
          Object result;
          switch (method) {
            case 'getBalance':
              result = {'context': {'slot': 1}, 'value': 2500000000};
              break;
            case 'getTokenAccountsByOwner':
              result = {
                'value': [
                  {
                    'account': {
                      'data': {
                        'parsed': {
                          'info': {'tokenAmount': {'amount': '1234567'}},
                        },
                      },
                    },
                  },
                ],
              };
              break;
            case 'getAccountInfo':
              // SPL mint Borsh 布局：偏移 44 的 u8 是 decimals
              final bytes = Uint8List(82)..[44] = 6;
              result = {
                'value': {'data': [base64.encode(bytes), 'base64']},
              };
              break;
            case 'getLatestBlockhash':
              result = {
                'value': {'blockhash': '11111111111111111111111111111111'},
              };
              break;
            case 'getSignatureStatuses':
              result = {
                'value': [
                  {
                    'slot': 42,
                    'confirmationStatus': 'confirmed',
                    'err': null,
                  },
                ],
              };
              break;
            default:
              fail('unexpected method $method');
          }
          return http.Response(_rpcOk(method, result), 200);
        }),
      );
      addTearDown(client.dispose);

      expect(await client.getBalanceLamports('addr'), 2500000000);
      expect(await client.getTokenBalanceRaw('addr', 'mint'), BigInt.from(1234567));
      expect(await client.hasTokenAccount('addr'), isTrue);
      expect(await client.getMintDecimals('mint'), 6);
      expect(await client.getLatestBlockhash(), '11111111111111111111111111111111');
      final status = await client.getSignatureStatus('sig');
      expect(status?.confirmed, isTrue);
      expect(status?.err, isNull);
      expect(methods.length, 6);
    });

    test('端点自动回落：主端点失败改用备用端点', () async {
      final urls = ['https://bad.example', 'https://good.example'];
      final client = SolanaRpcClient(
        urls: urls,
        httpClient: MockClient((request) async {
          if (request.url.host == 'bad.example') {
            return http.Response('down', 500);
          }
          return http.Response(
            _rpcOk('getBalance', {'context': {'slot': 1}, 'value': 99}),
            200,
          );
        }),
      );
      addTearDown(client.dispose);

      expect(await client.getBalanceLamports('addr'), 99);
      expect(client.currentUrl, 'https://good.example');
    });

    test('原生 SOL 转账：签名交易可解码、含 system transfer、返回签名', () async {
      final privateKey = deriveSolanaPrivateKeyBytes(_mnemonic);
      final sender = solanaAddressFromPrivateKeyBytes(privateKey);
      final to = deriveSolanaAddress(_mnemonic, index: 1);
      String? encodedTx;
      final client = SolanaRpcClient(
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          if (method == 'getLatestBlockhash') {
            return http.Response(
              _rpcOk(method, {
                'value': {'blockhash': '11111111111111111111111111111111'},
              }),
              200,
            );
          }
          expect(method, 'sendTransaction');
          encodedTx = (body['params'] as List<dynamic>).first as String;
          return http.Response(_rpcOk(method, 'SIGNATURE123'), 200);
        }),
      );
      addTearDown(client.dispose);

      final hash = await sendSolanaTransfer(
        client: client,
        privateKeyBytes: privateKey,
        toAddress: to,
        amountLamports: BigInt.from(1500000000),
      );
      expect(hash, 'SIGNATURE123');
      expect(encodedTx, isNotNull);
      // 线格式：1 字节签名数 + 64×签名 + 3 字节 MessageHeader
      // + 1 字节 accountKeys 数 + 32 字节 fee payer 公钥
      final bytes = base64.decode(encodedTx!);
      expect(bytes[0], 1);
      expect(bytes[65], 1);
      expect(bytes[68], 3); // sender + recipient + SystemProgram
      expect(bytes.sublist(69, 101), base58decode(sender));
    });

    test('SPL 转账：收款方无 ATA 时附带幂等创建，有 ATA 时不附带', () async {
      final privateKey = deriveSolanaPrivateKeyBytes(_mnemonic);
      final to = deriveSolanaAddress(_mnemonic, index: 1);
      final mint = deriveSolanaAddress(_mnemonic, index: 2);
      for (final hasAta in [false, true]) {
        int? instructionCount;
        final client = SolanaRpcClient(
          httpClient: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final method = body['method'] as String;
            switch (method) {
              case 'getAccountInfo':
                return http.Response(
                  _rpcOk(method, {
                    'value': hasAta ? {'data': ['', 'base64']} : null,
                  }),
                  200,
                );
              case 'getLatestBlockhash':
                return http.Response(
                  _rpcOk(method, {
                    'value': {'blockhash': '11111111111111111111111111111111'},
                  }),
                  200,
                );
              case 'sendTransaction':
                final encoded =
                    (body['params'] as List<dynamic>).first as String;
                // 线格式：1 字节签名数 + 64×签名 + 3 字节 MessageHeader
                // + 1 字节 accountKeys 数 + 32×N 公钥 + 32 字节 blockhash
                // + 1 字节指令数
                final bytes = base64.decode(encoded);
                expect(bytes[0], 1);
                final accountCount = bytes[68];
                final offset = 69 + 32 * accountCount + 32;
                instructionCount = bytes[offset];
                return http.Response(_rpcOk(method, 'SPL_SIG'), 200);
              default:
                fail('unexpected method $method');
            }
          }),
        );
        final hash = await sendSolanaTokenTransfer(
          client: client,
          privateKeyBytes: privateKey,
          mintAddress: mint,
          toAddress: to,
          amountRaw: BigInt.from(1000000),
          decimals: 6,
        );
        expect(hash, 'SPL_SIG');
        expect(instructionCount, hasAta ? 1 : 2);
        client.dispose();
      }
    });
  });

  group('fetchSolanaAddressTxs 历史解析', () {
    test('原生 SOL 发送/收款：扣手续费后的净额、方向、对方地址', () async {
      final sender = deriveSolanaAddress(_mnemonic);
      final recipient = deriveSolanaAddress(_mnemonic, index: 1);
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'] as String;
        if (method == 'getSignaturesForAddress') {
          return http.Response(
            _rpcOk(method, [
              {
                'signature': 'SEND_SIG',
                'slot': 10,
                'err': null,
                'blockTime': 1700000000,
              },
              {
                'signature': 'RECV_SIG',
                'slot': 9,
                'err': null,
                'blockTime': 1699999900,
              },
            ]),
            200,
          );
        }
        expect(method, 'getTransaction');
        final signature = (body['params'] as List<dynamic>).first as String;
        final send = signature == 'SEND_SIG';
        return http.Response(
          _rpcOk(method, {
            'meta': {
              'fee': 5000,
              'err': null,
              'preBalances': send ? [1000000000, 1000000000] : [1000000000, 2000000000],
              'postBalances': send ? [499995000, 1500000000] : [1500000000, 1999995000],
              'innerInstructions': [],
            },
            'transaction': {
              'message': {
                'accountKeys': [sender, recipient],
                'instructions': [
                  {
                    'program': 'system',
                    'parsed': {
                      'type': 'transfer',
                      'info': {
                        'source': send ? sender : recipient,
                        'destination': send ? recipient : sender,
                      },
                    },
                  },
                ],
              },
            },
          }),
          200,
        );
      });

      final page = await fetchSolanaAddressTxs(
        sender,
        chain: 'solana',
        symbol: 'SOL',
        httpClient: client,
      );
      expect(page.txs.length, 2);
      expect(page.txs[0].txid, 'SEND_SIG');
      expect(page.txs[0].isSent, isTrue);
      expect(page.txs[0].amountText, '0.5');
      expect(page.txs[0].feeText, '0.000005');
      expect(page.txs[0].peerAddress, recipient);
      expect(page.txs[1].txid, 'RECV_SIG');
      expect(page.txs[1].isSent, isFalse);
      expect(page.txs[1].amountText, '0.5');
      expect(page.txs[1].peerAddress, recipient);
    });

    test('SPL 转账：按 mint 余额差算金额，并把 ATA 解析成对方钱包地址', () async {
      final sender = deriveSolanaAddress(_mnemonic);
      final recipient = deriveSolanaAddress(_mnemonic, index: 1);
      final mint = deriveSolanaAddress(_mnemonic, index: 2);
      final senderAta = deriveSolanaAddress(_mnemonic, index: 3);
      final recipientAta = deriveSolanaAddress(_mnemonic, index: 4);
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'] as String;
        if (method == 'getSignaturesForAddress') {
          return http.Response(
            _rpcOk(method, [
              {
                'signature': 'SPL_SIG',
                'slot': 11,
                'err': null,
                'blockTime': 1700000010,
              },
            ]),
            200,
          );
        }
        return http.Response(
          _rpcOk(method, {
            'meta': {
              'fee': 5000,
              'err': null,
              'preBalances': [1000000000, 1000000000],
              'postBalances': [1000000000, 1000000000],
              'preTokenBalances': [
                {
                  'accountIndex': 2,
                  'mint': mint,
                  'owner': sender,
                  'uiTokenAmount': {'amount': '5000000'},
                },
                {
                  'accountIndex': 3,
                  'mint': mint,
                  'owner': recipient,
                  'uiTokenAmount': {'amount': '0'},
                },
              ],
              'postTokenBalances': [
                {
                  'accountIndex': 2,
                  'mint': mint,
                  'owner': sender,
                  'uiTokenAmount': {'amount': '3000000'},
                },
                {
                  'accountIndex': 3,
                  'mint': mint,
                  'owner': recipient,
                  'uiTokenAmount': {'amount': '2000000'},
                },
              ],
              'innerInstructions': [],
            },
            'transaction': {
              'message': {
                'accountKeys': [sender, recipient, senderAta, recipientAta],
                'instructions': [
                  {
                    'program': 'spl-token',
                    'parsed': {
                      'type': 'transferChecked',
                      'info': {
                        'mint': mint,
                        'source': senderAta,
                        'destination': recipientAta,
                      },
                    },
                  },
                ],
              },
            },
          }),
          200,
        );
      });

      final page = await fetchSolanaAddressTxs(
        sender,
        chain: 'solana',
        symbol: 'USDC',
        contractAddress: mint,
        decimals: 6,
        httpClient: client,
      );
      expect(page.txs.single.isSent, isTrue);
      expect(page.txs.single.amountText, '2');
      expect(page.txs.single.peerAddress, recipient);
      expect(page.txs.single.feeText, '0.000005');
    });
  });

  group('审查修复回归（2026-12-26）', () {
    String rpcError(int code, String message) => jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'error': {'code': code, 'message': message},
        });

    Map<String, dynamic> nativeDetail(
      String sender,
      String recipient,
      int amountLamports,
    ) =>
        {
          'meta': {
            'fee': 5000,
            'err': null,
            'preBalances': [amountLamports + 5000, 0],
            'postBalances': [0, amountLamports],
            'innerInstructions': [],
          },
          'transaction': {
            'message': {
              'accountKeys': [sender, recipient],
              'instructions': [
                {
                  'program': 'system',
                  'parsed': {
                    'type': 'transfer',
                    'info': {'source': sender, 'destination': recipient},
                  },
                },
              ],
            },
          },
        };

    test('非限流业务错误立即上抛 SolanaRpcError，不换端点', () async {
      final hosts = <String>[];
      final client = SolanaRpcClient(
        urls: ['https://a.example', 'https://b.example'],
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          return http.Response(rpcError(-32002, 'Transaction simulation failed'), 200);
        }),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.getBalanceLamports('addr'),
        throwsA(isA<SolanaRpcError>().having((e) => e.code, 'code', -32002)),
      );
      expect(hosts, ['a.example']);
    });

    test('429 端点限流允许回落到备用端点', () async {
      final hosts = <String>[];
      final client = SolanaRpcClient(
        urls: ['https://a.example', 'https://b.example'],
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          if (request.url.host == 'a.example') {
            return http.Response(rpcError(429, 'Too many requests'), 200);
          }
          return http.Response(
            _rpcOk('getBalance', {'context': {'slot': 1}, 'value': 7}),
            200,
          );
        }),
      );
      addTearDown(client.dispose);

      expect(await client.getBalanceLamports('addr'), 7);
      expect(hosts, ['a.example', 'b.example']);
    });

    test('全部端点都 429 时最终抛 WalletError(network)', () async {
      final hosts = <String>[];
      final client = SolanaRpcClient(
        urls: ['https://a.example', 'https://b.example'],
        httpClient: MockClient((request) async {
          hosts.add(request.url.host);
          return http.Response(rpcError(429, 'Too many requests'), 200);
        }),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.getBalanceLamports('addr'),
        throwsA(isA<WalletError>().having((e) => e.code, 'code', WalletErrorCode.network)),
      );
      expect(hosts, ['a.example', 'b.example']);
    });

    test('历史明细单条瞬时失败会重试一次并保序', () async {
      final sender = deriveSolanaAddress(_mnemonic);
      final recipient = deriveSolanaAddress(_mnemonic, index: 1);
      final attempts = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'] as String;
        if (method == 'getSignaturesForAddress') {
          return http.Response(
            _rpcOk(method, [
              {'signature': 'SIG_A', 'slot': 2, 'err': null, 'blockTime': 2},
              {'signature': 'SIG_B', 'slot': 1, 'err': null, 'blockTime': 1},
            ]),
            200,
          );
        }
        final signature = (body['params'] as List<dynamic>).first as String;
        attempts.add(signature);
        if (signature == 'SIG_A' && attempts.where((s) => s == 'SIG_A').length == 1) {
          return http.Response(rpcError(429, 'Too many requests'), 200);
        }
        return http.Response(
          _rpcOk(method, nativeDetail(sender, recipient, 1000000000)),
          200,
        );
      });

      final page = await fetchSolanaAddressTxs(
        sender,
        chain: 'solana',
        symbol: 'SOL',
        httpClient: client,
      );
      expect(page.txs.map((tx) => tx.txid).toList(), ['SIG_A', 'SIG_B']);
      expect(attempts.where((s) => s == 'SIG_A').length, 2);
    });
    test('历史明细整批全失败抛 WalletError(queryFailed)，不静默丢页', () async {
      final sender = deriveSolanaAddress(_mnemonic);
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'] as String;
        if (method == 'getSignaturesForAddress') {
          return http.Response(
            _rpcOk(method, [
              {'signature': 'SIG_1', 'slot': 1, 'err': null, 'blockTime': 1},
            ]),
            200,
          );
        }
        return http.Response(rpcError(-32603, 'Internal error'), 200);
      });

      await expectLater(
        fetchSolanaAddressTxs(
          sender,
          chain: 'solana',
          symbol: 'SOL',
          httpClient: client,
        ),
        throwsA(
          isA<WalletError>().having(
            (e) => e.code,
            'code',
            WalletErrorCode.queryFailed,
          ),
        ),
      );
    });
  });

  group('免租下限预检（2026-12-27）', () {
    test('getMinimumBalanceForRentExemption 现查 0 字节账户下限', () async {
      final params = <Object?>[];
      final client = SolanaRpcClient(
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          params.addAll(body['params'] as List<dynamic>);
          return http.Response(_rpcOk('getMinimumBalanceForRentExemption', 650240), 200);
        }),
      );
      addTearDown(client.dispose);

      expect(await client.getMinimumBalanceForRentExemption(0), 650240);
      expect(params.first, 0);
    });

    test('未激活收款方金额低于免租下限时拦截并给出下限，不自动补足', () async {
      final methods = <String>[];
      final client = SolanaRpcClient(
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          methods.add(method);
          if (method == 'getMinimumBalanceForRentExemption') {
            return http.Response(_rpcOk(method, 650240), 200);
          }
          expect(method, 'getBalance');
          return http.Response(
            _rpcOk(method, {'context': {'slot': 1}, 'value': 0}),
            200,
          );
        }),
      );
      addTearDown(client.dispose);

      await expectLater(
        ensureSolanaRentExemptRecipient(
          client: client,
          toAddress: 'new-recipient',
          amountLamports: 100000,
        ),
        throwsA(
          isA<SolanaRentBelowMinimumException>()
              .having((e) => e.minimumLamports, 'minimumLamports', 650240),
        ),
      );
      expect(methods, ['getMinimumBalanceForRentExemption', 'getBalance']);
    });

    test('达到下限或收款方已有余额时放行', () async {
      int recipientBalance = 0;
      final client = SolanaRpcClient(
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          if (method == 'getMinimumBalanceForRentExemption') {
            return http.Response(_rpcOk(method, 650240), 200);
          }
          return http.Response(
            _rpcOk(method, {'context': {'slot': 1}, 'value': recipientBalance}),
            200,
          );
        }),
      );
      addTearDown(client.dispose);

      await ensureSolanaRentExemptRecipient(
        client: client,
        toAddress: 'new-recipient',
        amountLamports: 650240,
      );
      recipientBalance = 100000;
      await ensureSolanaRentExemptRecipient(
        client: client,
        toAddress: 'existing-recipient',
        amountLamports: 600000,
      );
    });

    test('isInsufficientRent 仅识别 -32002 的免租不足错误', () {
      expect(
        const SolanaRpcError(
          -32002,
          'Transaction simulation failed: Transaction results in an account (1) with insufficient funds for rent',
        ).isInsufficientRent,
        isTrue,
      );
      expect(
        const SolanaRpcError(-32002, 'Transaction simulation failed').isInsufficientRent,
        isFalse,
      );
      expect(
        const SolanaRpcError(-32603, 'insufficient funds for rent').isInsufficientRent,
        isFalse,
      );
    });
  });
}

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
    const hex =
        'ff392d3bb6a47ab86ca1fa15688851a92b31bac30f3186f24c218737d86d72f7';
    expect(tonTxHashToHex(hex), hex);
  });

  test('既不是 base64 也不是 32 字节：原样返回，不抛异常', () {
    expect(tonTxHashToHex('not-a-hash'), 'not-a-hash');
  });

  group('parseTonTraceOutcome：seqno 前进后校验整条消息链', () {
    Map<String, dynamic> traceOf(Map<String, dynamic> tx) => {
      'traces': [
        {
          'transactions': {'tx1': tx},
        },
      ],
    };

    test('aborted + exit_code 709 → 失败（jetton 押金不足的真实样本）', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': true,
            'compute_ph': {'exit_code': 709, 'success': false},
          },
          'in_msg': {'bounced': false},
        }),
      );
      expect(outcome.verified, isTrue);
      expect(outcome.failed, isTrue);
    });

    test('exit_code 0 且未 aborted → 成功', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'compute_ph': {'exit_code': 0, 'success': true},
          },
          'in_msg': {'bounced': false},
        }),
      );
      expect(outcome.verified, isTrue);
      expect(outcome.failed, isFalse);
    });

    test('入站 bounced → 失败；computePhase/exitCode 字符串口径也认', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'computePhase': {'exitCode': '37'},
          },
          'in_msg': {'bounced': true},
        }),
      );
      expect(outcome.failed, isTrue);
    });

    test('compute exit_code=0 但 action.no_funds=true → 失败（原生转账余额不足）', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'compute_ph': {'exit_code': 0, 'success': true},
            'action': {'success': false, 'no_funds': true, 'result_code': 37},
          },
          'in_msg': {'bounced': false},
        }),
      );
      expect(outcome.verified, isTrue);
      expect(outcome.failed, isTrue);
    });

    test('action.success=true 但 skipped_actions=1/msgs_created=0 → 失败（老板 2026-12-20 testnet GRAM 实测）', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'compute_ph': {'exit_code': 0, 'success': true},
            'action': {
              'success': true,
              'valid': true,
              'no_funds': false,
              'result_code': 0,
              'tot_actions': 1,
              'skipped_actions': 1,
              'msgs_created': 0,
            },
          },
          'in_msg': {'bounced': false},
        }),
      );
      expect(outcome.verified, isTrue);
      expect(
        outcome.failed,
        isTrue,
        reason: '动作被跳过、没有消息创建 = 转账没发出去，浏览器判 Failed',
      );
    });

    test('action 正常发消息（msgs_created=1）→ 成功', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'compute_ph': {'exit_code': 0, 'success': true},
            'action': {
              'success': true,
              'no_funds': false,
              'result_code': 0,
              'tot_actions': 1,
              'skipped_actions': 0,
              'msgs_created': 1,
            },
          },
          'in_msg': {'bounced': false},
        }),
      );
      expect(outcome.failed, isFalse);
    });

    test('有 description 但缺 compute_ph → 未核实，不当成成功（审查 P2）', () {
      final outcome = parseTonTraceOutcome(
        traceOf({
          'description': {
            'aborted': false,
            'action': {'success': true},
          },
        }),
      );
      expect(outcome.verified, isFalse);
      expect(outcome.failed, isFalse);
    });

    test('兼容 result 键（官方文档口径）', () {
      final outcome = parseTonTraceOutcome({
        'result': [
          {
            'transactions': {
              'tx1': {
                'description': {
                  'aborted': false,
                  'compute_ph': {'exit_code': 0},
                },
              },
            },
          },
        ],
      });
      expect(outcome.verified, isTrue);
      expect(outcome.failed, isFalse);
    });

    test('traces 为空 → 未核实，不当成成功', () {
      final outcome = parseTonTraceOutcome({'traces': []});
      expect(outcome.verified, isFalse);
      expect(outcome.failed, isFalse);
    });

    test('trace 未完整（下游 jetton wallet 尚未索引）→ 未核实，不报成功', () {
      final outcome = parseTonTraceOutcome({
        'traces': [
          {
            'is_incomplete': true,
            'trace_info': {
              'trace_state': 'incomplete',
              'pending_messages': 1,
            },
            'transactions': {
              'tx1': {
                'description': {
                  'aborted': false,
                  'compute_ph': {'exit_code': 0, 'success': true},
                  'action': {'success': true, 'msgs_created': 1},
                },
                'in_msg': {'bounced': false},
              },
            },
          },
        ],
      });
      expect(outcome.verified, isFalse);
      expect(outcome.failed, isFalse);
    });

    test('trace 完整（trace_state=complete）→ 核实成功', () {
      final outcome = parseTonTraceOutcome({
        'traces': [
          {
            'is_incomplete': false,
            'trace_info': {
              'trace_state': 'complete',
              'pending_messages': 0,
            },
            'transactions': {
              'tx1': {
                'description': {
                  'aborted': false,
                  'compute_ph': {'exit_code': 0, 'success': true},
                  'action': {'success': true, 'msgs_created': 1},
                },
                'in_msg': {'bounced': false},
              },
            },
          },
        ],
      });
      expect(outcome.verified, isTrue);
      expect(outcome.failed, isFalse);
    });

    test('compute.success=false / skipped=true / action.valid=false → 失败', () {
      for (final description in [
        {
          'aborted': false,
          'compute_ph': {'exit_code': 0, 'success': false},
        },
        {
          'aborted': false,
          'compute_ph': {'exit_code': 0, 'skipped': true},
        },
        {
          'aborted': false,
          'compute_ph': {'exit_code': 0, 'success': true},
          'action': {'success': true, 'valid': false},
        },
      ]) {
        final outcome = parseTonTraceOutcome(traceOf({
          'description': description,
          'in_msg': {'bounced': false},
        }));
        expect(outcome.failed, isTrue, reason: '$description');
      }
    });
  });
}

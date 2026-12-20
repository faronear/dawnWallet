// 内建币精度回填（老板 2026-12-20）：老持久化条目没有 decimals 字段时按
// 默认 18 反序列化，TON/GRAM 原生精度是 9——必须按 builtin 纠正，否则
// 2.67 GRAM 被编码成 2.67e9 GRAM，链上因余额不足跳过转账。
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dawn_wallet/data/local_database.dart';
import 'package:dawn_wallet/wallet/wallet_coin_store.dart';

void main() {
  test('老持久化 GRAM decimals=18 被内建 9 回填', () async {
    LocalDatabase.shared = LocalDatabase.forTesting(NativeDatabase.memory());
    final db = LocalDatabase.shared;
    final staleGram = WalletCoin(
      chain: 'ton-testnet',
      symbol: 'GRAM',
      name: 'Gram Testnet',
      custom: false,
      decimals: 18, // 老条目缺 decimals 字段时的反序列化默认值
      iconAsset: 'assets/coins/ton.png',
    );
    await db
        .into(db.appState)
        .insertOnConflictUpdate(
          AppStateCompanion.insert(
            key: 'wallet.coins',
            value: jsonEncode([staleGram.toJson()]),
          ),
        );

    final coins = await WalletCoinStore.loadCoins();
    final gram = coins.firstWhere((c) => c.chain == 'ton-testnet');
    expect(gram.decimals, 9, reason: 'TON 原生精度固定 9，不能被老持久化条目的 18 带偏');

    final btc = coins.firstWhere((c) => c.chain == 'bitcoin');
    expect(btc.decimals, 8, reason: 'BTC 最小单位 satoshi 是 1e-8，不能用默认 18 算手续费');
  });
}

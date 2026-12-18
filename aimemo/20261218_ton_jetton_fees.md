# TON jetton 转账费用机制（2026-12-18 梳理，含一次纠错）

## 背景
老板此前（2026-12-17）得出、我曾确认、后来我又一度用网络科普文错误推翻的结论——**最终确认老板原结论正确**：

- jetton wallet 合约源码里有编译期常量：
  ```func
  const min_tons_for_storage = 10000000; ;; 0.01 TON
  const gas_consumption      = 10000000; ;; 0.01 TON
  ```
  这是每个 jetton 作者在编译合约时写死的，**不是 master 的 get 方法返回值**。transfer 消息处理里有 `throw_unless(709, msg_value >= forward_ton_amount + fwd_fee + ...)` 之类的硬门槛。
- 标准 jetton 用 0.01/0.01；自制合约可能设成 0.05/0.05 → 门槛暴涨（>0.15 TON），押金 0.05 必然被拒（exit 709），这正是 Tonkeeper/wallet.ton.org 按标准预留也失败的原因。
- 项目押金档位（ton_wallet_signer.dart:55-59）：min 0.01 / low 0.03 / normal 0.05 / high 0.2 / max 0.5，自定义 0.01..0.5；代码注释「0.01–0.03 低于标准 jetton 709 门槛」。

## 我犯过的错（引以为戒）
用 WebSearch 的面向用户科普文（Gem Wallet/Tonkeeper 视角，把押金说成"钱包拍的常数 0.05，多余退回"）去否定老板的合约层结论。**两个层面不矛盾**：
- 合约层：wallet 源码常量决定 transfer 能否成功（硬门槛）—— 这是转账失败的根因
- 钱包层：钱包附带多少 TON / 退回多少 excess —— 用户侧操作表现
以后涉及链上机制，先看项目源码/历史讨论证据，再用科普文佐证，不要反过来。

## 费用实测数据（toncenter，2026-12）
- 原生 GRAM 转账中位费：~0.0005 TON（51868~54917 nanoton 量级）
- jetton 转账到已有 wallet 中位费：~0.0013 TON
- jetton 转账到新地址（需部署 wallet）：~0.0022 TON
- 一笔 jetton 转账在链上是 4 条消息 / 5 笔交易：主地址→主 jetton wallet→对方 jetton wallet→对方→excess 退回

## jetton 账单显示（本次开发中）
- 查「用户的 jetton wallet 地址」历史（`fetchTonJettonAddressTxs`）天然按合约隔离，不串 GRAM（见 wl 对应 worklog）
- 收款解析 notification(0x7362d09c)/internal_transfer(0x2c76b973)，发款解析 transfer(0xf8a7ea5)，金额按代币 decimals 格式化
- 当前 feeText = wallet 地址那笔交易的 `fee`（内部 gas），**未含主地址外部 gas**——老板正在确认是否要改成显示用户 TON 余额实际减少的总额（外部+内部）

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

## 押金退款公式与成功/失败资金流（2026-12-19 链上实测确认）
老板用交易 `e2bbdbf6fd6e2369404ad606b68372819f184d0138ac5b6569769a4dfcf761f2`
（testnet，主账户发起、0.01 TON 押金、故意调低使其失败）实测，逐笔核对 tonapi 后确认：

**成功转账**：押金 0.15 那笔（b98cb3f0…）完整资金流 4 跳——
1. 主账户 → 主 jetton wallet：value=0.15，内部 gas 扣 `2751182`(0.00275)，
   转发给对方 jetton wallet `145774865`（其中 `forward_ton_amount=0.001`）。
2. 对方 jetton wallet → 主账户：对方 wallet 收到后扣自身 gas 与 notify(0.001)，
   把剩余 `132789796`(0.132789796) 以 `op=excess` 退回主账户。

退款公式（押金不会原样退，两个 jetton wallet 各扣一次 gas）：
```
退回主账户 = 押金 − 主wallet内部gas − 转给对方wallet的value − 对方wallet的gas/通知费
```
用户看到的「内部扣款 0.000200942」只是主 wallet 那侧的执行费，不是全额手续费。

**失败转账（709）**：对应 jetton wallet 交易 `4a4e6598…` 是 `aborted:true`、
`exit_code:709`、`compute_phase.success=false`、`out_msgs:[]`，且 in_msg `bounce=false`。
compute 阶段中止→不生成转发消息→对方 wallet 的 excess 退款链根本没启动→连 bounce 也没有。
所以 0.01 押金扣掉主 wallet 内部 gas `201026`(0.000201026) 后**滞留在 jetton wallet 合约**，
不会自动退回主账户。主账户后续每笔失败转账余额恰好净减 `0.01 + 0.000688495`，无退款入账。

**主币账单 vs 合约币账单的手续费口径**（印证 UI 现有实现正确）：
- 主账户那笔 `total_fees=585382`(0.000585)；toncenter `fee` 字段含 out_msg 的
  `fwd_fee=103113`，合计 `688495≈0.000688493` = app 显示的「外部手续费」。
- jetton wallet 那笔 `total_fees=201026`(0.000201026) = app 显示的「内部手续费」。
- 两笔都是支出，英文标签 int/ext（老板 2026-12-19 定），中文「内/外」。

**查看滞留的 jetton wallet 余额**（testnet 地址 `0:1685f01fe8a58e844d22750970df46857f84b6cda768c2694b5269b4f11f8437`，
核对时余额 0.197845774 TON，含多笔失败滞留押金）：
- TonScan `https://testnet.tonscan.org/address/<addr>`（主网去掉 testnet.）
- Tonviewer `https://testnet.tonviewer.com/<addr>`（主网 `tonviewer.com`）
- 官方 `https://testnet.explorer.ton.org/address/<addr>`
- TONAPI JSON `https://testnet.tonapi.io/v2/blockchain/accounts/<addr>` 的 `balance` 字段（直接看数值）

## 成功转账的退款：独立交易 + 主币账单显示（2026-12-19 链上确认）
- **退款是独立交易**：0.15 押金那笔的成功转账，对方 jetton wallet 发出的 `op=excess`
  （`0xd53276db`）消息在主账户里形成**另一笔独立交易** `f1acc8aa…`
  （lt 116570586000008，入账 132789796=0.132789796 TON，in_msg hash 与对方 wallet
  的 excess out_msg hash 一致）。押金发出与退款在主账户是两条独立交易，不是冲正。
- **主币账单会显示成收入**：`fetchTonAddressTxs`（history_client.dart:596-622）里退款这笔
  `in_msg.source` 非空→`isSent=false`（收入）；value=132789796>1 不被 `value<=1` 过滤
  （那条只挡 1 nanoton 的 jetton 内部转账）。所以显示 `+0.132789796 TON`，peer 是对方
  jetton wallet（`0:804c07b9…`）。收入方向不显示 gas（设计如此）。
- 用户观感：主币账单里发款 `-0.15 TON`（带外部 gas 标签）与退款 `+0.132789796 TON`
  两条挨着显示，退款 peer 是对方 wallet 合约地址而非代币收款人——真实链上资金流，非 bug。
- 结论：成功转账押金退款按现有实现已正确显示为主币账单的独立收入，**无需改代码**。

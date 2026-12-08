# TON 地址两层模型：派生层（TEP）× 合约层（V 版本）

2026-12-07 老板与 atomcode 排查 "dawn 与 oddsgame 工具地址不一致" 的定论笔记。

## 为什么要记

TON 地址排查过两次，每次都容易误判成 "派生错了"。实际是两个独立维度：
**派生层**（TEP，助记词→公钥）和 **合约层**（V 版本，公钥→地址）。两层正交，
同一句助记词在不同组合下会得到完全不同但**都合法**的地址。资产在哪个地址上，
就取决于用户当初用的是哪个组合。

## 两层正交

```
助记词 ─【派生层：TEP】─► 公钥 ─【合约层：V 版本】─► 地址
```

### 派生层

| 方案 | 派生链 | 谁在用 |
|---|---|---|
| TEP-0002（TON 原生） | `entropy = HMAC-SHA512(词串空格拼接, password='')` → `seed = PBKDF2-SHA512(entropy, 'TON default seed', 100000)` → 前 32 字节作 Ed25519 种子 | TON 自家、ton-crypto、Tonkeeper 老版。助记词不是 BIP39（自有词表+CRC 校验） |
| TEP-0003（多链统一） | BIP39 seed → SLIP-0010 Ed25519 `m/44'/607'/0'`（全 hardened，无 /0/0） | 多链钱包：dawn、Tonkeeper 新版。与 ETH/BIP44 同一助记词体系 |

### 合约层

| 版本 | 说明 |
|---|---|
| V4R2 | 老一代钱包合约，存量用户/交易所仍大量使用。主网/测试网共享同一账户哈希（chain 只影响编码旗 UQ/EQ vs 0Q/kQ） |
| V5R1 | 新一代，Tonkeeper 当前默认。**networkGlobalId 进入 StateInit**，主网/测试网是不同的账户哈希 |

### 2×2 矩阵（oddsgame 助记词 `unknown patch forget soon avoid use arctic glare crisp glass wear increase` 实测）

| 组合 | V4R2 | V5R1 |
|---|---|---|
| TEP-0002 | `0:b1192ef3...`（oddsgame V4 参考值，已实测复现） | 未实测（Tonkeeper 新版路线，可复现：ton_dart WalletV5R1 + 上述公钥） |
| TEP-0003 | `0:766ca83f...`（**dawn 当前 V4**，主网/测试网同哈希） | `0:705c008f...`（**dawn 当前 V5 测试网 raw**，与 oddsgame V5 参考值一致；主网 raw 为 `0:b7a48d95...`） |

> **2026-12-08 更正**：本表 V4 格旧值 `0:335996ba...` 是错的——那是
> `abandon … about` 测试助记词的 V4R2 地址（见 `app/test/ton_derive_test.dart`
> 已知向量），被误抄进 oddsgame 助记词的矩阵。用该助记词在 dawn 实测：
> V4R2 raw = `0:766ca83f293e8565bfc206de10c2bc6c88f0f0aff24d846adb345ddf2c16a423`
> （主网/测试网相同），V5R1 测试网 raw = `0:705c008f…`（与文档一致）。
> 派生层没问题，差异来自抄错向量。

## friendly 前缀与 CRC 的编码原理（2026-12-08 补）

老板问「主网 UQ/EQ、测试网 0Q/kQ 是不是固定规律」以及「V4 主网/测试网
raw 相同，为什么 UQ/0Q/EQ/kQ 四种也各不相同」。要点：

### 前缀规律是编码格式决定的

friendly 地址 = 36 字节 `[旗标1B][chain id 1B][账户哈希32B][CRC16 2B]`
做 base64url。首字节的 3 个标志位唯一决定首字符组合：

| 开头 | bounceable | 网络 |
|---|---|---|
| `UQ` | 否 | 主网 |
| `EQ` | 是 | 主网 |
| `0Q` | 否 | 测试网 |
| `kQ` | 是 | 测试网 |

bit7 = bounceable（U/E），bit6 = 测试网旗（首字节高位置 0 → `0`/`k`），
固定后缀 Q 是剩余位。与钱包版本（V4/V5）无关。

### V4 主网/测试网 raw 相同、friendly「都不同」不矛盾

- V4 的 StateInit 只含 public key + subwallet_id，无网络字段；TON 主网/
  测试网共用 workchain 0 → 同公钥同哈希，raw 完全一致（如 `0:335996ba…` 两边通用）。
- friendly 的测试网旗标写在**首字节**：base64 按 3 字节分组，首字节一变
  首字符就变（`U↔0`、`E↔k`）；同时 **CRC16 对整个 36 字节重算**，末 2 字符也变。
- 所以主网 `UQBHyu-o…w2Id_sDs` 与测试网 `0QBHyu-o…x9Kf_tR` **中段哈希完全相同**，
  不同的只有第 1 个字符和末尾 CRC。「前缀换换就行」= 改旗标位重新编码，
  账户哈希自始至终同一个。
- V5 不适用：networkGlobalId 进 StateInit，主网/测试网是两个真实不同的合约地址。

## dawn 的现状与决策

- dawn 已实现：**TEP-0003 + V5R1/V4R2 双合约并排**（wallet_core.dart 的
  `TonWallet{v5, v4}`，TonAddressSet 含 raw/UQ/EQ/0Q/kQ）。余额查 v5。
- 有意不实现 TEP-0002：dawn 是多链钱包，一份助记词管 ETH+BTC+TON，
  TEP-0003 是唯一能让全链共享一套助记词体系的选择。
- 已知代价：用户若在 TON 原生钱包（Tonkeeper 老路径）有过资产，同助记词
  导入 dawn 会看到不同 TON 地址。将来需要互通时加 "0002 导入兼容" 可选
  视图即可（ton_dart + 上述 TEP-0002 KDF 公式已验证可复现）。
- 回归防线：app/test/ton_derive_test.dart 已知向量（abandon 助记词）。

## 排查方法论（教训）

- 遇到 "地址不一致" 先分层定位：先仲裁**派生**（私钥/公钥是否一致），
  再仲裁**合约版本**（同公钥换合约算地址）。两层混在一起看必糊涂。
- 纯 Python 手写 ed25519 有坑（本次 clamp/编码 bug 导致候选公钥校验失败），
  ed25519 相关验证直接用 Dart 侧 ton_dart/blockchain_utils 现成实现
  （`DartHashApi().hmacSha512` + `PBKDF2.deriveKey` + `ED25519PrivateKey.fromBytes`）。
- TON KDF 权威源码：ton-org/ton-crypto `src/mnemonic/mnemonic.ts`
  （entropy=HMAC-SHA512(words,'')，seed=PBKDF2(entropy,'TON default seed',100k)）。

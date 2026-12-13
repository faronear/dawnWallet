# TON 原生助记词导入（并列账户方案）实现计划

2026-12-13 老板拍板：采用并列账户方案支持导入 TON 原生助记词
（wallet.ton.org / Tonkeeper / acton 的 24 词）。

## 背景与目标

dawn 现行 TON 派生走 TEP-0003（BIP39 种子 → SLIP-0010 Ed25519 m/44'/607'
→ V5R1），与 TON 原生助记词算法（TON 专属词表 + crc 校验 → PBKDF2 →
Ed25519）派生出**不同的私钥**，导致外部 TON 钱包无法导入。

方案：**并列账户**——导入 TON 原生助记词时创建一个 TON-only 账户，
概念与现有"一个账户一份助记词"一致，不动 Keychain 结构、不改备份流程。

## 阶段 0：技术验证（spike）[x]

2026-12-13 完成：权威算法确认（toncenter/tonweb-mnemonic，Tonkeeper 同源）：
entropy = **HMAC-SHA512(key=助记词短语, message=password空串)**（不是 PBKDF2！
盐 "TON Mnemonic Regex Version-1" 只在带密码场景的早期版本出现）；
seed = PBKDF2-SHA512(key=entropy, salt='TON default seed', 100000)[0:32]；
Ed25519(seed) → V4R2（basechain, walletId 默认 698983191）→ 测试网
bounceable 编码。实现全在 `blockchain_utils`（QuickCrypto + ED25519PrivateKey，
已是直接依赖，零新依赖）。spike：`app/tool/ton_native_spike.dart`（读
MNEMONIC 环境变量，助记词不落代码）。

- [x] 验证派生：基准地址 `kQBhj6...SPJ` **精确命中**（首次两版失败系算法
      记错，以 tonweb-mnemonic 源码为准）
- [x] 基准测试：24 词 → V4R2 → kQBhj6fkbvOAi-9UUA_oC4vfk8dRvGC62d6Goaq7FBSW3SPJ PASS

## 阶段 1：TON 原生派生模块 [ ]]

- [ ] 新建 `app/lib/wallet/ton_native.dart`：
  - `bool isTonNativeMnemonic(String mnemonic)` —— TON 词表 + crc 校验
  - `TonNativeKey deriveTonNativeKey(String mnemonic, {int index})` —— Ed25519
    （TON 原生助记词通常只出 0 号密钥，index 参数留兼容但固定 0）
- [ ] `wallet_core.dart` 增加从**现成 Ed25519 keypair** 构造 V4R2/V5R1 地址组
      的函数（现有 `deriveTonAddress` 只收助记词；ton_dart 的 WalletV4R2/V5R1
      支持直传 keypair，复用现有 `TonAddressSet` 编码逻辑）
- 验收：单测断言基准地址 + 6 种地址写法（kQ/0Q/EQ/UQ/raw/测试网）齐全

## 阶段 2：账户模型 [ ]]

- [ ] `WalletAccount` 加 `mnemonicFormat` 字段：`bip39`（默认，存量账户全归此）
      | `tonNative`
- [ ] `deriveAllAddresses` 按格式分流：`tonNative` 只算 TON 地址组，
      ETH/BTC 字段存 null（JSON 兼容：旧数据无此字段 → 读作 bip39）
- [ ] `displayAddress(chain)` 等下游对不支持链返回 null（已有 null 通道）
- 验收：`flutter analyze` 0 issues；存量账户数据迁移无感

## 阶段 3：UI 接线 [ ]]

- [ ] 导入流程（wallet wizard）：输入助记词 → 先 BIP39 校验，失败再 TON 原生
      校验 → 按格式建账户；TON 词导入界面加说明"该钱包仅支持 TON 链"
- [ ] asset_page 币种列表按账户格式过滤：`tonNative` 只显示 ton/ton-testnet
- [ ] 添加币种弹层同步过滤
- [ ] 备份导出页：tonNative 账户提示"此助记词仅恢复 TON 链资产"
- 验收：老板实操导入 wallet.ton.org 那份词，看到 kQBhj6 地址 + 8 月的
  3 笔 tGRAM 余额

## 阶段 4：收尾 [ ]]

- [ ] 全量 flutter analyze + 现有测试（LIBSODIUM_PATH 环境变量）
- [ ] worklog + commit（验收通过后）
- [ ] 可选后续：TON 原生账户的转账签名（ton_wallet_signer 已用 Ed25519，
      预计只需接原生私钥，留待实测）

## 关键决策记录

- 并列账户而非账户内双助记词（老板 2026-12-13 拍板）
- TON-only 账户币种过滤在**枚举层**做，不进隐藏币机制
- V4R2/V5R1 版本开关对 tonNative 账户同样适用（同一把 key 两个合约）

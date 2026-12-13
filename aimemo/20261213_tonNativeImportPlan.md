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

## 阶段 1：TON 原生派生模块 [x]

2026-12-13 完成：`app/lib/wallet/ton_native.dart`（isTonNativeMnemonic + 
deriveTonNativeSeed）；wallet_core 抽出 `_tonWalletFromPubKey` 公用构造
（SLIP-0010 与原生两条路径共用），新增 `deriveTonAddressFromNativeSeed`；
`DerivedAddressSet` 加 `tonNative` 标志（EVM/BTC 字段空串占位，
displayAddress 对 tonNative 账户的非 TON 链返回 null）；
`deriveAllAddressesFor` record 包装供 compute 跨 isolate 传格式。

- [x] `isTonNativeMnemonic`（版本校验）/ `deriveTonNativeSeed`
- [x] 基准地址 + 6 种地址写法（kQ/0Q/EQ/UQ/raw/测试网）由既有 encodeSet 覆盖

## 阶段 2：账户模型 [x]

2026-12-13 完成：`WalletAccount.mnemonicFormat`（'bip39' 默认 | 'tonNative'，
JSON 缺省回退 bip39，存量账户无感）；deriveAllAddresses 按格式分流。

- [x] 字段 + JSON round-trip + copyWith
- [x] tonNative 账户只派生 TON 地址组

## 阶段 3：UI 接线 [x]

2026-12-13 完成：导入流程先 BIP39 后 TON 原生双校验（wizard._next），
`_importedTonNative` 状态写进账户；asset_page 币种列表/隐藏托盘按账户
格式过滤（`_isTonNative`）；备份弹层对 tonNative 账户加橙色提示
`backupTonNativeNote`（仅恢复 TON 链资产）。

- [x] 导入识别 + 建账户带格式
- [x] 币种列表/隐藏托盘过滤（`_visibleCoins` / `_hiddenCoins`）
- [x] 添加币种弹层宿主链过滤（2026-12-13 评审 P2 补：`AddCoinDialog.chains`，
      tonNative 账户只列 TON 系；此前能添加一条永远不显示的 EVM 代币）
- [x] 备份页提示
- [x] ~~派生中呼吸三点~~（tonNative 账户非 TON 币种根本不渲染，无需改）

## 阶段 4：收尾 [x]

- [x] 全量 flutter analyze + 现有测试（LIBSODIUM_PATH 环境变量）
- [x] worklog + commit
- [x] TON 原生账户的转账签名接线（ae4540b：coin_sheet 按账户格式选私钥，
      tonNative 走 deriveTonNativeSeed + V4R2 默认）
- [x] 默认地址口径对齐 wallet.ton.org（04e7640：tonNative 展示 V4R2）

## 阶段 5：评审补漏 [x]（2026-12-13）

- [x] `_startFlow` 重置 `_importedTonNative`（导入后返回再「创建钱包」会卡死）
- [x] 双格式歧义：BIP39 与 TON 原生同时通过校验时弹窗让用户选格式
      （TON 用 BIP39 词表，24 词短语约 1/256 概率两边都过）
- [x] `isTonNativeMnemonic` 加 24 词硬性校验（tonweb 同款）
- [x] `tool/ton_native_spike.dart` 不再打印 seed（那是 Ed25519 私钥）
- [x] `test/ton_native_test.dart`：用 package:crypto 手写 PBKDF2 参考实现
      独立比对 seed，钉住 V4R2 地址向量（23×abandon + clean，非真实钱包）
- [ ] 待做：余额失败只染红、不留原因，排查得翻控制台（可考虑加 debug 日志）

## 关键决策记录

- 并列账户而非账户内双助记词（老板 2026-12-13 拍板）
- TON-only 账户币种过滤在**枚举层**做，不进隐藏币机制
- V4R2/V5R1 版本开关对 tonNative 账户同样适用（同一把 key 两个合约）

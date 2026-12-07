# SEP 信封硬化：助记词静默存储加 Secure Enclave 信封层

> 状态：`[待评审]`（本文档 2026-12-07 由 atomcode 起草，老板尚未拍板动工）
> 关联决策：Keychain 已够、PIN 只管锁屏（老板 2026-12-07 拍板，见 `app/lib/widgets/pin_prompt.dart` 头部决策注释）


## 1. 背景与问题

dawn（继承 einz）在 macOS 上被迫使用**文件型 Keychain**（`secure_store.dart`，`usesDataProtectionKeychain: false`）：

- 数据保护 Keychain（iOS 同款）要求 `keychain-access-groups` entitlement，该 entitlement 只能由 provisioning profile 背书；
- dawn 走 Developer ID 直接分发，无 profile → 每次 `SecItem*` 调用 `-34018`（2026-09-20 实测，去沙盒无解）；
- 文件型 Keychain 的条目 ACL 是**进程身份检查**而非硬件级保护：同用户进程绕过 ACL（如对未开 hardened runtime 的 dev 构建附加调试器读内存）在原理上可行。

**威胁场景**：攻击者拿到同用户权限的进程（恶意软件、被入侵的 AI agent）绕过 Keychain ACL 读走助记词条目。当前架构下这是静默存储层唯一的软肋；对解锁态物理接触、钓鱼、人因等威胁零增益。

## 2. 方案设计

在助记词 JSON 与 Keychain 条目之间加一层 **SEP（Secure Enclave）信封**：

```
现状：  助记词 JSON ────────────────→ Keychain 条目（ACL 保护）
硬化后：助记词 JSON → SEP 公钥加密 → 密文 → Keychain 条目（或普通文件）
                                        └─ SEP 私钥永远不出芯片，不可导出
```

- macOS/iOS 用 CryptoKit `SecureEnclave.P256`（私钥生成于芯片内，可导出的只是**绑定本机芯片**的密钥 blob）；
- 运行时模式不变：解锁后解密一次进内存缓存（`WalletStore._cache`），派生照旧现场算；
- 接线点只有 `WalletStore._flush` / `loadAccounts` 两端；
- Android 对应 Android Keystore 硬件绑定（Kotlin 平台通道）；Windows/Linux 无 SEP，回落明文 Keychain 双路径。

## 3. 工作量估算

| 阶段 | 内容 | 估算 |
|---|---|---|
| PoC（macOS 单平台） | Swift 平台通道 + 信封加解密 + WalletStore 两端接线 + 真机验证 | 1~2 天 |
| 产品化 | iOS 通道、Android Keystore 通道（Kotlin）、无 SEP 平台回落双路径、信封层抽象接口+fake（CI 无 SEP）、`ensureFreshInstall` 扩展、blob 损坏/芯片不可用等边界 | 3~5 天 |

依赖现状：Dart 侧无成熟 SEP 包（flutter_secure_storage 不暴露 SEP 加解密），平台通道原生代码（Swift/Kotlin）需自写自维护。

## 4. 代价与坑

1. **密钥 blob 芯片绑定**：换机/重置后旧密文永远打不开。恢复路径=用户纸上的 12 个词（信封保护静默副本而非唯一副本），但产品文案与卸载重装语义必须讲清"旧密文作废、须从助记词重灌"，否则客诉。
2. **平台通道是长期维护面**：Swift/Kotlin 原生代码跟随 Flutter 升级与系统安全策略演进。
3. **调试成本**：SEP 相关错误（entitlement/芯片状态）报错晦涩，真机才能复现。
4. **安全收益的真实边界**：只覆盖"Keychain 条目被同用户进程绕过 ACL 读走"这一场景；Keychain 全量泄露时损失范围不变（密文能被本机 SEP 解开），纯粹抬高"离机提取"的门槛。

## 5. 触发条件（满足其一再动工）

- [ ] 钱包开始承载**真实资金**（用户实付资产超过测试额度）；
- [ ] 准备**公开分发**（脱离熟人测试圈）；
- [ ] 出现同用户进程攻击的现实迹象（安全事件、渗透测试命中此面）。

## 6. 前置检查（动工前）

- [ ] 核实 release 打包脚本已启用 **hardened runtime**（Developer ID 公证要求，未公证则可能未开——它挡进程注入/调试器 attach，比 SEP 信封便宜得多，性价比第一优先）；
- [ ] 复核当时 `ensureFreshInstall` 语义与 SEP blob 生命周期的兼容设计。

## 7. 已否决的替代路线（备忘）

- **PIN 加密助记词**（老板 2026-12-07 讨论后否决）：低熵数字 PIN 的密文落 SQLite = 把秘密从硬件保险柜搬进可离线爆破的纸信封，防护上限反而从"硬件"降到"PIN 熵"；且不影响同用户进程级攻击者。PIN 的正确角色：锁屏闸门 + 将来加密导出/云备份时的信封密钥。
- **存各链密钥不存助记词**（老板 2026-12-07 讨论后否决）：隔离性 hardened 派生本已具备；代价是主秘密录入频率上升（人因攻击面）、备份碎片化。
- **加 PIN 确认门**：钱包架构下无功能必要性（添加账户不碰 PIN 加密密文），拍板不加。

## 8. 竞品评估（2026-12-07 调研）

CertiK 的移动钱包密钥保护分级：S0 明文落沙盒（劣质实现）→ S1 口令加密存储文件 → S2 Keychain/Keystore（TEE 背书）保管加密密钥 → S3 加 root/越狱检测 → S4 专用 TEE 可信应用管密钥（需厂商接口，天花板）。**软件钱包普遍到 S2/S3 为止**，公认剩余弱点是签名时私钥必进内存、可被特权攻击者 dump。

| 产品 | 静默存储 | 硬件区角色 | 增强措施 |
|---|---|---|---|
| MetaMask | 助记词+账户打包容成 Vault，用户密码派生密钥（PBKDF2+AES）加密后落普通存储 | **密码本身**存 iOS Keychain/Android Keystore（TEE），解锁时取出解 Vault | 生物识别取出密码；seedless 云备份（OAuth） |
| Trust Wallet | 私钥 AES 加密存本机 | passcode 哈希存防篡改 keystore | App Lock + 签名前生物认证 |
| Uniswap Wallet | 助记词/私钥存 iOS Keychain，**条目由 SEP 硬件密钥加密** | SEP 只管包裹密钥；展示/签名走原生 Swift，私钥不碰 JS 层（Rust 签名） | 看助记词/签名前 Face ID；iCloud 备份前用户密码+Argon2 再加密 |
| Kraken Wallet | 助记词**总是加密形态**存 Keychain/Keystore | App Lock 随机 64 字节密钥（存 Keychain，取用要生物认证）再包一层 | 无保护/App Lock/密码三层可叠加（Argon2 派生）；错密码递增延迟 |

**行业公约数**：①助记词明文不落普通存储；②硬件安全区只管"包裹密钥/密码"，业务签名私钥在内存（TEE 不提供 secp256k1 签名接口）；③生物识别门敏感操作（看助记词/签名）；④root/越狱检测；⑤云备份必须客户端加密。dawn 现状（助记词只住 Keychain、密钥现算、`this_device` 不迁移）即 S2 档标准形态。

## 9. 其他待评审增强项（另一 agent 建议，2026-12-07）

### 9.1 静态加密 Vault（PBKDF2 + AES-GCM，明文只驻内存）

若要对齐主流水平（MetaMask/Kraken 同款形态），大概率需补：助记词等秘密以 **AES-256-GCM 密文**落 Keychain/存储，包裹密钥由用户密码/锁屏码经 PBKDF2/Argon2 派生，**明文只驻内存**（解锁后解一次进内存缓存，退出/锁屏即弃）。与本文档 §2 SEP 信封的关系：SEP 信封是"硬件绑定"的包裹密钥来源，Vault 是"信封格式 + 内存生命周期纪律"本身——两者可独立实施，Vault 优先级更高（不依赖 SEP，全平台一致，Kraken 无 SEP 也这么干）。注意与已否决的"PIN 加密助记词"的区别：Vault 的包裹密钥来源可选项里**不含低熵独立数字 PIN 强加于 Keychain 之上**的场景，且落点仍是 Keychain 而非 SQLite（参见 §7 第一条）。

### 9.2 导入/导出助记词的防截屏、防剪贴板残留

看助记词/导入助记词是明文经过 UI 的两个窗口期，主流做法：

- **防截屏**：iOS 用含 `SecureField`/遮蔽快照的原生组件（截屏仅得空白/遮罩）；Android 用 `FLAG_SECURE`；桌面 Flutter 无系统级 API，可截获系统截屏通知后立即隐藏明文（尽力而为，需在评审时明确"桌面端是弱保证"）；
- **防剪贴板残留**：粘贴导入后**主动清剪贴板**（`UIPasteboard.general.items = []` / `Clipboard.setData(empty)`），或用限时/一次性剪贴板语义；禁止把助记词放入系统剪贴板的任何路径（复制导出一律走"逐词确认"交互）；
- 配套：导出交互走逐词抄写确认（Uniswap 同款），不做"一键复制助记词"。

这两块与 SEP 信封互补：信封护"静默"，本节护"过屏"——按另一 agent 的判断，**这两块才是助记词保护的核心**，建议与 §9.1 一起排在 SEP 信封之前。

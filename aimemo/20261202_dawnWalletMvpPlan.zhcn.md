# dawnWallet MVP 计划（2026-12-02 老板拍板）

状态：`[执行中]`（阶段 0-2 已完成，阶段 3 进行中）
来源：todo.md + 本计划；品牌规范 design/dawn-brand-and-icon-guidelines.md
进度看板：`projectPlan.md`（本目录）

## 0. 已拍板决策

| # | 决策 |
| --- | --- |
| D1 | 聊天/服务端功能**彻底裁掉**：删全部聊天、语音、转写、群聊、附件、demo space、server bootstrap 逻辑，只保留壳层（PIN 锁、secure_store、通用组件） |
| D2 | 界面主题按 DAWN 品牌规范：深 navy 背景 + 白/薰衣草/紫/电蓝/青 冷光系，替换 einz 粉蓝 |
| D3 | 以太坊技术路线：**web3dart 一把梭**（BIP39/44 可用配套库），不自研签名/RPC |
| D4 | MVP 只支持以太坊；BTC/Polygon/TON 后续再加 |
| D5 | bundle id：正式 `faronear.dawn`，测试 `faronear.dawn.test` |
| D6 | 概念模型：一份助记词 = 一个**账户**；每条链派生的地址 = **卡号** |

> 2026-12-03 增补：D5 落地时老板在 Apple 后台建了精确 profile，
> 最终 bundle id = `faronear.dawn.wallet`（macOS debug = `.dev`）。

## 1. 阶段 0 · 品牌与壳层 `[已完成]`

验收：app 能以 DAWN 名称/图标/主题启动。实际完成于 2026-12-02（74ed2364/4f1719d2）。

- [x] bundle id 全平台 faronear.dawn.wallet(.test/.dev)
- [x] 图标替换 design/dawn-wallet-icon.png（各平台全套尺寸），应用名改 DAWN Wallet
- [x] l10n 文案全面去 einz 化
- [x] 主题色 token 换 DAWN navy 系

## 2. 阶段 1 · 钱包核心库（app/lib/wallet/）`[已完成]`

验收：核心逻辑有单元测试（BIP39/44 标准向量），不依赖 UI。完成于 2026-12-03（14fa8773/9453b38d）。

- [x] 依赖引入：web3dart 3.0.3 + bip32_plus + qr_flutter；bip39 1.0.6 vendor 化（pointycastle 3/4 冲突解不开，API 兼容）
- [x] 助记词：生成（128/256 bit）、BIP39 校验、导入（trim+lower 容错）
- [x] 派生：m/44'/60'/0'/0/x → secp256k1 → EIP-55 地址（带 0x）
- [x] 私钥加密存储：wallet_store.dart，助记词整包进 flutter_secure_storage（accounts 段）
- [x] RPC 客户端：余额、nonce、gas、ETH 转账签名广播（EIP-155，默认公共端点列表）
- [x] 收款二维码（QrCode+QrPainter 自绘，避开 QrImageView 坑）

## 3. 阶段 2 · UI 改造 `[已完成]`

完成于 2026-12-03（b4a7b2b6/8f022c8d/c052cbbc/e87b43a9）。

- [x] wizard：新建 wallet_wizard.dart（创建/导入助记词、备份确认抄写校验、命名）
- [x] 资产页：新建 asset_page.dart（账户名弹层、链选择器留位、余额卡、收款码、转账 sheet）
- [x] 裁剪：-42,892 行——chat_page 15.5k 行、setup_page、语音/转写/群聊/附件/demo space/server 栈全删；
      pubspec 减 13 个包；main.dart 重写纯钱包启动门；lock_page 解锁直进资产页

## 4. 阶段 3 · 数据与测试 `[待开发]`

- [ ] 本地存储新 schema：spaces/messages/drafts 等聊天表还在 drift schema 里（app_lock 清理逻辑在用），重设计为账户/卡号元数据
- [x] CI 产物命名去 einz（dawn-app-*/dawn-tui-*，93fc41ec 已做）
- [ ] CI 里的 cli/server 测试步骤、libsodium Windows 下载——待 server/cli 归档时一并处理
- [ ] App Store 描述文件重建后更新 workflow（"Einz Dist Appstore" → Faronear 系）

## 5. 阶段 4 · 清理 `[待开发]`

- [ ] server/ cli/ 归档去留（老板决定）
- [x] docs/README 清理（522f932，2026-12-26）
- [ ] aimemo.einz/ 归档去留

## 风险与备注

- 裁剪后资产页为**新写文件**（非原地改），避免巨型 diff——已按此执行
- 老板会自行改 l10n 文案 → 断言引用文案时注意同步（历史教训）
- golden 政策照旧：禁止自动重刷，失配保持红不处理
- app 测试需 `LIBSODIUM_PATH=/opt/homebrew/lib/libsodium.dylib`（app_lock 走 sodium）

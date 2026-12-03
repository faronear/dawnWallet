# dawnWallet MVP 计划（2026-12-02 老板拍板）

状态：`[待开发]`
来源：todo.md + 本计划；品牌规范 design/dawn-brand-and-icon-guidelines.md

## 0. 已拍板决策

| # | 决策 |
| --- | --- |
| D1 | 聊天/服务端功能**彻底裁掉**：删全部聊天、语音、转写、群聊、附件、demo space、server bootstrap 逻辑，只保留壳层（PIN 锁、secure_store、通用组件） |
| D2 | 界面主题按 DAWN 品牌规范：深 navy 背景 + 白/薰衣草/紫/电蓝/青 冷光系，替换 einz 粉蓝 |
| D3 | 以太坊技术路线：**web3dart 一把梭**（BIP39/44 可用配套库），不自研签名/RPC |
| D4 | MVP 只支持以太坊；BTC/Polygon/TON 后续再加 |
| D5 | bundle id：正式 `faronear.dawn`，测试 `faronear.dawn.test` |
| D6 | 概念模型：一份助记词 = 一个**账户**；每条链派生的地址 = **卡号** |

## 1. 阶段 0 · 品牌与壳层

验收：app 能以 DAWN 名称/图标/主题启动。

- [ ] iOS/macOS bundle id 改 faronear.dawn / faronear.dawn.test（android applicationId 同步）
- [ ] 图标替换 design/dawn-wallet-icon.png（各平台全套尺寸），应用名改 DAWN Wallet
- [ ] l10n 文案全面去 einz 化（应用名、首启引导、锁屏等）
- [ ] 主题色 token 换 DAWN navy 系（seed/background/容器/强调色集中定义处）

## 2. 阶段 1 · 钱包核心库（app/lib/wallet/）

验收：核心逻辑有单元测试（BIP39/44 标准向量），不依赖 UI。

- [ ] 依赖引入：web3dart + BIP39/BIP32（或 web3dart 直含）+配套
- [ ] 助记词：生成（128/256 bit）、BIP39 校验、导入、中文词表可选
- [ ] 派生：m/44'/60'/0'/0/x → secp256k1 → EIP-55 校验和地址
- [ ] 私钥加密存储：复用 flutter_secure_storage（沿用 einz.secure. 前缀体系改名 dawn.secure.）
- [ ] RPC 客户端：余额、nonce、gas 估算、交易签名（EIP-155）与广播
- [ ] 收款二维码（qr_flutter 已有依赖）

## 3. 阶段 2 · UI 改造

- [ ] wizard：setup_page 改造 → 创建/导入助记词、备份确认（抄写校验）
- [ ] 资产页（原聊天页壳层重写）：
  - [ ] 左上 Logo 旁可编辑账户名 + 切换/添加账户弹层（复用 space_switcher 弹层模式）
  - [ ] 账户名下一行：区块链选择器（MVP 只有 Ethereum，但 UI 畂位）
  - [ ] 地址/余额卡片、转账（地址/金额/gas/确认）、收款码展示
- [ ] 裁剪删除：chat_page 业务逻辑、语音通话、转写、群聊、附件、demo_space、server_config/ws_realtime、burn_after 等聊天专属模块
- [ ] PIN 锁与 lock_page 保留并接新数据层

## 4. 阶段 3 · 数据与测试

- [ ] 本地存储：账户元数据（名称、派生索引）——评估 drift 是否保留，或改轻量 JSON+secure_store
- [ ] 钱包核心单元测试（助记词/派生/签名向量）
- [ ] CI buildMultiPlatform.yml 更新（版本号脚本、产物、libsodium 可能可删）

## 5. 阶段 4 · 清理

- [ ] server/ cli/ 归档或迁移出仓（老板决定去留）
- [ ] docs/README 清理 einz 残留
- [ ] 测试目录大清理（聊天相关 golden/用例）

## 风险与备注

- chat_page.dart 15.5k 行，裁剪时资产页建议**新写文件**而非原地改，避免巨型 diff
- 老板会自行改 l10n 文案 → 断言引用文案时注意同步（历史教训）
- golden 政策照旧：禁止自动重刷，失配保持红不处理

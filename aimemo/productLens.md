# productLens —— DAWN Wallet 产品透镜

## 定位
DAWN Wallet：从 einz 聊天应用裁剪重塑而来的极简区块链钱包。品牌愿景见 `design/dawn-brand-and-icon-guidelines.md`——minimal digital-asset superapp 的第一个产品。

## 核心概念
- **账户（account）** = 一份助记词（BIP39）。用户可建立/导入一或多份。
- **卡号（address）** = 每个账户为不同区块链派生的地址（BIP44）。
- MVP 只支持以太坊；BTC / Polygon / TON 后续再扩。

## 界面结构（规划）
- **wizard**：引导建立/导入助记词账户。
- **资产页**（原 einz 聊天页位置）：
  - 左上 Logo 旁可编辑账户名，点击弹层切换/添加账户（对应原秘境列表弹层）。
  - 账户名下一行：区块链选择器（MVP 仅 Ethereum，UI 留位）。

## 状态
- `[已实现]` 品牌重塑：bundle id faronear.dawn（debug 为 .test）、DAWN navy 主题、图标、应用名、l10n 去 einz 化（commit 74ed2364 / 4f1719d2）。
- `[待开发]` 钱包核心（BIP39/44、派生、签名、RPC）、wizard、资产页、聊天功能裁剪——见 `20261202_dawnWalletMvpPlan.zhcn.md`（在 aimemo.einz/）。

## 约束
- MVP 以太坊 only；web3dart 技术路线（老板拍板 2026-12-02）。
- 聊天/服务端功能彻底裁掉，只留壳层（PIN 锁、secure_store、通用组件）。
- golden 测试政策照旧：禁止自动重刷。

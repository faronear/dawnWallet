# productLens —— DAWN Wallet 产品透镜

## 定位
DAWN Wallet：从 einz 聊天应用裁剪重塑而来的极简区块链钱包。品牌愿景见 `design/dawn-brand-and-icon-guidelines.md`——minimal digital-asset superapp 的第一个产品。

## 开发总方针（所有 agents 必读）

**最大化复用 einz 现成实现，而不是重写。**（老板 2026-12-03 拍板）

- dawnWallet 本就由 einz 复制而来，einz 仓库（`~/productX/einz`）持续活跃开发，
  大量 UI 组件、交互模式、l10n 文案、测试基建都是现成且久经打磨的。
- **遇到任何需求先问：einz 里是不是已经有现成的？** 有 → 原样搬文件/搬代码
  （只剥聊天专属依赖），没有 → 才动手新写。
- 像素级复刻优先于"聪明重写"：菜单尺寸（menu_metrics）、弹层组件
  （OptionPickerSheet/SheetCloseButton）、确认框（showEscDialog + dialog_keyboard）、
  l10n 键名……直接复用，视觉与交互 100% 一致，且后续 einz 侧的改进可以低成本跟搬。
- 参考实现：资产页主菜单（asset_page.dart ☰ → 语言/关于/退出）就是按此方针
  做的，commit baa3b23a。
- 注意 einz 是活跃仓库：搬代码前 `git log` 看一眼上游最新版（如语言弹层
  59891beb 就比我们快照里的新），搬最新不搬旧。

## 核心概念
- **账户（account）** = 一份助记词（BIP39）。用户可建立/导入一或多份。
- **卡号（address）** = 每个账户为不同区块链派生的地址（BIP44）。
- MVP 只支持以太坊；BTC / Polygon / TON 后续再扩。

## 界面结构
- **wizard**：引导建立/导入助记词账户（wallet_wizard.dart）。
- **资产页**（asset_page.dart，原 einz 聊天页位置）：
  - 左上 Logo（→关于弹层）旁账户名+下拉箭头（→账户切换/添加弹层，对应原秘境列表弹层）。
  - 右上 ☰ 主菜单：界面语言 / 关于 / 退出本应用（einz 同款，见上方总方针）。
  - 账户名下一行：区块链选择器（MVP 仅 Ethereum，UI 留位）。
  - 币种卡片列表：每卡两行——币种名/余额 + 一行最通用收款地址
    （`deriveDisplayAddress`：EVM 0x / BTC legacy `1…` / TON V5R1 raw `0:hex`，老板 2026-12-07）。

## 状态
- `[已实现]` 品牌重塑：bundle id faronear.dawn.wallet（macOS debug .dev）、DAWN navy 主题、图标、应用名、l10n 去 einz 化（74ed2364 / 4f1719d2 / 0f267497）。
- `[已实现]` 钱包核心（BIP39/44 派生、secure 存储、RPC、签名广播）+ wizard + 资产页 + 聊天栈裁剪（-4.3 万行）——阶段 0-2 全部完成（2026-12-03）。
- `[待开发]` 阶段 3（本地库 schema 重设计、CI 收尾）与阶段 4（server/cli 归档）——见 `20261202_dawnWalletMvpPlan.zhcn.md`。

## 约束
- MVP 以太坊 only；web3dart 技术路线（老板拍板 2026-12-02）。
- 聊天/服务端功能彻底裁掉，只留壳层（PIN 锁、secure_store、通用组件）。
- golden 测试政策照旧：禁止自动重刷。
- app 测试需 `LIBSODIUM_PATH=/opt/homebrew/lib/libsodium.dylib`。
- **弹层关闭规则（老板 2026-12-04）**：dialog 类弹窗（通常含文字输入）必须点
  取消/保存按钮才关闭，`barrierDismissible: false`；非 dialog 的底部弹层
  （通常只含选项点击）点弹层外任何地方即关。
- **弹层高度必须留出顶栏（老板 2026-12-21）**：iPhone XR 上高弹层盖满窗口会把
  关闭钮压到系统时间处点不到。所有底部弹层封顶高度统一为
  `屏高 − 顶部安全区 − kToolbarHeight − 8`，且必须随 resize 实时重算。详见
  `20261221_sheetTopClearance.md`。

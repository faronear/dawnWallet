# projectPlan —— DAWN Wallet 开发计划

完整计划与决策记录：`20261202_dawnWalletMvpPlan.zhcn.md`（本目录，含老板拍板与完成详情）。
本文件是**进度看板**：只列条目，勾选状态与决策档案保持同步。

## 阶段 0 · 品牌与壳层 `[已完成 2026-12-02]`
- [x] bundle id 全平台 faronear.dawn.wallet（macOS debug .dev）（74ed2364/4f1719d2/0f267497/de4b0d68）
- [x] 图标/应用名/l10n 去 einz 化
- [x] 主题换 DAWN navy 系（seed 电蓝 0xFF2E6BFF）

## 阶段 1 · 钱包核心库 `[已完成 2026-12-03]`
- [x] web3dart 3.0.3 + bip32_plus + bip39（vendor 化）+ wallet 包
- [x] 助记词生成/校验/导入 + 单元测试（BIP39/44 官方向量）
- [x] 派生 m/44'/60'/0'/0/x → EIP-55 地址
- [x] 助记词/私钥入 flutter_secure_storage（wallet_store）
- [x] RPC 客户端 + EIP-155 签名广播（rpc_client）
- [x] 收款二维码（自绘 QrPainter）

## 阶段 2 · UI 改造 `[已完成 2026-12-03]`
- [x] wizard（创建/导入助记词、备份确认）（wallet_wizard.dart）
- [x] 资产页新写（账户名弹层、链选择器留位、余额/转账/收款）（asset_page.dart）
- [x] 裁剪聊天栈：-42,892 行，43 文件；main.dart 重写纯钱包启动门（c052cbbc）
- [x] pubspec 减 13 个聊天依赖（e87b43a9）

## 阶段 3 · 数据与测试 `[进行中]`
- [ ] 本地存储新 schema：聊天表（spaces/messages/drafts 等）还在 drift schema，重设计为账户/卡号元数据
- [x] CI 产物命名去 einz（93fc41ec）
- [ ] CI cli/server 测试步骤与 libsodium Windows 下载——待归档时处理
- [ ] App Store 描述文件重建后更新 workflow（老板后台操作）

## 阶段 4 · 清理 `[大部分完成 2026-12-03]`
- [x] server/ cli/ 删除（4c796898）——参考复用统一回源 productX/einz；shared/ 保留（app_lock 依赖其 sodium 加密栈）
- [x] docs/ 清理（522f932，2026-12-26 老板确认全删 15 个 md）
- [ ] aimemo.einz/ 归档去留
- [x] logo/ 目录旧 einz logo 清理（68742fd0，老板手动删除）

## 阶段 5 · 手续费体系 `[进行中]`
- [x] BTC：起点 0.1 sat/vB、多数据源兜底、来源 URL + 更新时间、失败翻红、sat/vB × vB = sat 等式
- [x] EVM：baseFee + p10/p50/p90 小费、动态下界、来源 URL + 更新时间、gwei × gas = gwei 等式
- [x] TON：jetton transfer + 0.05 GRAM 押金（覆盖新地址部署费，未用退回）
- [x] TON：seqno 前进后用 v3 traces 校验整条消息链的 aborted / compute exit_code / bounced，失败不再报「已确认」（老板 2026-12-16）
- [ ] TON：进一步校验收款方 jetton 余额确实增加（当前只校验执行结果，不查收款账本）

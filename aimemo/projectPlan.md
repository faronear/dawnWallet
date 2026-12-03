# projectPlan —— DAWN Wallet 开发计划

完整计划与决策记录：`aimemo.einz/20261202_dawnWalletMvpPlan.zhcn.md`（含老板三项拍板）。

## 阶段 0 · 品牌与壳层
- [x] bundle id 全平台 faronear.dawn（debug .test）（commit 74ed2364 / 4f1719d2）
- [x] 图标/应用名/l10n 去 einz 化
- [x] 主题换 DAWN navy 系（seed 电蓝 0xFF2E6BFF）

## 阶段 1 · 钱包核心库
- [ ] 引入 web3dart + BIP39/BIP32
- [ ] 助记词生成/校验/导入 + 单元测试（标准向量）
- [ ] 派生 m/44'/60'/0'/0/x → 地址
- [ ] 私钥入 flutter_secure_storage
- [ ] RPC 客户端 + EIP-155 签名广播
- [ ] 收款二维码

## 阶段 2 · UI 改造
- [ ] wizard（创建/导入助记词、备份确认）
- [ ] 资产页新写（账户名弹层、链选择器、余额/转账/收款）
- [ ] 裁剪聊天/语音/转写/群聊/附件/demo space/server bootstrap

## 阶段 3 · 数据与测试
- [ ] 本地存储新 schema（账户/卡号元数据）
- [ ] CI buildMultiPlatform.yml 更新（产物命名去 einz、libsodium 可能可删）

## 阶段 4 · 清理
- [ ] server/ cli/ 归档去留（老板决定）
- [ ] docs/README 清理
- [ ] aimemo.einz/ 归档去留

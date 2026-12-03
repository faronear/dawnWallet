# resourceMap —— 软硬件与第三方资源

## 本机（老板开发机）
- macOS + Xcode 26.x（macOS 27.0 SDK）；Flutter stable； signing team CQ6733CTMV
- 本地构建产物：app/build/macos/...；正式产物统一根目录 _release.gitomit/

## CI
- GitHub Actions：.github/workflows/buildMultiPlatform.yml（唯一构建工作流，手动触发）
- 版本号唯一出处：scripts/appVersion.js（yymm.ddhh.mm，UTC）

## 区块链（MVP 规划）
- 以太坊：RPC 节点待定（公共 RPC 或自建）；web3dart 库
- 后续：BTC / Polygon / TON

## 遗留（einz 时代，裁剪后删除）
- einz.tic.cc 服务端、whisper 部署、libsodium（Windows CI 下载）

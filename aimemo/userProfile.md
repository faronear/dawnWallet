# userProfile —— 老板协作画像

## 称呼
用系统用户名 `luk` 称呼老板。

## 工作习惯
- 常在 AI 工作期间自行修改 l10n 文案措辞 → 测试断言引用旧文案失配是常见坑。
- 喜欢先评估、拍板再动手；三个决策（裁剪/navy/web3dart）都是选项式拍板。
- 中美两地工作 → 版本号/时间戳一律用 UTC。

## 偏好与决定
- 2026-12-02：聊天功能彻底裁掉（不留隐藏入口）；界面用 DAWN navy 系；web3dart 一把梭。
- macOS 仅 development 签名自用，公证暂不做。
- golden 测试禁止自动重刷。
- 自己在终端跑 flutter run；AI 改完代码用 `npm run app-mac-reload` 发热信号（LEVEL=1 重载 / LEVEL=2 重启，iOS/Android 有对应 app-ios-reload / app-apk-reload）。pid 文件名以 package.json 里各 run script 为准（macOS 为 /tmp/dawnWallet_flutter_macos.pid）。不要再用老的 /tmp/einz_flutter.pid——已废弃多次，老板强调过。

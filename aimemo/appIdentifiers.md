# 应用标识登记（bundle id / package id）

各平台、发行版与测试版的唯一标识集中登记处。前缀体系的**单一来源**就是这里的 bundle id：
`SecureStore` 运行时用 `package_info_plus` 取 `packageName + '.'` 作 Keychain key 前缀
（见 `app/lib/data/secure_store.dart`），所以改 bundle id 会连带换密钥命名空间。

## 正式版（发行）

| 平台 | bundle id / applicationId | 配置位置 |
|---|---|---|
| iOS | `faronear.dawn.wallet` | `app/ios/Runner.xcodeproj/project.pbxproj` Release (97C14707) + Profile (249021D4) |
| macOS | `faronear.dawn.wallet` | `app/macos/Runner/Configs/AppInfo.xcconfig` (`PRODUCT_BUNDLE_IDENTIFIER`) |
| Android | `faronear.dawn.wallet` | `app/android/app/build.gradle.kts` `defaultConfig.applicationId`（namespace 同值） |

正式版 Keychain 前缀：`faronear.dawn.wallet.`

## 测试版（debug）

| 平台 | bundle id / applicationId | 配置位置 |
|---|---|---|
| iOS | `faronear.dawn.wallet.dev` | `app/ios/Runner.xcodeproj/project.pbxproj` Debug (97C14706)，2026-12-09 加 |
| macOS | `faronear.dawn.wallet.dev` | `app/macos/Runner.xcodeproj/project.pbxproj` Debug (33CC10FC)，此前已有 |
| Android | `faronear.dawn.wallet.dev` | `app/android/app/build.gradle.kts` `buildTypes.debug.applicationIdSuffix = ".dev"`，2026-12-09 加 |

测试版 Keychain 前缀：`faronear.dawn.wallet.dev.`

## 测试 target（非 app 产物）

| 平台 | bundle id | 说明 |
|---|---|---|
| iOS RunnerTests | `faronear.dawn.wallet.RunnerTests` | Debug/Release/Profile 三个配置同值 |
| macOS RunnerTests | `faronear.dawn.wallet.RunnerTests` | Debug/Release/Profile 三个配置同值 |

## 派生规则与设计约定

- **测试版 = 正式版 + `.dev` 后缀**，三平台统一；测试版与正式版可同机并存，沙盒容器、Keychain、数据目录天然隔离。
- **Keychain 前缀 = 运行时 bundle id + `.`**，不再用 dart-define（2026-12-09 大统一，见 `wl20261209T053326.337241Z.json`）。改动前缀 = 换命名空间 = 旧密钥失效。
- **SQLite 库名**：`app.sqlite`（`app/lib/data/local_database.dart` 的 drift `name`，2026-12-09 定，通用化不随包名变）。
- **debug 数据目录**：`devDataDir=dev` define 让 SQLite/附件/缓存落进沙盒基础目录下的 `dev/` 子目录（`app/lib/data/dev_data_dir.dart`）。
- **macOS 产物名**：`dawnWallet.app`（`AppInfo.xcconfig` 的 `PRODUCT_NAME`，2026-12-09 定）；iOS 产物仍是 `Runner.app`（iOS target 名）。
- **签名/团队**：`DEVELOPMENT_TEAM = CQ6733CTMV`；iOS Release 用 `Faronear Dist Adhoc` profile；macOS 公证 profile `einz-notary`（外部凭证名，未改）。

## 变更记录

- 2026-12-02：全平台 `cc.tic.einz` → `faronear.dawn.wallet`（`wl20261202T150033Z.json`）。
- 2026-12-03：bundle id 精确化到 `.wallet`（`wl20261203T050614Z.json`）。
- 2026-12-09：iOS/Android 增加 `.dev` 测试 bundle id；Keychain 前缀改为 bundle id 派生（`wl20261209T053326.337241Z.json`）。

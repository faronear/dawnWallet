# 弹层高度必须始终留出顶栏（老板 2026-12-21 拍板）

## 约束

所有底部弹层在手机上必须始终给顶栏（状态栏 + 应用顶栏）留出空间，关闭按钮任何时候都不能被顶到系统状态栏区域。

## 为什么（不可回退的理由）

老板在 iPhone XR 上实测：很高的弹层盖满整个窗口后，弹层顶部的关闭按钮被压到手机系统时间所在的顶部状态栏区域，导致点不到关闭钮、弹层关不掉。留顶栏就是为了保证关闭钮随时可点。

## 落地口径

- **币种详情弹层**（coin_sheet.dart）：固定高度，顶边贴在顶栏下方、盖住币种列表。公式为 `屏高 − 顶部安全区 − kToolbarHeight − 8`。
- **其他弹层**（设置弹层、账户切换、助记词备份、导入格式、通用选项、关于等）：统一走 `showDawnBottomSheet`（app/lib/widgets/sheet_metrics.dart）。打开时按内容高度；内容过高时封顶到与币种弹层同一高度。矮内容仍贴合内容，不强行撑满。
- **单一源**：`kSheetMaxHeight(screenHeight, topInset)` 定义在 `sheet_metrics.dart`，币种弹层与其他弹层共用同一公式，改一处全局生效。

## 必须注意的实现陷阱

1. `topInset`（顶部安全区）必须从**调用方** context 取。`showModalBottomSheet` 的 builder context 被 `removePadding(removeTop: true)` 抹成 0，在 builder 里取会算错。
2. `maxHeight` 不能只在打开瞬间算一次。若通过 `showModalBottomSheet` 的 `constraints` 传入，桌面窗口 resize 压矮后旧上限不动，高弹层会顶到窗口顶部——这正是 iPhone XR 那个 bug 的桌面版复现。
   正确做法：`showDawnBottomSheet` 在 builder 内用 `ConstrainedBox`，按当前 `MediaQuery` 每次重建实时算 `kSheetMaxHeight`，窗口变矮弹层随之收窄。
3. 回归测试：`app/test/sheet_metrics_test.dart` 盯住 resize 后顶边仍为 `kToolbarHeight + 8`；`coin_sheet_pager_test.dart` 盯住币种弹层真机尺寸下盖到币种列表。

## 相关

- 代码：`app/lib/widgets/sheet_metrics.dart`、`app/lib/wallet/coin_sheet.dart`
- 历史：2026-12-21 顶栏新布局试验中，钱包名称行删掉后弹层高度口径一并收敛；相关决策见 worklog `wl20261220T232455.493Z.json`。

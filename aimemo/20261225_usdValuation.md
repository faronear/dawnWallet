# 2026-12-25 USD 单价与资产估值口径

## 一级 / 二级关系（老板 2026-12-25 确认）

- **市场单价（一级）**：直接来自 API 币价快照，不依赖余额。
  - 测试网 / 无报价映射：整行不渲染。
  - 无历史价：`$—`（占位仅属于单价）。
  - 缺价 / 已无报价 / 取价失败：沿用旧价并染红。
  - **呼吸**：只跟币价自己的查询（`UsdValuation.loading`），与资产卡、弹层一致。
- **资产估值（二级）**：`余额 × 市场单价`，由两路输入共同决定。
  - 余额 `...` / null：不渲染。
  - 不能计算（缺价 / 余额不可解析）且**初次计算成功前**：不渲染，不显示 `$—` 占位。
  - 初次计算成功后：显示最新估值；不能计算时沿用历史估值。
  - **染红**：现价或余额任一为旧/失败即红（`_failed`、`_staleKeys`、`balanceFailed`、
    余额不可解析）；沿用旧值只翻红，与全 app "失败只翻红" 一致。
  - **呼吸**：现价或余额任一在呼吸查询就呼吸（资产卡 `_pricesLoading || refreshing`；
    弹层 `valuation.loading || _loading`）。

## 共享范围（老板 2026-12-25 追问确认）

- `_usd` 是**每个资产页实例一份** `UsdValuation`（`asset_page.dart:203`），按
  `WalletCoin.key`（`chain` 或 `chain:合约地址`，`wallet_coin_store.dart:91`）索引。
- 可见列表卡、隐藏币托盘打开的弹层，都传同一份 `valuation: _usd`；无额外 API 请求。
- `coin.key` **不含地址格式 / TON 合约版本**，所以 BTC 的 Legacy / SegWit / Taproot、
  TON 的 V4R2 / V5R1 等"同一币种的多个抽屉"共用同一份单价与历史估值。
- 切钱包：`resetForAccount()` 清 `_lastTexts` / `_staleKeys`，保留 `_prices`（币价是全局行情）。
- **不会串的原因**：余额是按地址槽各自存的，资产价在余额就绪时永远用「当前抽屉余额 × 共享币价」
  重算，不会拿旧抽屉的金额；弹层切 BTC 地址格式 / TON 版本时新地址槽未查过会把
  `_balance` 恢复成 `...`（`coin_sheet.dart:2972`），此时 `textFor` 返回 null 不渲染，
  正好挡住旧抽屉历史估值露出来。缺价/余额失败沿用的历史估值本就是标红近似值，
  按币种粒度共用合理，无需按抽屉再拆一层。

## 实现位置

- `app/lib/wallet/usd_valuation.dart`：`UsdValuation extends ChangeNotifier`，
  `textFor` / `failedFor` / `unitPriceTextFor` / `unitPriceFailedFor` / `loading`。
- `app/lib/wallet/asset_page.dart`：`_refreshPrices` 同步 `_usd.setLoading`；
  `_coinUsdFailed` 传入 `_balanceFailedKeys`；`_CoinCard` 资产价呼吸条件。
- `app/lib/wallet/coin_sheet.dart`：`_CoinSheetBodyState` 监听 `valuation` 变化；
  胶囊美元行按一级/二级规则渲染。
- 回归：`app/test/usd_valuation_test.dart`、`app/test/coin_sheet_usd_price_test.dart`、
  `app/test/asset_card_price_row_test.dart`。

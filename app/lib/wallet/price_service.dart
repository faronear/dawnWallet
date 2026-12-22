/// 取价入口（老板 2026-12-22）：业务代码只调这里，换数据源只改
/// [defaultPriceProvider] 一处，其余调用点一行不动。
library;

import 'cmc_price_provider.dart' show CmcPriceProvider;
import 'price_provider.dart' show PriceProvider;

/// 当前供应商。将来换源（CoinGecko / 交易所直连 …）只改这一行返回值。
PriceProvider defaultPriceProvider() => CmcPriceProvider();

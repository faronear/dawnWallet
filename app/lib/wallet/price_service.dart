/// 取价入口（老板 2026-12-22）：业务代码只调这里，换数据源只改
/// [defaultPriceProvider] 一处，其余调用点一行不动。
library;

import 'coingecko_price_provider.dart' show CoinGeckoPriceProvider;
import 'price_provider.dart' show PriceProvider;

/// 当前供应商。将来换源（交易所直连 / CMC …）只改这一行返回值。
/// 2026-12-22：先用老板已配 key 的 CoinGecko Demo 层。
/// 2026-12-25：懒加载单例——本函数在 UI 热路径（每币每次 rebuild）被调用，
/// 每次新建会泄漏 http.Client，故缓存一份复用。
PriceProvider defaultPriceProvider() => _provider;
final PriceProvider _provider = CoinGeckoPriceProvider();

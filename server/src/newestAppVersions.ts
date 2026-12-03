/**
 * 从 GitHub Releases 拉取各平台 App 的最新版本号（2026-12-03，自 productX/einz 同名模块移植）。
 *
 * 背景：CI（buildMultiPlatform.yml）每次发版会把旁车文件 `dawn-app-<platform>.version.txt`
 * 上传到 GitHub Releases 的 `latest` tag（内容是 yymm.ddhh.mm 版本号，从产物自己读，
 * 见 scripts/appVersion.js 的版本号规矩）。本模块按需惰性拉取这些文件，组成
 * `{ platform: version }` 的 map，供 /health 以 `newest_app_versions` 下发。
 *
 * 为什么是 server 中转而不是客户端直连 GitHub（老板 2026-12-03 定）：
 * - 客户端启动时直连 GitHub 在中国大陆可达性差，版本闸在最该工作的地方失效；
 * - /health 已经是启动必经探测，版本号搭车下发零额外往返；GitHub 的不可达只会让
 *   版本号**更新滞后**（stale 兜底顶着），不会让版本闸失效——鲁棒性差一个量级；
 * - 隐私面窄：用户的 IP/启动时间不给 GitHub，只有 server（VPS）访问。
 *
 * 拉取策略（与老板对齐的参数）：
 * - **5 分钟惰性 TTL**：读时检查 `now - fetchedAt > TTL` 才触发刷新（无流量不白拉）；
 * - **stale-while-revalidated**：过期后请求不等 GitHub，先返回旧值，拉到再替换——
 *   /health 的 3s 探测超时绝不能被外网抖动吃掉；
 * - **失败退避**：拉取失败按 30s→1m→2m→封顶 5m 退避，别贴着 TTL 硬撞；
 * - **stale 兜底**：内存里保留最后一次成功的 map；一次都没成功过 → 空 map
 *   （/health 就不下发该键，客户端行为与改动前完全一致）。
 *
 * 平台命名 = CI 旁车文件的 platform 段。macOS 有 dist/dev 两个产物，但版本号来自
 * 同一次构建（同一 buildName），取 dist 即可（dev 不上传，见 workflow 的 secrets 条件）。
 */

/** 各平台的旁车文件名（GitHub Release 资产名）。 */
export const APP_VERSION_ASSETS: readonly string[] = [
  "dawn-app-android.version.txt",
  "dawn-app-ios-appstore.version.txt",
  "dawn-app-macos-dist.version.txt",
  "dawn-app-windows.version.txt",
  "dawn-app-linux-x64.version.txt",
];

/** 资产名 → /health 里的 platform 键（客户端将来用 Platform.operatingSystem 自选）。 */
export function platformOfAsset(asset: string): string | null {
  const m = /^dawn-app-(.+)\.version\.txt$/.exec(asset);
  return m === null ? null : m[1];
}

/** 版本号格式（yymm.ddhh.mm）——与 CI 侧的防呆校验同一条正则。脏数据不下发。 */
const VERSION_RE = /^[0-9]{4}\.[0-9]{4}\.[0-9]{2}$/;

/** 各平台最新版本号 map，如 { android: "2612.0301.09", ios: "2612.0301.09" }。 */
export type NewestAppVersions = Record<string, string>;

/** TTL（毫秒）。5 分钟 = 用户平均最多晚 2.5 分钟看到新版本提醒，完全无感。 */
export const FETCH_TTL_MS = 5 * 60 * 1000;

/** 拉取失败的退避序列（毫秒），最后一个值封顶。 */
const BACKOFF_MS = [30_000, 60_000, 120_000, 300_000];

/** GitHub Releases latest 页的资产下载地址前缀（public 仓库匿名可读）。 */
function releaseAssetUrl(asset: string): string {
  return (
    `https://github.com/faronear/dawnWallet/releases/latest/download/${asset}`
  );
}

// ────────────────────────── 模块级缓存状态 ──────────────────────────

/** 最后一次成功拉到的 map（拉取失败时的 stale 兜底；一次都没成功 = null）。 */
let cachedVersions: NewestAppVersions | null = null;
/** 上次成功/失败尝试的时刻与退避档位。 */
let lastFetchAt = 0;
let backoffIndex = 0;
/** 进行中的刷新（并发去重：TTL 过期后的多个请求共用同一次拉取）。 */
let inFlight: Promise<void> | null = null;

/** 测试钩子：重置全部缓存状态（生产代码不调）。 */
export function resetNewestAppVersions(): void {
  cachedVersions = null;
  lastFetchAt = 0;
  backoffIndex = 0;
  inFlight = null;
}

/** 下次允许拉取的最早时刻：成功 = now+TTL；失败 = now+退避值；从未尝试 = 0（立即）。 */
function nextFetchAt(): number {
  if (lastFetchAt === 0) return 0;
  const backoff = BACKOFF_MS[Math.min(backoffIndex, BACKOFF_MS.length - 1)];
  return lastFetchAt + (backoffIndex === 0 ? FETCH_TTL_MS : backoff);
}

/** 单平台拉取：GET 旁车文件 → 校验版本号格式 → 返回 [platform, version] 或 null。 */
async function fetchOne(
  asset: string,
  f: FetchText
): Promise<[string, string] | null> {
  const platform = platformOfAsset(asset);
  if (platform === null) return null;
  try {
    const text = (await f(releaseAssetUrl(asset))).trim();
    if (!VERSION_RE.test(text)) {
      console.warn(`[dawn] ${asset} 内容不是 yymm.ddhh.mm（"${text.slice(0, 32)}"），忽略`);
      return null;
    }
    return [platform, text];
  } catch (e) {
    console.warn(`[dawn] 拉取 ${asset} 失败: ${e instanceof Error ? e.message : e}`);
    return null;
  }
}

/** 取文本的注入点（测试替身用）；生产 = global fetch。 */
type FetchText = (url: string) => Promise<string>;

/** 单次全量刷新：5 个文件并行拉，成功的进 map（某平台失败 = 该平台不出现在 map 里）。 */
async function refresh(f: FetchText): Promise<void> {
  const entries = await Promise.all(APP_VERSION_ASSETS.map((a) => fetchOne(a, f)));
  const got = entries.filter((e): e is [string, string] => e !== null);
  const ok = got.length > 0;
  if (ok) {
    cachedVersions = Object.fromEntries(got);
    backoffIndex = 0;
  } else {
    // 全军覆没才算失败（拉到一部分也是有效更新——某平台 CI 还没跑完是常态）
    backoffIndex = Math.min(backoffIndex + 1, BACKOFF_MS.length - 1);
  }
  lastFetchAt = Date.now();
  if (ok) console.log(`[dawn] newest_app_versions 已更新: ${JSON.stringify(cachedVersions)}`);
  else console.warn(`[dawn] newest_app_versions 全部拉取失败（沿用旧值/暂无值）`);
}

/** 读最新版本号 map（带 TTL 缓存）。**永不抛错、永不阻塞**：
 *  缓存新鲜 → 立即返回；过期 → 先返回 stale，后台异步刷新（in-flight 去重）。 */
export function getNewestAppVersions(f: FetchText | null = null): NewestAppVersions {
  const fetchFn = f ?? defaultFetch;
  if (inFlight === null && Date.now() >= nextFetchAt()) {
    inFlight = refresh(fetchFn)
      .catch(() => {}) // refresh 内部已吞错；这里只为满足 Promise 类型
      .finally(() => {
        inFlight = null;
      });
  }
  return cachedVersions ?? {};
}

const defaultFetch: FetchText = async (url) => {
  const res = await fetch(url, { redirect: "follow", signal: AbortSignal.timeout(10_000) });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.text();
};

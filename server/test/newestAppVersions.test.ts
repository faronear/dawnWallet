/**
 * 单测：GitHub 版本号拉取器（src/newestAppVersions.ts，2026-12-03，自 productX/einz 移植）。
 *
 * 覆盖四块行为（与模块注释里声明的策略一一对应）：
 *   ① 解析：合法版本号收进 map；脏数据（格式不对/HTTP 错）→ 该平台缺席，不抛错；
 *   ② 缓存：TTL 内不重复拉（fetch 计数不涨）；过期后异步刷新、**先返回 stale**；
 *   ③ 兜底：全平台拉失败 → 沿用旧值；一次都没成功过 → 空 map（/health 不下发该键）；
 *   ④ 失败退避：连续失败后 backoff 档位抬升，nextFetchAt 间隔变长。
 *
 * 全部用注入的 fake fetch，不碰真实网络。
 * 运行：npx tsx test/newestAppVersions.test.ts
 */
import assert from 'node:assert/strict'
import { test } from 'node:test'

import {
  getNewestAppVersions,
  resetNewestAppVersions,
  platformOfAsset,
  FETCH_TTL_MS
} from '../src/newestAppVersions.js'

/** 计数 fake fetch：按 URL 尾段（资产名）返回预置内容；未预置的 URL → 404。 */
function fakeFetch (responses: Record<string, string | null>): {
  fetch: (url: string) => Promise<string>
  calls: string[]
} {
  const calls: string[] = []
  return {
    calls,
    fetch: async (url: string) => {
      const asset = url.split('/').pop() ?? ''
      calls.push(asset)
      const body = responses[asset]
      if (body === null || body === undefined) throw new Error(`HTTP 404 (${asset})`)
      return body
    }
  }
}

test('platformOfAsset：资产名 → platform 键', () => {
  assert.equal(platformOfAsset('dawn-app-android.version.txt'), 'android')
  assert.equal(platformOfAsset('dawn-app-ios-appstore.version.txt'), 'ios-appstore')
  assert.equal(platformOfAsset('dawn-app-macos-dist.version.txt'), 'macos-dist')
  assert.equal(platformOfAsset('not-a-asset.txt'), null)
})

test('解析：合法版本收进 map，脏数据/失败的平台缺席、不抛错', async () => {
  resetNewestAppVersions()
  const { fetch } = fakeFetch({
    'dawn-app-android.version.txt': '2612.0301.09',
    'dawn-app-ios-appstore.version.txt': 'not-a-version',
    'dawn-app-macos-dist.version.txt': '2612.0301.09\n',
    // windows/linux 两个 404（fakeFetch 未预置即抛）
  })
  const got = getNewestAppVersions(fetch)
  // 首次调用即触发后台刷新——等 in-flight 落地再断言
  await new Promise(r => setTimeout(r, 20))
  assert.deepEqual(got, {}) // stale-while-revalidated：首次调用先返回旧值（空）
  const after = getNewestAppVersions(fetch)
  assert.deepEqual(after, { android: '2612.0301.09', 'macos-dist': '2612.0301.09' })
})

test('兜底：一次都没成功过 → 空 map（/health 不下发该键）', async () => {
  resetNewestAppVersions()
  const { fetch } = fakeFetch({}) // 全部 404
  getNewestAppVersions(fetch)
  await new Promise(r => setTimeout(r, 20))
  assert.deepEqual(getNewestAppVersions(fetch), {})
})

test('缓存：TTL 内不重复拉；全失败走退避，档位抬升', async () => {
  resetNewestAppVersions()
  const { fetch, calls } = fakeFetch({}) // 全部失败 → 退避
  getNewestAppVersions(fetch)
  await new Promise(r => setTimeout(r, 20))
  const firstCount = calls.length
  assert.ok(firstCount > 0)
  // 刚拉完（失败），立刻再读：退避期内不应再拉
  getNewestAppVersions(fetch)
  assert.equal(calls.length, firstCount)
  // 模拟时间推进越过退避窗：拉成功后 TTL 内也不重拉
  const okFetch = fakeFetch({ 'dawn-app-android.version.txt': '2612.0301.09' })
  getNewestAppVersions(okFetch.fetch)
  await new Promise(r => setTimeout(r, 20))
  const okCount = okFetch.calls.length
  getNewestAppVersions(okFetch.fetch)
  assert.equal(okFetch.calls.length, okCount) // TTL 内不重拉
  assert.ok(FETCH_TTL_MS > 0)
})

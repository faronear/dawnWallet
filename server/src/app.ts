import {
  createServer,
  type IncomingMessage,
  type ServerResponse
} from 'node:http'
import { WebSocketServer } from 'ws'
import { loadConfig } from './config.js'
import { logReq } from './reqLog.js'
import { startConfigWatcher } from './configFile.js'
import { getDb, openDb } from './db.js'
import {
  cleanupExpired,
  ApiError,
  createChallenge,
  verifyChallenge
} from './auth.js'
import { postMessage, recallMessage, syncMessages } from './messages.js'
import { getReceipts, postReceipts, unreadCount } from './receipts.js'
import {
  attachmentMetaByMessage,
  getAttachmentBlob,
  storeAttachment,
  cleanupOrphanAttachments
} from './attachments.js'
import { getAvatar, storeAvatar, MAX_AVATAR_BYTES } from './avatars.js'
import {
  listEntrances,
  retireEntrance,
  revokeEntrance,
  setClientInfo,
  setInstallUid,
  updateEntranceName,
  updateMemberName
} from './entrances.js'
import { getSpace, registerPushToken, unregisterPushToken } from './push.js'
import {
  insertDnsReport,
  summarizeDnsReports,
  validateDnsReportBody
} from './dnsReport.js'
import {
  assertSpacePassphrase,
  deleteKeyEscrow,
  escrowForSpace,
  getKeyEscrow,
  uploadKeyEscrow
} from './escrow.js'
import {
  attachWs,
  broadcastMemberJoined,
  broadcastNewMessage,
  broadcastProfileUpdated,
  notifyRevoked
} from './ws.js'
import { PROTOCOL_VERSION } from './protocolVersion.js'
import { getNewestAppVersions } from './newestAppVersions.js'
import {
  bearerToken,
  isSpaceMember,
  optionalBearerToken,
  requireSession,
  requireSpaceMember
} from './guard.js'
import { MAX_ATTACHMENT_BYTES, readBody, readJsonBody } from './body.js'
import { limitByIp } from './ratelimit.js'
import { MAX_TRANSCRIBE_AUDIO_BYTES, activeAsrEngine, transcribeWav } from './transcriptions.js'
import {
  createJoinToken,
  createSpace,
  joinSpace,
  leaveSpace,
  lookupSpace,
  preflightJoin
} from './spaces.js'
import { logActivity, logSyncActivity, metaOf } from './audit.js'
import {
  consumeNotifyToken,
  deleteNotifyEmail,
  getNotifyEmail,
  setNotifyEmail,
  startNotifier
} from './notifier.js'

const PORT = Number(process.env.PORT ?? 3000)
// 监听地址默认仅回环（fail-closed）：生产一律经 Caddy 反代，3000 不直接对外。
// 开发/测试要真机、安卓模拟器(10.0.2.2)直连时才设 0.0.0.0——注意空值也算没设：
// listen(PORT, '') 会绑到 ::（全网可见），所以这里用 trim()+|| 而不是 ??，绝不把空串放过去。
const HOST = process.env.EINZ_SERVER_HOST?.trim() || "127.0.0.1"
const LOG_REQUESTS = (process.env.LOG_LEVEL ?? 'info') !== 'quiet'
const SERVER_VERSION = '1.0.0'
// 协议版本（PROTOCOL.md §1）：REST 头 X-Protocol-Version / WS 握手 ?pv=。
// 单一来源见 ./protocolVersion.ts（与 ws.ts 共用，别再各写一份）。
openDb() // 先开库（所有路由依赖 db 就绪）
// 后台监听 serverConfig.json：变更时自动重读 → 产品参数（maxSpaces / 上限 /
// 版本闸）**改配置不用重启**（2026-10-10，见 configFile.ts 的 startConfigWatcher）。
// dataStore（DB 路径）除外——它只在 openDb() 时消费，改了要重启。
startConfigWatcher()
// 免认证的 POST /spaces 会一直开着（新空间创建者没有任何凭证可用），所以
// maxSpaces 是"公网开放注册"的唯一总闸：0 = 不限 → 任何人都能无限建空间
// （2026-09-15 评审 H2）。这里只提醒，改配置由老板决定（启动时提醒一次；
// 之后热改配置不再重复提醒）。
if (loadConfig().max_spaces === 0) {
  console.warn('[einz] maxSpaces=0（不限）')
}

/** 邀请链接 base：按请求真实地址（Host + x-forwarded-proto）生成——TUI
 *  --server http://localhost:3000 / app localConfig.json 覆盖服务器地址时，
 *  邀请链接与客户端实际使用的服务器一致（不再硬编码 einz.tic.cc，2026-09-11）。 */
function requestBaseUrl (req: IncomingMessage): string {
  const proto = String(req.headers['x-forwarded-proto'] ?? 'http')
    .split(',')[0]
    .trim()
  const host = req.headers.host ?? `localhost:${PORT}`
  return `${proto}://${host}`
}

const server = createServer(async (req, res) => {
  const start = Date.now()
  // 请求/响应日志（pm2 log 式）：方法、路径、状态码、耗时；响应体不入日志（避免泄露密文）
  res.on('finish', () => {
    if (LOG_REQUESTS) {
      logReq(`${req.method ?? '-'} ${req.url ?? '-'} ${res.statusCode} ${
        Date.now() - start
      }ms`)
    }
  })
  try {
    await route(req, res)
  } catch (err) {
    if (err instanceof ApiError) {
      sendJson(res, err.httpStatus, {
        error: { code: err.code, message: err.message }
      })
    } else {
      console.error('[error]', err)
      sendJson(res, 500, {
        error: { code: 'INTERNAL', message: 'Internal Server Error' }
      })
    }
  }
})

// maxPayload：WS 帧上限（默认 100 MiB 对哑转发器太大——一条超长帧就能吃掉内存，
// 2026-09-15 评审 S8）。消息本身走 REST，WS 只推 message.new 等小帧；1 MiB 足够。
const wss = new WebSocketServer({ noServer: true, maxPayload: 1 * 1024 * 1024 })
attachWs(wss)

server.on('upgrade', (req, socket, head) => {
  const url = new URL(req.url ?? '/', 'http://localhost')
  if (url.pathname !== '/ws') {
    socket.destroy()
    return
  }
  wss.handleUpgrade(req, socket, head, ws => wss.emit('connection', ws, req))
})

/**
 * 路由表（手写）。
 *
 * **鉴权约定（2026-09-15 评审后收口，新增端点务必遵守）**：
 * - 每条处理受保护资源的路径，都必须显式回答"凭什么能访问"——二选一：
 *   ① 在路由里调 `requireSession(token)`（通道级）或
 *      `requireSpaceMember(token, spaceId)`（空间级，见 guard.ts）；
 *   ② 把 token 交给**已内置鉴权**的模块函数（各模块第一件事就是
 *      resolveSession + 通道状态校验，例如 messages/receipts/entrances/escrow/push）。
 * - 免鉴权端点只有这几个，且都是有意为之：`GET /health`、`GET /join/:token`（落地页）、
 *   `POST /spaces`（空间自举，创建者还没有凭证）、`POST /spaces/join{,/preflight}`、
 *   `GET /spaces/lookup`（按地址定位，给未入网者用）、
 *   `GET /avatar/:memberId`（本人自愿上传的展示图）、
 *   `POST /spaces/{id}/key-escrow` 的**口令取包分支**（加入方只有口令）、
 *   `GET /notify/verify`、`GET /notify/unsubscribe`（邮件里点开的链接，浏览器带不来
 *   Bearer；token 是随机不可猜的，能力也仅限翻转自己那一位标记——见
 *   notifier.consumeNotifyToken 的注释）、
 *   `POST/GET /network/dns-report`（DNS 污染上报：污染发生在启动探测阶段，客户端
 *   尚未也无法完成认证；滥用面由 dnsReport 限速桶 + 严格入参校验 + 只追加 30 天表
 *   兜住——见 dnsReport.ts）。
 *   新增免鉴权端点必须在此处登记并说明理由。
 */
async function route (req: IncomingMessage, res: ServerResponse): Promise<void> {
  const url = new URL(
    req.url ?? '/',
    `http://${req.headers.host ?? 'localhost'}`
  )
  const path = url.pathname
  const method = req.method ?? 'GET'

  assertProtocolVersion(req, path)

  // 全站兜底限速（按 IP；真正的刷量防护在反代/云侧，这里只防误用与粗暴刷）
  limitByIp(req, 'global')

  // 健康检查（免鉴权，供外部随时探测服务状态）
  if (method === 'GET' && path === '/health') {
    // 只报告服务健康、协议版本与能力：**不返回消息总量 / 在线连接数 / 成员元数据**
    // （2026-09-15 评审：免鉴权公网端点吐业务量属元数据泄露；Multiverse 下更要避免
    // 跨空间泄漏，空间状态由受保护 API 获取，见 PROTOCOL_MULTIVERSE.md §4.1）
    // 每请求取新配置（startConfigWatcher 热加载后 /health 实时反映文件内容）
    const cfg = loadConfig()
    sendJson(res, 200, {
      status: 'ok',
      protocol_version: cfg.protocol_version,
      version: SERVER_VERSION,
      uptime_sec: Math.floor(process.uptime()),
      capabilities: cfg.capabilities,
      // 服务端转写（方案 D'）是否已配置启用 + 当前引擎：客户端据此显示/隐藏
      // 「服务端转写」选项与入口（未配时不出现该键，老客户端无感）。asr_engine 供
      // 部署后确认引擎切换是否生效（whisper/sensevoice）。纯配置值，非密。
      ...(activeAsrEngine() ? { transcribe: true, asr_engine: activeAsrEngine() } : {}),
      // 附件 blob 大小上限（字节）：客户端据此在**读取/加密之前**预检——拖入超大文件
      // （如 1GB 视频）时即时给一句人话，而不是把内存读满再吃 413（2026-10-08）。
      // 纯静态配置值，非密、无元数据风险（与 capabilities 同级）。
      max_attachment_bytes: MAX_ATTACHMENT_BYTES,
      // 客户端启动时的**冻结闸**（2026-10-04，原"强制升级闸"）：低于 cold_app_version
      // （frozen，不可用）的客户端会在首屏弹不可关闭的升级窗口。只在服务端配了才下发
      // （没配就不出现这个键，老客户端对未知键天然无感）。两个字段都非密、无元数据风险。
      ...(cfg.cold_app_version == null
        ? {}
        : { cold_app_version: cfg.cold_app_version }),
      // **冷却中的版本**（2026-10-10）：低于 hot_app_version（但 ≥ cold_app_version）
      // 的客户端弹**可关闭**的升级提醒。同 cold_app_version：只在配了才下发。
      ...(cfg.hot_app_version == null
        ? {}
        : { hot_app_version: cfg.hot_app_version }),
      // **各平台最新版本号**（2026-12-03）：CI 发版时把 dawn-app-<platform>.version.txt
      // 传到 GitHub Releases，server 惰性拉取（5 分钟 TTL + 失败退避 + stale 兜底，
      // 见 newestAppVersions.ts）后在这里整包下发，客户端将来按自己的 platform 自选。
      // 与 hot/cold 两条手工配置闸**并存不替代**（客户端暂时不消费此键，老客户端无感）。
      // 拉到过才下发（一次都没成功 = 空 map = 不出现该键）；非密、纯版本号。
      ...(Object.keys(getNewestAppVersions()).length > 0
        ? { newest_app_versions: getNewestAppVersions() }
        : {}),
      ...(cfg.app_download_url == null
        ? {}
        : { app_download_url: cfg.app_download_url })
    })
    return
  }
  // 落地页：邀请链接（https://einz.tic.cc/join/<token>）在浏览器打开时显示指引页
  // （无 web 客户端——告诉用户这是 Einz 私密空间邀请、用 App 加入；老板 2026-09-10）
  if (method === 'GET' && path.startsWith('/join/')) {
    const token = path.slice('/join/'.length)
    if (!/^[A-Za-z0-9_-]+$/.test(token)) {
      sendJson(res, 404, { error: { code: 'NOT_FOUND', message: 'not found' } })
      return
    }
    const page = `<!DOCTYPE html>
<html lang="zh">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Einz 私密空间邀请</title>
<style>
  body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#FFF5FA;color:#33415A;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:20px}
  .card{max-width:480px;background:#fff;border:1px solid #E9D5E0;border-radius:16px;padding:32px;box-shadow:0 4px 16px rgba(51,65,90,.08);text-align:center}
  h1{font-size:20px;color:#2271F7;margin:0 0 12px}
  p{font-size:14px;line-height:1.7;margin:8px 0}
  .token{display:inline-block;margin:16px 0 4px;padding:10px 16px;background:#FDD6ED;color:#D6529C;border-radius:10px;font-family:ui-monospace,Menlo,monospace;font-size:13px;word-break:break-all}
  .hint{font-size:12px;color:#8a93a6}
</style>
</head>
<body>
<div class="card">
  <h1>💌 Einz 私密空间邀请</h1>
  <p>这是一份 <strong>Einz</strong>（双人私密加密聊天空间）的加入邀请。</p>
  <p>请使用 Einz App 打开本链接，或在 App 中加入时粘贴下面的通道码：</p>
  <div class="token">${token}</div>
  <p class="hint">通道码 24 小时内有效、仅可使用一次。</p>
</div>
</body>
</html>`
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' })
    res.end(page)
    return
  }

  // Multiverse：多租户空间（空间本身自举：POST /spaces 免认证——新空间创建者
  // 还没有任何凭证；其余 /spaces/* 端点一律要求该空间成员会话，见 guard.ts）
  if (method === 'POST' && path === '/spaces') {
    limitByIp(req, 'spaceCreate')
    const body = await readJsonBody(req)
    const r = await createSpace(
      body?.space_id == null ? undefined : String(body.space_id),
      // creator_name = 创建者（第一人）的显示名；v1 的 display_name 字段已废弃改名。
      // 群聊一期（2026-10-03）：create 不再收 peer_name/peer_gender——partner 加入时自己填名。
      body?.creator_name == null ? undefined : String(body.creator_name),
      body?.creator_gender == null ? undefined : String(body.creator_gender),
      body?.sealed_space_key,
      body?.escrow_passphrase == null
        ? undefined
        : String(body.escrow_passphrase),
      body?.public_key == null ? undefined : String(body.public_key),
      body?.entrance_name == null ? undefined : String(body.entrance_name),
      // 安装级标识（多空间）：同一物理设备各空间一行同名，服务端据此做内部关联
      body?.install_uid == null ? undefined : String(body.install_uid),
      requestBaseUrl(req), // 邀请链接按请求真实 Host 生成
      // 空间模式（2026-10-04）：'duo'（默认）| 'group'——**创建时定死**，之后
      // 任何端点都不会再改它（升格机制已整体取消）
      body?.mode == null ? undefined : String(body.mode)
    )
    sendJson(res, 201, r)
    return
  }
  if (method === 'GET' && path === '/spaces/lookup') {
    limitByIp(req, 'auth')
    const r = lookupSpace(url.searchParams.get('address') ?? undefined)
    sendJson(res, 200, r)
    return
  }
  if (method === 'POST' && path === '/spaces/join/preflight') {
    limitByIp(req, 'auth')
    const body = await readJsonBody(req)
    const r = preflightJoin(String(body?.token ?? ''))
    sendJson(res, 200, r)
    return
  }
  if (method === 'POST' && path === '/spaces/join') {
    limitByIp(req, 'auth')
    const body = await readJsonBody(req)
    const r = joinSpace(
      String(body?.token ?? ''),
      String(body?.public_key ?? ''),
      body?.entrance_name == null ? undefined : String(body.entrance_name),
      body?.slot == null ? undefined : Number(body.slot),
      // 安装级标识（多空间）
      body?.install_uid == null ? undefined : String(body.install_uid),
      // 新身份自填名字/性别（invite 流；attach 流不带——身份早就有名字了）
      body?.member_name == null ? undefined : String(body.member_name),
      body?.member_gender == null ? undefined : String(body.member_gender)
    )
    // 群聊一期（2026-10-03）：join 成功后广播——仅**新身份**入网（自己加通道不算，
    // 否则别人的客户端会收到"来了新人"的假信号）。没有升格帧了：mode 创建时定死
    // （2026-10-04 取消升格）。
    if (r.isNewMember) broadcastMemberJoined(r.spaceId, r.memberId)
    sendJson(res, 200, r)
    return
  }
  if (
    method === 'POST' &&
    path.startsWith('/spaces/') &&
    path.endsWith('/join-tokens')
  ) {
    const spaceId = path.slice('/spaces/'.length, -'/join-tokens'.length)
    const body = await readJsonBody(req)
    // C1 修复：签发通道码 = 空间级操作，必须持该空间成员会话（此前任何人
    // 拿到 spaceId 就能自签通道码、以 slot=0 冒充创建者加通道）
    const sess = requireSpaceMember(optionalBearerToken(req), spaceId)
    // 两种 token（2026-10-04 收敛）：
    //   invite = 开新身份（邀请新人；duo 满 2 人 → 409）
    //   attach = 进已有身份（target 缺省 = 自己；指向**别人** = 帮对方找回身份）
    // 兼容：老字面量 'channel'（2026-10-04 前的名字）等价于 attach——
    // 归一化就落在下面这一行里，不留分支；老 token 行也照此处理
    const purpose = body?.purpose === 'invite' ? 'invite' : 'attach'
    const targetMemberId =
      body?.target_member_id == null ? undefined : String(body.target_member_id)
    // 对**别人的身份**动手 = 与"撤销别人通道"同一档授权：要共享口令。
    // 顺序刻意对齐 revokeEntrance——先做便宜的目标合法性检查（目标必须在本空间），
    // 再验口令，免得"错的目标"也消耗口令尝试预算。
    if (
      purpose === 'attach' &&
      targetMemberId != null &&
      targetMemberId !== sess.member_id
    ) {
      if (!isSpaceMember(spaceId, targetMemberId)) {
        throw new ApiError('INVALID_REQUEST', '目标身份不属于本空间', 400)
      }
      await assertSpacePassphrase(spaceId, body?.passphrase)
    }
    const r = createJoinToken(
      spaceId,
      requestBaseUrl(req),
      purpose,
      sess.member_id,
      targetMemberId
    )
    // 审计：谁给谁发了什么码（**不记口令**；target 与签发者不同 = 定向找回）
    logActivity({
      entranceId: sess.entrance_id,
      spaceId,
      kind: 'join_token.issue',
      detail: {
        purpose,
        target_member_id: targetMemberId ?? sess.member_id
      },
      meta: metaOf(req)
    })
    sendJson(res, 201, r)
    return
  }
  if (
    method === 'POST' &&
    path.startsWith('/spaces/') &&
    path.endsWith('/key-escrow')
  ) {
    const spaceId = path.slice('/spaces/'.length, -'/key-escrow'.length)
    const body = await readJsonBody(req)
    // 口令取包分支免认证（加入方尚无 session），上传分支在 escrowForSpace 内校验成员
    const r = await escrowForSpace(optionalBearerToken(req), spaceId, body)
    sendJson(res, 200, r)
    return
  }
  // 自愿退群（2026-10-19，aimemo/20261019_groupExitDesign.md）：**身份级**离场——本身份
  // 全部通道一并注销、成员行转墓碑（保名让 slot）、旧 join token 作废。仅 group
  // （duo 在 leaveSpace 内 409 兜底）。与 /entrances/retire 的区别：retire 只退役
  // **本机这一条通道**（身份仍在册），leave 是**整个身份退出空间**。
  // 授权：成员会话（requireSpaceMember）——自助语义，session 即所有权，不校验
  // 共享口令（客户端已过"群组名 + 本机 PIN"闸门，同 retireEntrance 档）。
  if (
    method === 'POST' &&
    path.startsWith('/spaces/') &&
    path.endsWith('/leave')
  ) {
    limitByIp(req, 'auth')
    const spaceId = path.slice('/spaces/'.length, -'/leave'.length)
    const token = bearerToken(req)
    const sess = requireSpaceMember(token, spaceId)
    leaveSpace(sess, spaceId)
    // 审计：自愿退群（谁退了哪个空间；墓碑行保留 member_id 供回溯）
    logActivity({
      entranceId: sess.entrance_id,
      spaceId,
      kind: 'member.leave',
      detail: { member_id: sess.member_id },
      meta: metaOf(req)
    })
    sendJson(res, 200, { ok: true })
    return
  }

  // 认证（challenge-response）
  // 签发 session = 通道重新取得访问权（App 冷启动/会话过期重登），审计记一笔
  if (method === 'POST' && path === '/auth/verify') {
    const body = await readJsonBody(req)
    const result = verifyChallenge(
      String(body?.challenge_id ?? ''),
      String(body?.challenge_plaintext ?? '')
    )
    const challengeEntrance = getDb()
      .prepare(
        `SELECT entrance_id, space_id FROM challenges WHERE challenge_id = ?`
      )
      .get(String(body?.challenge_id ?? '')) as
      | { entrance_id: string; space_id: string | null }
      | undefined
    if (challengeEntrance) {
      logActivity({
        entranceId: challengeEntrance.entrance_id,
        spaceId: result.space_id || challengeEntrance.space_id,
        kind: 'auth.login',
        detail: { expires_in: result.expires_in },
        meta: metaOf(req)
      })
    }
    sendJson(res, 200, result)
    return
  }
  if (method === 'POST' && path === '/auth/challenge') {
    limitByIp(req, 'auth')
    const body = await readJsonBody(req)
    const entranceId = String(body?.entrance_id ?? '')
    // space 必填：会话必须绑定空间（v1 收敛后不再有"无 space 会话"这种形态）
    const result = await createChallenge(
      entranceId,
      String(body?.space_id ?? '')
    )
    sendJson(res, 200, result)
    return
  }
  // 消息与同步
  if (method === 'POST' && path === '/messages') {
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const result = postMessage(token, body)
    const envelope = body as { sender_entrance_id?: string; type?: string }
    const stored = {
      ...(body as object),
      server_sequence: result.server_sequence,
      created_at: result.created_at
    }
    broadcastNewMessage(envelope.sender_entrance_id ?? '', stored as never)
    // 审计：消息「发送」证据（通道级；只记元数据，不碰密文）
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'message.post',
      detail: {
        message_id: result.message_id,
        server_sequence: result.server_sequence,
        type: envelope.type ?? null
      },
      meta: metaOf(req)
    })
    sendJson(res, 200, result)
    return
  }
  // 撤回：删除「已发出、对方尚未拉取」的消息（服务端原子校验 delivered 水位）
  if (method === 'POST' && path === '/messages/recall') {
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const messageId = String((body as Record<string, unknown>)?.message_id ?? '')
    const result = recallMessage(token, messageId)
    // 审计：撤回证据（只记元数据，不碰密文）
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'message.recall',
      detail: { message_id: result.message_id, server_sequence: result.server_sequence },
      meta: metaOf(req)
    })
    sendJson(res, 200, result)
    return
  }
  if (method === 'GET' && path === '/sync') {
    const token = bearerToken(req)
    const sess = requireSession(token)
    const after = Number(url.searchParams.get('after') ?? 0)
    const limit = Number(url.searchParams.get('limit') ?? 100)
    const afterRecall = Number(url.searchParams.get('after_recall') ?? 0)
    const result = syncMessages(token, after, limit, afterRecall)
    // 审计：消息「接收」证据（该通道拉到第几条；空闲轮询受节流，见 audit.ts）
    logSyncActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      afterSequence: after,
      lastSequence: result.last_sequence,
      count: result.messages.length,
      hasMore: result.has_more,
      meta: metaOf(req)
    })
    sendJson(res, 200, result)
    return
  }
  // 消息回执（已送达/已读）：单调高水位，按 (space, member) 一行
  if (method === 'POST' && path === '/receipts') {
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const b = (body ?? {}) as Record<string, unknown>
    const result = postReceipts(token, body)
    // 审计：回执上报明细（通道级；receipts 表本身仍是 member 级 HWM，语义不变）
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'receipt',
      detail: {
        reported_delivered: b.delivered_upto_seq ?? null,
        reported_read: b.read_upto_seq ?? null,
        delivered_upto_seq: result.delivered_upto_seq,
        read_upto_seq: result.read_upto_seq
      },
      meta: metaOf(req)
    })
    sendJson(res, 200, result)
    return
  }
  if (method === 'GET' && path === '/receipts') {
    sendJson(res, 200, getReceipts(bearerToken(req)))
    return
  }
  // 未读条数（多空间列表的角标用）：服务端派生——消息 + 我上报的读取水位（receipts）。
  // 不落审计：它是幂等的派生读取，空间数个位数的客户端会常拉（同 /entrances/install-uid 的理由）。
  if (method === 'GET' && path === '/messages/unread') {
    sendJson(res, 200, unreadCount(bearerToken(req)))
    return
  }

  // 服务端转写（方案 D'，20261009_voiceTranscript.zhcn.md §15.2）：客户端本地解密后的
  // 16kHz/16bit/mono wav 原文上送，whisper.cpp 内存里过一遍即丢（不落盘、不进日志），
  // 返回文本。限速最严桶（per-IP 每小时）；未配置 EINZ_WHISPER_BIN/MODEL 时
  // transcribeWav 内部抛 TRANSCRIBE_DISABLED（503），不影响其余功能。
  if (method === 'POST' && path === '/transcriptions') {
    limitByIp(req, 'transcribe')
    const token = bearerToken(req)
    requireSession(token)
    const wav = await readBody(req, MAX_TRANSCRIBE_AUDIO_BYTES)
    const langRaw = req.headers['x-audio-lang']
    const lang = typeof langRaw === 'string' && /^[a-z]{2,3}$/.test(langRaw) ? langRaw : 'zh'
    sendJson(res, 200, await transcribeWav(token, wav, lang))
    return
  }

  // 附件（两条都要求有效会话 + 在册通道：收口在 requireSession，模块内仍各自校验空间归属）
  if (method === 'POST' && path === '/attachments') {
    const token = bearerToken(req)
    requireSession(token)
    // P2 修复：x-attachment-meta 缺失/坏 JSON 应返回 400，而非崩溃成 500（PROTOCOL.md §9）
    const rawMeta = req.headers['x-attachment-meta']
    let meta: unknown
    if (typeof rawMeta !== 'string' || rawMeta.length === 0) {
      throw new ApiError(
        'INVALID_REQUEST',
        'missing x-attachment-meta header',
        400
      )
    }
    try {
      meta = JSON.parse(rawMeta)
    } catch {
      throw new ApiError(
        'INVALID_REQUEST',
        'malformed x-attachment-meta header',
        400
      )
    }
    // H1：附件 blob 上限（默认 64 MiB，EINZ_MAX_ATTACHMENT_BYTES 可覆盖）
    const blob = await readBody(req, MAX_ATTACHMENT_BYTES)
    sendJson(res, 200, storeAttachment(token, meta as never, blob))
    return
  }
  // 按 message_id 查附件元数据（接收端自愈用，2026-10-09）：必须放在下方
  // /attachments/:id 通配之前——否则 "by-message" 会被当成 attachment_id 去取 blob
  if (method === 'GET' && path === '/attachments/by-message') {
    const token = bearerToken(req)
    const qs = new URL(req.url ?? '', 'http://localhost').searchParams.get('message_id') ?? ''
    sendJson(res, 200, attachmentMetaByMessage(token, qs))
    return
  }
  const attMatch = path.match(/^\/attachments\/([^/]+)$/)
  if (method === 'GET' && attMatch) {
    const token = bearerToken(req)
    requireSession(token)
    const blob = getAttachmentBlob(token, attMatch[1])
    res.writeHead(200, { 'Content-Type': 'application/octet-stream' })
    res.end(blob)
    return
  }

  // 头像（per-member）：上传（token 认证，写本人头像文件）/ 获取（公开，404=未设置）
  if (method === 'POST' && path === '/avatar') {
    const token = bearerToken(req)
    const { entrance_id } = requireSession(token)
    // H1：头像上限 2MB（与 storeAvatar 内的校验同一个常量，提前在这里拒绝）
    const blob = await readBody(req, MAX_AVATAR_BYTES)
    const stored = storeAvatar(token, blob)
    // 广播：伴侣（及本人其他通道）在线时立即重拉头像——否则要等重启 App
    // （客户端静态缓存只在进程内失效——老板 2026-09-11）
    broadcastProfileUpdated(entrance_id, {
      entrance_id,
      member_id: stored.member_id
    })
    sendJson(res, 200, stored)
    return
  }
  const avatarMatch = path.match(/^\/avatar\/([^/]+)$/)
  if (method === 'GET' && avatarMatch) {
    const blob = getAvatar(decodeURIComponent(avatarMatch[1]))
    if (blob == null) {
      sendJson(res, 404, {
        error: { code: 'AVATAR_NOT_FOUND', message: 'no avatar set' }
      })
      return
    }
    res.writeHead(200, { 'Content-Type': 'image/png' })
    res.end(blob)
    return
  }

  // 通道（entrance）
  if (method === 'POST' && path === '/entrances/install-uid') {
    // 补登安装级标识（多空间：存量安装进聊天页时幂等上报一次，见 entrances.setInstallUid）。
    // 刻意**不落审计**：它是幂等的元数据补登、不是一次"通道事件"，每个空间每次冷启动都会来
    // 一次，落审计只会把 entrance_activity 冲成噪音。
    const body = await readJsonBody(req)
    sendJson(res, 200, setInstallUid(bearerToken(req), body))
    return
  }
  if (method === 'POST' && path === '/entrances/client') {
    // 上报本通道客户端信息（每启动一次，幂等，见 entrances.setClientInfo）：App 报
    // client+app_version（升级后下次启动自动跟上），TUI 只报 client 类型标记。
    // /entrances 响应带出，「我的设备通道」卡片据此显示各设备跑的客户端/版本。
    // 同 install-uid：刻意**不落审计**（每次冷启动都来，落审计只会冲成噪音）。
    const body = await readJsonBody(req)
    sendJson(res, 200, setClientInfo(bearerToken(req), body))
    return
  }
  if (method === 'POST' && path === '/entrances/name') {
    // 更新本通道名称（已登记通道 TUI 改名后同步后台，显示层用）
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const b = (body ?? {}) as Record<string, unknown>
    sendJson(res, 200, updateEntranceName(token, body))
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'entrance.rename',
      detail: { entrance_name: b.entrance_name ?? null },
      meta: metaOf(req)
    })
    return
  }
  if (method === 'POST' && path === '/members/name') {
    // 更新本人（member）显示名（/rename 命令，显示层用）
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const b = (body ?? {}) as Record<string, unknown>
    sendJson(res, 200, updateMemberName(token, body))
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'member.rename',
      detail: { member_name: b.member_name ?? null },
      meta: metaOf(req)
    })
    return
  }
  if (method === 'GET' && path === '/entrances') {
    sendJson(res, 200, listEntrances(bearerToken(req)))
    return
  }
  // 撤销走 POST + 请求体（口令放 body）：DELETE 带 body 在部分代理/客户端上不可靠，
  // 而"每次撤销都要校验共享口令"是硬要求（2026-09-16）——旧的无口令 DELETE 已移除。
  const entranceRevokeMatch = path.match(/^\/entrances\/([^/]+)\/revoke$/)
  if (method === 'POST' && entranceRevokeMatch) {
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const caller = requireSession(token)
    const result = await revokeEntrance(
      token,
      entranceRevokeMatch[1],
      (body as { passphrase?: unknown } | null)?.passphrase
    )
    // 审计：通道撤销（谁撤的、撤了谁）——**不记口令**
    logActivity({
      entranceId: caller.entrance_id,
      spaceId: caller.space_id,
      kind: 'entrance.revoke',
      detail: { target_entrance_id: entranceRevokeMatch[1] },
      meta: metaOf(req)
    })
    notifyRevoked(entranceRevokeMatch[1])
    // 注：这里原先还会 notifyKeyRotation()（PROTOCOL.md §8.2 key.rotation），提示剩余
    // 通道轮换 Space Key。2026-09-14 决策：产品不做密钥轮换（App/TUI 无入口、分发链路
    // 不成立、ROI 极低），该通知与 `key_rotation_required` 一并撤除，见 docs/SECURITY.md。
    sendJson(res, 200, result)
    return
  }
  // 自助退役（2026-09-21 新加，**无请求体**）：客户端"重置本通道"在清本地数据之前调用它，
  // 把自己从服务端注销，避免留下永远删不掉的幽灵通道（/revoke 禁止自撤，谁也收拾不了）。
  // 与上面 revoke 的关键差异：① 目标恒为自己；② **不校验空间口令**（注销我自己，
  // session 即所有权；客户端那边已经过了"通道名 + 本机 PIN"闸门）；③ 不发 entrance.revoked。
  if (method === 'POST' && path === '/entrances/retire') {
    const token = bearerToken(req)
    const caller = requireSession(token) // 必须在 retireEntrance 之前：删完 session 就查不到身份了
    const result = retireEntrance(token)
    // 审计：自助退役（与被人撤销区分——kind 不同，operators runbook 据此判断是主动还是被动）
    logActivity({
      entranceId: caller.entrance_id,
      spaceId: caller.space_id,
      kind: 'entrance.retire',
      detail: {},
      meta: metaOf(req)
    })
    sendJson(res, 200, result)
    return
  }

  // 推送
  if (method === 'POST' && path === '/push/register') {
    const body = await readJsonBody(req)
    const token = bearerToken(req)
    const sess = requireSession(token)
    const b = (body ?? {}) as Record<string, unknown>
    sendJson(res, 200, registerPushToken(token, body))
    // 审计：Push Token 变更（换机/重装 App 会体现为 token 变化）
    // 只记 platform 与 token 指纹前缀，不落完整 token（避免推送凭证扩散到审计表）
    const rawToken = typeof b.token === 'string' ? b.token : ''
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'push.register',
      detail: {
        platform: b.platform ?? null,
        token_prefix: rawToken.slice(0, 8)
      },
      meta: metaOf(req)
    })
    return
  }
  if (method === 'DELETE' && path === '/push/register') {
    const token = bearerToken(req)
    const sess = requireSession(token)
    sendJson(res, 200, unregisterPushToken(token))
    logActivity({
      entranceId: sess.entrance_id,
      spaceId: sess.space_id,
      kind: 'push.unregister',
      meta: metaOf(req)
    })
    return
  }

  // 密钥托管（口令托管，KEY_ESCROW.md §4）：Server 只存密文包，不解析内容
  if (method === 'POST' && path === '/key-escrow') {
    const body = await readJsonBody(req)
    sendJson(res, 200, uploadKeyEscrow(bearerToken(req), body))
    return
  }
  if (method === 'GET' && path === '/key-escrow') {
    sendJson(res, 200, getKeyEscrow(bearerToken(req)))
    return
  }
  if (method === 'DELETE' && path === '/key-escrow') {
    sendJson(res, 200, deleteKeyEscrow(bearerToken(req)))
    return
  }

  // 邮件通知（2026-10-01）：没进应用商店 → 没有后台推送，给离线的对方发一封摘要信，
  // 借邮件系统自带的推送把他拉回来。节流策略与"为什么不做账本"见 notifier.ts 顶部。
  if (method === 'PUT' && path === '/notify/email') {
    limitByIp(req, 'auth')
    const b = ((await readJsonBody(req)) ?? {}) as Record<string, unknown>
    // lang：提醒邮件的正文语言（zh/en），客户端按自己的界面语言上报——服务端
    // 无从知道收件人读哪种语言。缺/非法值一律按 zh 处理（notifier.mailLang）。
    sendJson(
      res,
      200,
      await setNotifyEmail(bearerToken(req), String(b.email ?? ''), {
        lang: typeof b.lang === 'string' ? b.lang : null,
        // 确认链接按**请求自己的地址**生成（同邀请链接）：连 localhost 就指 localhost，
        // 连正式域名就指正式域名——本地联调不必再手工改邮件里的域名。
        baseUrl: requestBaseUrl(req)
      })
    )
    return
  }
  if (method === 'GET' && path === '/notify/email') {
    sendJson(res, 200, getNotifyEmail(bearerToken(req)))
    return
  }
  if (method === 'DELETE' && path === '/notify/email') {
    sendJson(res, 200, deleteNotifyEmail(bearerToken(req)))
    return
  }
  if (method === 'GET' && path === '/notify/verify') {
    const r = consumeNotifyToken(url.searchParams.get('token') ?? '', 'verify')
    sendHtml(
      res,
      notifyPage(
        r.ok ? '邮箱已确认' : '链接不可用',
        r.ok
          ? '以后你在 Einz 有新消息又长时间没上线时，这个邮箱会收到一封提醒。'
          : '这个确认链接已经用过或者过期了。在 App 里重新填一次邮箱就能收到一封新的。'
      )
    )
    return
  }
  if (method === 'GET' && path === '/notify/unsubscribe') {
    const r = consumeNotifyToken(
      url.searchParams.get('token') ?? '',
      'unsubscribe'
    )
    sendHtml(
      res,
      notifyPage(
        r.ok ? '已停止发送' : '链接不可用',
        r.ok
          ? '不会再有 Einz 的消息提醒寄到这里了。想恢复时在 App 里重新填一次这个邮箱即可。'
          : '链接失效了。在 App 里删掉再重新填一次邮箱，会拿到新的退订链接。'
      )
    )
    return
  }

  // 空间
  if (method === 'GET' && path === '/space') {
    sendJson(res, 200, getSpace(bearerToken(req)))
    return
  }

  // DNS 污染上报（免鉴权，理由见 dnsReport.ts 头注释；限速见 ratelimit dnsReport 桶）
  if (method === 'POST' && path === '/network/dns-report') {
    limitByIp(req, 'dnsReport')
    const body = validateDnsReportBody(await readJsonBody(req))
    insertDnsReport(body.domain, body.dohIp, req)
    sendJson(res, 200, { ok: true })
    return
  }
  if (method === 'GET' && path === '/network/dns-report') {
    // 聚合只读（按天/域名计数，不含 IP）；谁都能看，但没什么可看的敏感面
    sendJson(res, 200, { reports: summarizeDnsReports() })
    return
  }

  sendJson(res, 404, { error: { code: 'NOT_FOUND', message: 'not found' } })
}

/**
 * 协议版本硬校验（PROTOCOL.md §1：所有请求携带 `X-Protocol-Version`，不匹配 →
 * 400 PROTOCOL_VERSION_MISMATCH）。2026-09-15 评审 S7：文档承诺了但服务端从没实现，
 * 客户端也从不设这个头——现在双侧都补上。
 *
 * 豁免（有意为之）：
 * - `GET /health`：外部监控/```curl``` 健康检查，不该被协议版本卡住；
 * - `GET /join/:token`：在浏览器里打开的邀请落地页，浏览器无法自定义请求头；
 * - `GET /notify/verify`、`GET /notify/unsubscribe`：同样是邮件里点开的浏览器链接
 *   （token 在 query 里，能力仅限翻转自己那一位标记）。
 */
function assertProtocolVersion (req: IncomingMessage, path: string): void {
  if (
    path === '/health' ||
    path.startsWith('/join/') ||
    path === '/notify/verify' ||
    path === '/notify/unsubscribe'
  ) {
    return
  }
  const raw = req.headers['x-protocol-version']
  const version = Array.isArray(raw) ? raw[0] : raw
  if (version !== String(PROTOCOL_VERSION)) {
    throw new ApiError(
      'PROTOCOL_VERSION_MISMATCH',
      `unsupported protocol version: ${
        version ?? '(missing)'
      }（需 X-Protocol-Version: ${PROTOCOL_VERSION}）`,
      400
    )
  }
}

function sendJson (res: ServerResponse, status: number, data: unknown): void {
  res.writeHead(status, { 'Content-Type': 'application/json' })
  res.end(JSON.stringify(data))
}

function sendHtml (res: ServerResponse, html: string): void {
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' })
  res.end(html)
}

/** 邮件里点开的落地页（验证 / 退订）：与邀请页同一套卡片样式。
 *  刻意**不回显任何链接参数**——token 出现在 URL 里，没必要再让它出现在页面里。 */
function notifyPage (title: string, message: string): string {
  return `<!DOCTYPE html>
<html lang="zh">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<style>
  body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#FFF5FA;color:#33415A;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:20px}
  .card{max-width:480px;background:#fff;border:1px solid #E9D5E0;border-radius:16px;padding:32px;box-shadow:0 4px 16px rgba(51,65,90,.08);text-align:center}
  h1{font-size:20px;color:#2271F7;margin:0 0 12px}
  p{font-size:14px;line-height:1.7;margin:8px 0}
</style>
</head>
<body>
<div class="card">
  <h1>${title}</h1>
  <p>${message}</p>
</div>
</body>
</html>`
}

// 定期清理过期 challenge/session 与孤儿附件（两阶段上传失败残留的 blob）
setInterval(() => {
  cleanupExpired()
  cleanupOrphanAttachments()
}, 60 * 60 * 1000).unref()

// 邮件通知的定时 tick（自身按 SMTP 配置决定是否真的跑，见 notifier.startNotifier）
startNotifier()

// 只绑回环：公网访问一律经 Caddy 反代（einz.yuanjinx.com 等），3000 不直接对外
server.listen(PORT, HOST, () => {
  console.log(`[einz] server listening on ${HOST}:${PORT}`)
})

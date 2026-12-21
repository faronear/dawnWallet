import 'dart:async';

import 'package:flutter/material.dart';

import 'clickable.dart';

OverlayEntry? _currentEntry;
Timer? _dismissTimer;

/// 通知条正文样式（深底浅字，老板 2026-10-05 定）。[ellipsizeToNoticeLine] 的实测
/// 截断与 [_TopNoticeBanner] 共用这一份——"量得的宽度"必须等于"画出来的宽度"。
const TextStyle kNoticeTextStyle = TextStyle(
  // 纯白（原浅粉白 #FFF5FA 是 einz 配色遗留，2026-12-06 统一为中性白）
  color: Colors.white,
  fontSize: 13,
  fontWeight: FontWeight.w500,
  height: 1.3,
);

/// 通知条里正文可排版的宽度：屏宽扣掉各层水平占位——外层 Padding 12×2、
/// 内层 Padding 12+14、喇叭图标 16 + 间距 8。
///
/// 与 [_TopNoticeBanner] 的布局一一对应，改那里的数值要同步改这里。
double noticeTextMaxWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width - 12 * 2 - (12 + 14) - (16 + 8);

/// 把文案收进通知条的**一行**：超宽按**实测排版**截断、补省略号（老板 2026-10-21：
/// 拷贝文字消息的通知要显示被拷的内容，"Copied: xxx" 超一行就截断成省略号）。
///
/// 为什么用 TextPainter 实测而不是数字数：中英文宽度差一倍多，桌面窗口又能拖到
/// 很宽——固定字数在窄屏会换行、在宽屏又截得莫名其妙。这里二分找出最长能排进
/// 一行的前缀，layout 的样式与宽度和 [_TopNoticeBanner] 完全一致，结果即所见。
/// 含换行的文案同理：排不下的第一处换行处即截断（"第一行…"）。
String ellipsizeToNoticeLine(BuildContext context, String text) {
  if (text.isEmpty) return text;
  final maxWidth = noticeTextMaxWidth(context);
  final style = (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
      .merge(kNoticeTextStyle);
  final painter = TextPainter(
    maxLines: 1,
    textDirection: Directionality.of(context),
  );
  bool fits(String candidate) {
    painter.text = TextSpan(text: candidate, style: style);
    painter.layout(maxWidth: maxWidth);
    return !painter.didExceedMaxLines;
  }

  try {
    if (fits(text)) return text;
    var low = 0;
    var high = text.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (fits(text.substring(0, mid))) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    var kept = text.substring(0, low);
    // 补上省略号可能又把这一行顶爆，继续收
    while (kept.isNotEmpty && !fits('$kept…')) {
      kept = kept.substring(0, kept.length - 1);
    }
    return '$kept…';
  } finally {
    painter.dispose();
  }
}

/// 顶部通知（替代底部 SnackBar——不遮挡输入框等底部功能按钮）。
///
/// 用法：`showTopNotice(context, '文案')`。如需在 async 间隙 / 路由 pop 之后
/// 显示，先在 await 前同步捕获根 Overlay：
/// `final overlay = Overlay.of(context, rootOverlay: true);` 再调
/// `showTopNoticeOn(overlay, '文案')`（避免 use_build_context_synchronously）。
void showTopNotice(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
  double extraTop = 0,
  bool failed = false,
  bool warning = false,
  bool straddleTopBar = true,
}) {
  showTopNoticeOn(
    Overlay.of(context, rootOverlay: true),
    message,
    duration: duration,
    extraTop: extraTop,
    failed: failed,
    warning: warning,
    straddleTopBar: straddleTopBar,
  );
}

/// 向指定（根）Overlay 显示顶部通知；重复调用替换当前显示中的通知。
void showTopNoticeOn(
  OverlayState overlay,
  String message, {
  Duration duration = const Duration(seconds: 4),
  double extraTop = 0,
  bool failed = false,
  bool warning = false,
  bool straddleTopBar = true,
}) {
  _dismissTimer?.cancel();
  _currentEntry?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    // ⚠️ 这层 `DefaultTextStyle` 是**修 bug 用的，别删**（2026-10-05 定位到根因）：
    //
    // 通知是插进**根 Overlay** 的，`OverlayEntry` 不是任何路由 `Material` 的后代 →
    // 里面的文字拿不到 `Material` 提供的 `bodyMedium`，只能继承 `MaterialApp`
    // **故意**设的兜底样式 `_errorTextStyle`（flutter/lib/src/material/app.dart:45）：
    //      红字 / 48px / w900 / **黄色双下划线** / fontFamily 'monospace'
    // 通知自己的 `TextStyle` 只覆盖 color/fontSize/fontWeight/height，于是
    // **decoration 与 fontFamily 会漏过来**（实测确认：underline + 黄 + double +
    // monospace）→ 每行文字下方一道黄线（"两条" = 文字有两行）。
    // 这就是"换底色 / 加透明 / 改描边全治不好"的原因：黄线不是我们画的，是**继承**来的；
    // 2026-09-08 与 2026-09-10 那两次"换色解决"只是错觉。
    // Flutter 官方注释给的办法正是"放进 `Material`，或另设 `DefaultTextStyle`"
    // （同上文件 39~44 行）——这里取后者，放在**所有通知的唯一入口**，一处管全部。
    builder: (overlayContext) => DefaultTextStyle(
      style: Theme.of(overlayContext).textTheme.bodyMedium ?? const TextStyle(),
      child: _TopNoticeBanner(
        message: message,
        duration: duration,
        extraTop: extraTop,
        failed: failed,
        warning: warning,
        straddleTopBar: straddleTopBar,
        onDismissed: () {
          if (entry.mounted) entry.remove();
          if (_currentEntry == entry) _currentEntry = null;
        },
      ),
    ),
  );
  _currentEntry = entry;
  overlay.insert(entry);
}

/// 顶部通知条：贴顶下滑入场 + 停留后上滑退场；点击可提前关闭。
class _TopNoticeBanner extends StatefulWidget {
  const _TopNoticeBanner({
    required this.message,
    required this.duration,
    required this.onDismissed,
    this.extraTop = 0,
    this.failed = false,
    this.warning = false,
    this.straddleTopBar = true,
  });

  final String message;
  final Duration duration;
  final VoidCallback onDismissed;

  /// 失败通知：整条背景换深红、图标换警示，文字仍白（深红底白字最清晰）。
  final bool failed;

  /// 警示通知（如确认追踪超时，结果未知）：整条背景换橙色，图标换警示。
  /// 与 failed 互斥（调用方保证），同时为 true 时以 failed 优先。
  final bool warning;

  /// 额外下移量（常规通知为 0；从锚点再往下推的保留口子）。
  final double extraTop;

  /// 顶部两栏合并后：通知条不再整条落在顶栏下方盖住弹层关闭钮 / 资产列表，
  /// 而是以锚点为中心骑在「顶栏底边 ↔ 弹层上沿 / 资产列表顶」的交界线上，两边各压一部分。
  /// 默认开启；全项目通知统一走此口径。
  final bool straddleTopBar;

  @override
  State<_TopNoticeBanner> createState() => _TopNoticeBannerState();
}

class _TopNoticeBannerState extends State<_TopNoticeBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _slide = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _dismissTimer = Timer(widget.duration, _dismiss);
  }

  void _dismiss() {
    if (!mounted) return;
    _controller.reverse().whenComplete(widget.onDismissed);
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 三态配色（文字始终白，kNoticeTextStyle 不改）：失败深红 / 警示深橙 / 常规深蓝灰。
    final bgColor = widget.failed
        ? const Color(0xFFB3261E) // 失败：Material error 深红
        : widget.warning
        ? const Color(0xFFB45309) // 警示：深橙（结果未知，需关注）
        : const Color(0xFF33415A); // 常规深蓝灰
    return Positioned(
      // 完全覆盖对话顶部「双方在线状态条」（老板要求 2026-09-10）：top 与状态条
      // 同高开始（padding.top + kToolbarHeight + 4 = 状态条 margin top）——此前
      // top +8 再叠加内层 Padding top 8，背景从状态条中部开始、只遮下半部分。
      // 不用 SafeArea（top 已显式避开状态栏，避免重复内边距）。
      top:
          MediaQuery.paddingOf(context).top +
          kToolbarHeight +
          4 +
          widget.extraTop,
      left: 0,
      right: 0,
      // 资产页：按自身高度上移半条，把锚点从「顶边」变成「中心」——骑在顶栏底边
      // 与弹层上沿/资产列表顶的交界线上。FractionalTranslation 按自身尺寸位移，
      // 一行/多行都精确居中；对话页 translation 为 0，行为不变。
      child: FractionalTranslation(
        translation: widget.straddleTopBar
            ? const Offset(0, -0.5)
            : Offset.zero,
        child: Clickable(
          onTap: _dismiss,
          // 深蓝灰底：黑色遮罩看不见，反馈换成白色系（老板 2026-10-10 统一交互反馈）
          overlayColor: Colors.white,
          borderRadius: BorderRadius.circular(24),
          child: FadeTransition(
            opacity: _slide,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -1),
                end: Offset.zero,
              ).animate(_slide),
              child: Padding(
                // top 0：背景贴 Positioned top，与状态条同高开始往下绘制
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    // **深底浅字**（老板 2026-10-05 定）：通知是"临时抢注意力"的东西，
                    // 浅粉白那版和状态条一个风格、落在它下方时抓不住眼睛。
                    // ⚠️ 2026-09-08 / 09-10 曾把"文字下面的黄色横线"误判成配色问题，反复在
                    // 浅底/深底之间来回改——**那是错的**。黄线真因是根 Overlay 里的文字
                    // 继承了 `MaterialApp` 的兜底样式 `_errorTextStyle`（黄色双下划线 +
                    // monospace），与底色无关；已在 `showTopNoticeOn` 一处修掉
                    // （见那里的注释与 `test/notice_style_test.dart`）。**配色现在可以自由选。**
                    color: bgColor, // 常规深蓝灰 / 失败深红
                    // 与对话页「状态胶囊」同一个圆角（chat_page 的 circular(24)）——
                    // 两边数值要一起改。注意：24 比通知自身高度的一半还大，会被 Flutter
                    // 钳到"半高"，所以两者画出来都是**完整的胶囊弧**（视觉一致，老板 2026-10-05）。
                    borderRadius: BorderRadius.circular(24),
                    // 深底不需要描边（浅粉描边是浅底版的）
                    boxShadow: [
                      BoxShadow(
                        color: bgColor.withValues(alpha: 0.2), // 深底压在浅背景上要"浮起来"
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Padding(
                    // 做薄（老板 2026-10-05）：通知现在落在消息列表上方，越薄遮挡越少。
                    // 左边 12（略小于右 14）：行首是图标，图标自身有留白，视觉上才居中。
                    padding: const EdgeInsets.fromLTRB(12, 6, 14, 6),
                    child: Row(
                      children: [
                        // 通知图标（老板 2026-10-05 定）：小喇叭——"这是在播报一件事"。
                        // 换掉了原来的白底品牌 Logo 徽章（那个白方块在深底上是全条最亮的
                        // 东西、比文字还抢眼）。
                        // 图标色：DAWN 琥珀金 #FFB930（品牌渐变金色端，深底上明亮醒目；
                        // 原 einz 品牌粉 #D6529C 已随 2026-12-06 配色统一弃用）。
                        Icon(
                          widget.failed
                              ? Icons.error_outline
                              : widget.warning
                              ? Icons.warning_amber_rounded
                              : Icons.campaign,
                          size: 16,
                          color: widget.failed || widget.warning
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFFFFB930),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.message,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            // 浅字（深底上可读；不加粗、无任何装饰）
                            style: kNoticeTextStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

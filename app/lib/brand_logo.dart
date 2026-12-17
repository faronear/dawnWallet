import 'package:flutter/material.dart';

/// 品牌 Logo（assets/logo.png · DAWN v8「星系黎明」指纹漩涡 + 三金币，透明底）。
///
/// [size] 正方形展示尺寸，[radius] 圆角；默认值适合顶栏小尺寸展示。
/// [background] 可选底色：logo 本体为透明底，放在金色/浅底上青蓝弧线看不清时，
/// 传深蓝底（与图标同源）衬出漩涡。默认 null＝透明，不额外铺底。
/// 按展示尺寸降采样解码（cacheWidth），避免顶栏小图也解码 1024 大图。
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.size = 28,
    this.radius = 7,
    this.background,
  });

  /// 深蓝底（与 app 图标同源）：透明 logo 放在金色/浅底上时用它衬出青蓝漩涡。
  static const Color navyBackground = Color(0xFF0F224C);

  final double size;
  final double radius;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: background ?? Colors.transparent,
        child: Image.asset(
          'assets/logo.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          cacheWidth: (size * dpr).round(),
        ),
      ),
    );
  }
}

/// 旋转中的品牌 Logo：星系黎明漩涡持续旋转（启动屏「LOGO + 加载图标」二合一）。
///
/// 用 [RotationTransition] 让 assets/spinnerLogo.png（DAWN v8 指纹漩涡 + 三枚
/// 金币，透明底、带光晕）绕自身中心无限顺时针旋转。漩涡左右不对称、三币错位，
/// 旋转动画清晰可见，兼具品牌展示与加载指示两种功能。
class SpinningBrandLogo extends StatefulWidget {
  const SpinningBrandLogo({
    super.key,
    this.size = 96,
    this.duration = const Duration(seconds: 3),
  });

  final double size;

  /// 旋转一圈的时长（越小转得越快）。
  final Duration duration;

  @override
  State<SpinningBrandLogo> createState() => _SpinningBrandLogoState();
}

class _SpinningBrandLogoState extends State<SpinningBrandLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..repeat(); // 顺时针无限旋转

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return RotationTransition(
      turns: _controller,
      child: Image.asset(
        'assets/spinnerLogo.png',
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        cacheWidth: (widget.size * dpr).round(),
      ),
    );
  }
}

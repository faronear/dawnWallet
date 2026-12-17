import 'package:flutter/material.dart';

import '../brand_logo.dart';
import 'menu_metrics.dart';

/// 主菜单共用的文字样式与行组件（einz ebf0a772 同步）。
///
/// 以前字号落到平台默认（macOS 偏大），右侧值也没有限宽/省略号——样式与
/// 行为只在这里定义一次。

/// 行内左侧标签：备注级淡字，不抢戏。
TextStyle menuLabelStyle(BuildContext context) => TextStyle(
      fontSize: 13,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

/// 行内右侧「当前值」：深色稍大，才是用户要看的东西。
TextStyle menuValueStyle(BuildContext context) => TextStyle(
      fontSize: 14,
      color: Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w500,
    );

/// 右侧当前值：超过 [kMenuValueMaxWidth] 省略号、右对齐（长名字不撑破菜单）。
Widget menuValue(String value, TextStyle style) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: kMenuValueMaxWidth),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.end,
        style: style,
      ),
    );

/// 「界面语言」行：左侧标签 + 右侧当前语言。
class MenuLocaleRow extends StatelessWidget {
  const MenuLocaleRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(label, style: menuLabelStyle(context)),
          const Spacer(),
          menuValue(value, menuValueStyle(context)),
        ],
      );
}

/// 「关于」行：右侧品牌 logo（18，与退出图标同大小，einz 同款）。
class MenuAboutRow extends StatelessWidget {
  const MenuAboutRow({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => _MenuActionRow(
        label: label,
        trailing: const BrandLogo(
          size: 18,
          background: BrandLogo.navyBackground,
        ),
      );
}

/// 「退出本应用」行：右侧退出图标（einz 同款）。
class MenuExitRow extends StatelessWidget {
  const MenuExitRow({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => _MenuActionRow(
        label: label,
        trailing: Icon(Icons.logout, size: 18, color: menuLabelStyle(context).color),
      );
}

class _MenuActionRow extends StatelessWidget {
  const _MenuActionRow({
    required this.label,
    required this.trailing,
  });

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(label, style: menuLabelStyle(context)),
          const Spacer(),
          trailing,
        ],
      );
}

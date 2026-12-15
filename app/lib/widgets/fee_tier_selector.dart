import 'package:flutter/material.dart';

import '../wallet/fee_tier.dart';

/// 手续费档位选择器（2026-12-13）：三档分段按钮，每档下面可以带一行量化提示
/// （"12 sat/vB"、"≈0.02 TON"）。
///
/// 通用组件：EVM/TON 接档位时直接复用这张选择器——文案由调用方传
/// [FeeTierOption.label]（本地化后的名字），组件自己不碰 i18n。
///
/// 注意：BTC 已不用它（2026-12-15 费率轴把三档固定档与自定义合成一条轴，
/// 见 coin_sheet 的 _buildFeeTierSelector），当前 lib 内没有引用、只剩单测
/// 覆盖；保留是给 EVM/TON 将来接档位用。
class FeeTierSelector extends StatelessWidget {
  const FeeTierSelector({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final List<FeeTierOption> options;
  final FeeTier selected;
  final ValueChanged<FeeTier> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SegmentedButton<FeeTier>(
      style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
      showSelectedIcon: false,
      segments: [
        for (final option in options)
          ButtonSegment<FeeTier>(
            value: option.tier,
            enabled: enabled,
            label: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(option.label, style: const TextStyle(fontSize: 13)),
                if (option.detail != null)
                  Text(
                    option.detail!,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
      ],
      selected: {selected},
      onSelectionChanged:
          enabled ? (selection) => onChanged(selection.first) : null,
    );
  }
}

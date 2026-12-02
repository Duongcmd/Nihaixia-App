import 'package:flutter/material.dart';

import '../data/settings_repository.dart';
import '../i18n/i18n.dart';

/// 繁简显示切换按钮（阅读页 / 药材详情 / 方剂详情共用）。
class TraditionalToggleButton extends StatelessWidget {
  const TraditionalToggleButton({super.key, this.onChanged});

  /// 开关翻转后触发（页面在此重载内容 + setState）。
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final on = SettingsRepository.instance.traditionalDisplayEnabled;
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      icon: Text(
        '繁',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: on ? cs.primary : cs.onSurfaceVariant,
        ),
      ),
      tooltip: tr(on ? '关闭繁体显示' : '繁体显示'),
      onPressed: () async {
        await SettingsRepository.instance.setTraditionalDisplayEnabled(!on);
        onChanged?.call();
      },
    );
  }
}

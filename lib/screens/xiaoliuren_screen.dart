import 'package:flutter/material.dart';
import 'package:sxwnl_spa_dart/sxwnl_spa_dart.dart' show LunarDate, AstroDateTime;

import '../data/xiaoliuren_data.dart';
import '../i18n/i18n.dart';
import '../widgets/translate_controls.dart';

/// 时辰索引（0=子 … 11=亥）→ 时辰数（子=1 … 亥=12）。
int _hourNumberOfIndex(int i) => i + 1;

int _shiChenIndexOfHour(int hour) => ((hour.clamp(0, 23) + 1) ~/ 2) % 12;

const _kShiChenNames = ['子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥'];

/// 小六壬（六壬时课）—— 时间起课，月/日/时三宫顺数。
///
/// 属民俗文化参考，非吉凶指令。术内对「月初一落宫」本有口径分歧，
/// 页面双口径并列由使用者自选。
class XiaoliurenScreen extends StatefulWidget {
  const XiaoliurenScreen({super.key});

  @override
  State<XiaoliurenScreen> createState() => _XiaoliurenScreenState();
}

class _XiaoliurenScreenState extends State<XiaoliurenScreen> {
  DateTime _date = DateTime.now();
  int _shiChen = _shiChenIndexOfHour(DateTime.now().hour);
  XiaoliurenRule _rule = XiaoliurenRule.common;
  XiaoliurenChart? _chart;
  late final FieldTranslator _ft = FieldTranslator(() {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _compute();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1920),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _date = picked);
      _compute();
    }
  }

  /// 农历取当日正午，与八字/称骨口径一致（避免子时跨日争议）。
  void _compute() {
    final lunar = LunarDate.fromSolar(
        AstroDateTime(_date.year, _date.month, _date.day, 12, 0, 0));
    final c = computeXiaoliuren(
      lunarMonth: lunar.month,
      lunarDay: lunar.day,
      hourNumber: _hourNumberOfIndex(_shiChen),
      rule: _rule,
    );
    setState(() {
      _chart = c;
    });
    _runTranslate();
  }

  void _runTranslate() {
    final c = _chart;
    if (c == null) return;
    _ft.run([
      xiaoliurenVerse(c.hour.palace, _rule),
      xiaoliurenVerse(c.month.palace, _rule),
      xiaoliurenVerse(c.day.palace, _rule),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = _chart;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('小六壬')),
        actions: [
          TranslateModeButton(onChanged: (_) => _runTranslate()),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _disclaimer(cs),
          const SizedBox(height: 12),
          FieldTranslationBanner(translator: _ft, onRetry: _runTranslate),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_today, size: 18),
                        label: Text(
                          '${_date.year}-${_date.month.toString().padLeft(2, '0')}'
                          '-${_date.day.toString().padLeft(2, '0')}',
                        ),
                      ),
                      DropdownButton<int>(
                        value: _shiChen,
                        items: List.generate(
                          12,
                          (i) => DropdownMenuItem(
                            value: i,
                            child: Text('${termShort(_kShiChenNames[i])} (${tr('时')})'),
                          ),
                        ),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _shiChen = v);
                          _compute();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<XiaoliurenRule>(
                    segments: [
                      ButtonSegment(
                        value: XiaoliurenRule.common,
                        label: Text(tr('通行掌诀')),
                      ),
                      ButtonSegment(
                        value: XiaoliurenRule.duoneng,
                        label: Text(tr('《多能鄙事》')),
                      ),
                    ],
                    selected: {_rule},
                    onSelectionChanged: (s) {
                      setState(() => _rule = s.first);
                      _compute();
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${tr('口径')}：${trTokens(_rule.source)}',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (c != null) ...[
            const SizedBox(height: 12),
            _hitCard(
              cs,
              hit: c.hour,
              fieldKey: 'hour',
              role: tr('正时（主断）'),
              highlight: true,
              lunar: '${tr('农历')} ${c.lunarMonth}/${c.lunarDay} '
                  '${termShort(_kShiChenNames[c.hourNumber - 1])}',
            ),
            const SizedBox(height: 12),
            _hitCard(cs, hit: c.month, fieldKey: 'month', role: tr('月宫'), highlight: false),
            const SizedBox(height: 12),
            _hitCard(cs, hit: c.day, fieldKey: 'day', role: tr('日宫'), highlight: false),
            const SizedBox(height: 12),
            _palaceStrip(cs, c),
            const SizedBox(height: 12),
            _trace(cs, c),
          ],
        ],
      ),
    );
  }

  Widget _disclaimer(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: cs.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('小六壬时间课。作者与成书年代无可靠版本学证据，仅取可复核的顺数规则。'
                  '属民俗文化参考，非吉凶指令。'),
              style: TextStyle(fontSize: 12, color: cs.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hitCard(
    ColorScheme cs, {
    required XiaoliurenHit hit,
    required String fieldKey,
    required String role,
    required bool highlight,
    String? lunar,
  }) {
    final verse = _ft.show(xiaoliurenVerse(hit.palace, _rule));
    return Card(
      elevation: highlight ? 3 : 1,
      color: highlight ? cs.primaryContainer.withValues(alpha: 0.35) : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        role,
                        style: TextStyle(
                            fontSize: 11,
                            color: highlight ? cs.primary : cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            term(hit.palace.name),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: highlight ? cs.primary : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              trf('{0}主事', [termShort(hit.palace.deity)]),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (lunar != null)
                  Text(lunar,
                      style:
                          TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 10),
            SelectableText(verse, style: const TextStyle(fontSize: 14, height: 1.6)),
          ],
        ),
      ),
    );
  }

  Widget _palaceStrip(ColorScheme cs, XiaoliurenChart c) {
    final marked = {c.month.index, c.day.index, c.hour.index};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('六宫顺序'), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: List.generate(6, (i) {
            final p = kXiaoliurenPalaceOrder[i];
            final on = marked.contains(i);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: on ? cs.primaryContainer : cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                termShort(p.name),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.bold : FontWeight.normal,
                  color: on ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _trace(ColorScheme cs, XiaoliurenChart c) {
    String row(String label, int steps, XiaoliurenHit hit) =>
        '$label：${trf('顺数 {0} 步 → 第 {1} 宫 {2}', [steps, hit.index + 1, termShort(hit.palace.name)])}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('推算过程'),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(
            '${row(tr('月宫'), c.lunarMonth - 1, c.month)}\n'
            '${row(tr('日宫'), c.lunarMonth + c.lunarDay - 2 + c.rule.dayStartOffset, c.day)}\n'
            '${row(tr('时宫'), c.lunarMonth + c.lunarDay + c.hourNumber - 3 + c.rule.dayStartOffset, c.hour)}',
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
        ],
      ),
    );
  }
}

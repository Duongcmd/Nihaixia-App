import 'package:flutter/material.dart';
import '../widgets/state_view.dart';
import '../widgets/translate_controls.dart';
import '../i18n/i18n.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../data/ziwei_case_data.dart';
import '../utils/reading_progress_mixin.dart';

/// 倪师《天纪》紫微斗数原文阅读页（Markdown 渲染）。
/// 内容为倪师口述讲解，作为排盘结果补充，属民俗文化参考。
class ZiweiDocScreen extends StatefulWidget {
  final ZiweiCaseEntry entry;

  const ZiweiDocScreen({super.key, required this.entry});

  @override
  State<ZiweiDocScreen> createState() => _ZiweiDocScreenState();
}

class _ZiweiDocScreenState extends State<ZiweiDocScreen>
    with ReadingProgressMixin<ZiweiDocScreen> {
  late Future<String> _future;

  @override
  String get readingProgressKey => widget.entry.asset;

  @override
  void initState() {
    super.initState();
    _future = _load();
    _future.then((_) => restoreReadingProgress());
  }

  Future<String> _load() async {
    try {
      return await rootBundle.loadString(widget.entry.asset);
    } catch (e) {
      return '（原文加载失败：$e）';
    }
  }

  MarkdownStyleSheet _styleSheet(BuildContext context, ColorScheme cs) {
    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: const TextStyle(fontSize: 14, height: 1.7),
      h4: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: cs.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mode = currentDetailMode;
    return Scaffold(
      appBar: AppBar(
        title: Text(term(widget.entry.title)),
        actions: [
          TranslateModeButton(onChanged: (_) => setState(() {})),
        ],
      ),
      body: FutureBuilder<String>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: StateView.loading());
          }
          final text = snapshot.data ?? '';
          return Column(
            children: [
              Expanded(
                child: mode == DetailViewMode.original
                    ? Markdown(
                        data: text,
                        controller: readingScroll,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        selectable: true,
                        styleSheet: _styleSheet(context, cs),
                      )
                    : TranslatedMarkdownView(
                        source: text,
                        mode: mode,
                        markdownBuilder: (ctx, d) => MarkdownBody(
                          data: d,
                          selectable: true,
                          styleSheet: _styleSheet(ctx, cs),
                        ),
                      ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Text(
                    tr('倪师《天纪·天机道》原文 · 民俗文化参考 · 非医疗建议'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10, color: cs.outline),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

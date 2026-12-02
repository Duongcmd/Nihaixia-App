import 'dart:async';

import 'package:flutter/material.dart';

import '../data/settings_repository.dart';
import '../screens/settings_screen.dart';
import '../services/translation_service.dart';

/// Chế độ xem nội dung chi tiết.
enum DetailViewMode { original, vi, bilingual }

DetailViewMode get currentDetailMode {
  switch (SettingsRepository.instance.detailTranslateMode) {
    case 'vi':
      return DetailViewMode.vi;
    case 'bilingual':
      return DetailViewMode.bilingual;
    default:
      return DetailViewMode.original;
  }
}

/// Nút 🌐 trên AppBar: chọn Gốc / Bản dịch / Song song.
/// Chế độ được nhớ toàn cục → trang chi tiết sau tự mở theo chế độ đã chọn.
class TranslateModeButton extends StatelessWidget {
  const TranslateModeButton({super.key, required this.onChanged});

  final ValueChanged<DetailViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final mode = currentDetailMode;
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<DetailViewMode>(
      tooltip: 'Dịch nội dung',
      icon: Icon(Icons.g_translate,
          color: mode == DetailViewMode.original ? null : cs.primary),
      initialValue: mode,
      onSelected: (m) async {
        if (m != DetailViewMode.original && !TranslationService.isConfigured) {
          await showTranslationSetupDialog(context);
          if (!TranslationService.isConfigured) return;
        }
        await SettingsRepository.instance.setDetailTranslateMode(
            m == DetailViewMode.original
                ? 'original'
                : (m == DetailViewMode.vi ? 'vi' : 'bilingual'));
        onChanged(m);
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: DetailViewMode.original,
          child: ListTile(
              leading: Icon(Icons.article_outlined),
              title: Text('Nguyên văn (中文)'),
              dense: true),
        ),
        PopupMenuItem(
          value: DetailViewMode.vi,
          child: ListTile(
              leading: Icon(Icons.translate),
              title: Text('Bản dịch tiếng Việt'),
              dense: true),
        ),
        PopupMenuItem(
          value: DetailViewMode.bilingual,
          child: ListTile(
              leading: Icon(Icons.view_agenda_outlined),
              title: Text('Song song Trung – Việt'),
              dense: true),
        ),
      ],
    );
  }
}

/// Hộp thoại hướng dẫn cấu hình AI để dùng chức năng dịch.
Future<void> showTranslationSetupDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cần cấu hình AI để dịch'),
      content: const SingleChildScrollView(
        child: Text(
          'Chức năng dịch dùng mô hình AI tương thích OpenAI với khoá API của bạn '
          '(mỗi đoạn chỉ dịch một lần, sau đó lưu lại để đọc offline).\n\n'
          'Gợi ý miễn phí – Google Gemini:\n'
          '• Lấy khoá tại aistudio.google.com/apikey\n'
          '• Địa chỉ API: https://generativelanguage.googleapis.com/v1beta/openai\n'
          '• Mô hình: gemini-2.5-flash (hoặc mới hơn)\n\n'
          'Vào Cài đặt → mục "AI" → bật, điền 3 thông tin trên rồi bấm Kiểm tra kết nối.',
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Để sau')),
        FilledButton(
          onPressed: () async {
            Navigator.pop(ctx);
            await Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()));
          },
          child: const Text('Mở Cài đặt'),
        ),
      ],
    ),
  );
}

/// Hiển thị Markdown theo chế độ dịch: từng đoạn, dịch dần, có cache.
///
/// [markdownBuilder] dựng widget Markdown cho một đoạn (để trang gọi dùng lại
/// stylesheet, xử lý link, ảnh… của mình).
class TranslatedMarkdownView extends StatefulWidget {
  const TranslatedMarkdownView({
    super.key,
    required this.source,
    required this.mode,
    required this.markdownBuilder,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 24),
    this.shrinkWrap = false,
  });

  final String source;
  final DetailViewMode mode;
  final Widget Function(BuildContext context, String data) markdownBuilder;
  final EdgeInsets padding;
  final bool shrinkWrap;

  @override
  State<TranslatedMarkdownView> createState() => _TranslatedMarkdownViewState();
}

class _TranslatedMarkdownViewState extends State<TranslatedMarkdownView> {
  late List<String> _chunks;
  List<String?> _done = const [];
  StreamSubscription<List<String?>>? _sub;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant TranslatedMarkdownView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) {
      _sub?.cancel();
      _start();
    }
  }

  void _start() {
    _chunks = TranslationService.splitChunks(widget.source);
    _done = List<String?>.filled(_chunks.length, null);
    _error = null;
    _sub = TranslationService.translateChunks(
      _chunks,
      onError: (e) {
        if (mounted) setState(() => _error = e.toString());
      },
    ).listen((r) {
      if (mounted) setState(() => _done = r);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _retry() {
    _sub?.cancel();
    setState(_start);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = _chunks.length;
    final finished = _done.where((e) => e != null).length;
    final header = Column(
      children: [
        if (finished < total && _error == null)
          LinearProgressIndicator(value: total == 0 ? null : finished / total),
        Container(
          width: double.infinity,
          color: cs.secondaryContainer.withValues(alpha: 0.5),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            _error != null
                ? 'Lỗi dịch: $_error'
                : (finished < total
                    ? 'Đang dịch $finished/$total đoạn…'
                    : 'Bản dịch máy (AI) – chỉ để tham khảo, đối chiếu nguyên văn khi dùng thuốc.'),
            style: TextStyle(
                fontSize: 11,
                color: _error != null ? cs.error : cs.onSecondaryContainer),
          ),
        ),
        if (_error != null)
          TextButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Thử lại')),
      ],
    );

    final list = ListView.builder(
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: widget.padding,
      itemCount: total,
      itemBuilder: (context, i) => _chunkItem(context, i, cs),
    );
    if (widget.shrinkWrap) {
      return Column(children: [header, list]);
    }
    return Column(children: [header, Expanded(child: list)]);
  }

  Widget _chunkItem(BuildContext context, int i, ColorScheme cs) {
    final src = _chunks[i];
    final tr = i < _done.length ? _done[i] : null;
    final translated = tr == null
        ? _pending(context, src, cs)
        : widget.markdownBuilder(context, tr);
    if (widget.mode == DetailViewMode.vi) {
      return Padding(
          padding: const EdgeInsets.only(bottom: 8), child: translated);
    }
    // Song song: nguyên văn rồi bản dịch (viền màu bên trái).
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.markdownBuilder(context, src),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: cs.tertiary, width: 3)),
            ),
            child: translated,
          ),
        ],
      ),
    );
  }

  Widget _pending(BuildContext context, String src, ColorScheme cs) {
    if (widget.mode == DetailViewMode.bilingual) {
      return Text('Đang dịch…',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12));
    }
    return Opacity(
      opacity: 0.45,
      child: widget.markdownBuilder(context, src),
    );
  }
}

/// Dịch các trường văn bản ngắn (vị thuốc / phương thuốc …).
/// Trả về map gốc → dịch; gọi lại [onUpdate] khi có kết quả.
class FieldTranslator {
  FieldTranslator(this.onUpdate);
  final VoidCallback onUpdate;
  Map<String, String> map = const {};
  bool loading = false;
  String? error;

  Future<void> run(Iterable<String?> fields) async {
    if (currentDetailMode == DetailViewMode.original) {
      map = const {};
      onUpdate();
      return;
    }
    loading = true;
    error = null;
    onUpdate();
    try {
      map = await TranslationService.translateFields(fields);
    } catch (e) {
      error = e.toString();
    }
    loading = false;
    onUpdate();
  }

  /// Văn bản hiển thị cho trường [s] theo chế độ hiện tại.
  String show(String s) {
    final mode = currentDetailMode;
    if (mode == DetailViewMode.original) return s;
    final t = map[s];
    if (t == null) return s;
    return mode == DetailViewMode.vi ? t : '$s\n\n$t';
  }
}

/// Thanh trạng thái cho trang chi tiết dịch theo trường (FieldTranslator).
class FieldTranslationBanner extends StatelessWidget {
  const FieldTranslationBanner({
    super.key,
    required this.translator,
    required this.onRetry,
  });

  final FieldTranslator translator;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (currentDetailMode == DetailViewMode.original) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final err = translator.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (translator.loading) const LinearProgressIndicator(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: err != null
                  ? cs.errorContainer
                  : cs.secondaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    err != null
                        ? 'Lỗi dịch: $err'
                        : (translator.loading
                            ? 'Đang dịch nội dung bằng AI…'
                            : 'Bản dịch máy (AI) – chỉ để tham khảo, đối chiếu nguyên văn khi dùng thuốc.'),
                    style: TextStyle(
                      fontSize: 12,
                      color: err != null
                          ? cs.onErrorContainer
                          : cs.onSecondaryContainer,
                    ),
                  ),
                ),
                if (err != null)
                  TextButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Thử lại'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

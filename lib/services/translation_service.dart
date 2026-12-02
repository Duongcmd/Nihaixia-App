import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../data/database_helper.dart';
import '../data/settings_repository.dart';
import '../i18n/i18n.dart';
import 'llm_service.dart';

/// Dịch nội dung trang chi tiết (Markdown / văn bản) sang tiếng Việt bằng LLM
/// do người dùng cấu hình (Cài đặt → AI), có cache SQLite theo từng đoạn.
///
/// Thiết kế:
/// - Tách văn bản thành các **đoạn** (theo dòng trống, gộp tới ~1.200 ký tự).
///   Mỗi đoạn cache theo SHA-1 → nội dung gốc sửa nhỏ chỉ dịch lại đoạn đó;
///   chế độ "Song song" hiển thị từng cặp gốc/dịch.
/// - Link Markdown `[chữ](href)` và ảnh được thay bằng placeholder ASCII trước
///   khi gửi, dịch xong khôi phục → link nội bộ herb:// formula:// không hỏng.
/// - Glossary: chỉ chèn các thuật ngữ **xuất hiện trong đoạn** vào prompt.
class TranslationService {
  TranslationService._();

  static const int _maxChunkChars = 1200;
  static const int _concurrency = 3;
  static const String _promptVersion = 'v1';

  static final Map<String, String> _memCache = {};
  static final Map<String, Future<String>> _inFlight = {};
  static bool _tableReady = false;

  static bool get isConfigured => SettingsRepository.instance.llmReady;

  // ───────────────────────── Chia đoạn ─────────────────────────

  /// Tách Markdown thành các đoạn dịch độc lập (giữ nguyên thứ tự).
  static List<String> splitChunks(String md) {
    final blocks = md.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n'));
    final chunks = <String>[];
    final buf = StringBuffer();
    for (final b in blocks) {
      if (b.trim().isEmpty) continue;
      final isHeading = b.trimLeft().startsWith('#');
      if (buf.isNotEmpty &&
          (isHeading || buf.length + b.length > _maxChunkChars)) {
        chunks.add(buf.toString());
        buf.clear();
      }
      if (b.length > _maxChunkChars * 2) {
        // Đoạn quá dài (bảng / cổ văn liền khối): cắt theo câu.
        chunks.addAll(_splitLong(b));
        continue;
      }
      if (buf.isNotEmpty) buf.write('\n\n');
      buf.write(b);
    }
    if (buf.isNotEmpty) chunks.add(buf.toString());
    return chunks;
  }

  static List<String> _splitLong(String b) {
    final out = <String>[];
    final buf = StringBuffer();
    final lines = b.split('\n');
    for (final line in lines) {
      if (buf.length + line.length > _maxChunkChars && buf.isNotEmpty) {
        out.add(buf.toString());
        buf.clear();
      }
      if (line.length > _maxChunkChars) {
        // Một dòng khổng lồ: cắt sau dấu câu Trung.
        final parts = line.split(RegExp(r'(?<=[。！？；])'));
        for (final p in parts) {
          if (buf.length + p.length > _maxChunkChars && buf.isNotEmpty) {
            out.add(buf.toString());
            buf.clear();
          }
          buf.write(p);
        }
      } else {
        if (buf.isNotEmpty) buf.write('\n');
        buf.write(line);
      }
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  // ───────────────────────── Dịch ─────────────────────────

  /// Dịch danh sách đoạn; phát ra danh sách kết quả mỗi khi có đoạn xong
  /// (phần tử null = đang dịch). Lỗi từng đoạn được trả về dạng chuỗi lỗi
  /// qua [onError] và đoạn đó giữ null.
  static Stream<List<String?>> translateChunks(
    List<String> chunks, {
    void Function(Object error)? onError,
  }) {
    final controller = StreamController<List<String?>>();
    final results = List<String?>.filled(chunks.length, null);
    var next = 0;
    var active = 0;
    var finished = 0;
    var cancelled = false;

    void pump() {
      while (!cancelled && active < _concurrency && next < chunks.length) {
        final i = next++;
        active++;
        translateText(chunks[i]).then((t) {
          results[i] = t;
        }).catchError((Object e) {
          onError?.call(e);
        }).whenComplete(() {
          active--;
          finished++;
          if (!controller.isClosed) {
            controller.add(List<String?>.from(results));
          }
          if (finished == chunks.length) {
            controller.close();
          } else {
            pump();
          }
        });
      }
    }

    controller.onListen = () {
      if (chunks.isEmpty) {
        controller.add(const []);
        controller.close();
        return;
      }
      // Đoạn đã có trong cache bộ nhớ: phát ngay.
      for (var i = 0; i < chunks.length; i++) {
        results[i] = _memCache[_key(chunks[i])];
      }
      controller.add(List<String?>.from(results));
      pump();
    };
    controller.onCancel = () => cancelled = true;
    return controller.stream;
  }

  /// Dịch một đoạn (có cache bộ nhớ + SQLite + chống gọi trùng).
  static Future<String> translateText(String text) async {
    if (text.trim().isEmpty || !I18n.hasCjk(text)) return text;
    final key = _key(text);
    final mem = _memCache[key];
    if (mem != null) return mem;
    return _inFlight[key] ??= _translateUncached(key, text)
        .whenComplete(() => _inFlight.remove(key));
  }

  static Future<String> _translateUncached(String key, String text) async {
    final cached = await _dbGet(key);
    if (cached != null) return _memCache[key] = cached;
    if (!isConfigured) throw const TranslationNotConfigured();

    final shield = _shield(text);
    final raw = await LlmService.complete(
      LlmConfig.fromSettings(),
      [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': _userPrompt(shield.text)},
      ],
    );
    final restored = shield.restore(_cleanup(raw));
    _memCache[key] = restored;
    unawaited(_dbPut(key, restored));
    return restored;
  }

  /// Dịch nhiều chuỗi ngắn (trường dữ liệu vị thuốc/phương…) — trả map gốc→dịch.
  static Future<Map<String, String>> translateFields(
      Iterable<String?> texts) async {
    final uniq = texts
        .whereType<String>()
        .where((t) => t.trim().isNotEmpty)
        .toSet()
        .toList();
    final out = <String, String>{};
    var i = 0;
    Future<void> worker() async {
      while (i < uniq.length) {
        final t = uniq[i++];
        out[t] = await translateText(t);
      }
    }

    await Future.wait(List.generate(_concurrency, (_) => worker()));
    return out;
  }

  static String _key(String text) => sha1
      .convert(utf8.encode('$_promptVersion|vi|$text'))
      .toString();

  // ───────────────────────── Prompt ─────────────────────────

  static const String _systemPrompt = '''
Bạn là dịch giả chuyên nghiệp Trung → Việt chuyên ngành Y học cổ truyền (Đông y),
kinh điển Trung y (Thương Hàn Luận, Kim Quỹ Yếu Lược, Hoàng Đế Nội Kinh, Thần Nông Bản Thảo Kinh),
châm cứu, Kinh Dịch, Tử Vi Đẩu Số; nội dung chủ yếu là bài giảng của Nghê Hải Hạ (倪海厦).

QUY TẮC BẮT BUỘC:
1. Chỉ trả về bản dịch tiếng Việt, không giải thích, không thêm lời mở đầu/kết.
2. Giữ NGUYÊN cấu trúc Markdown (#, >, -, *, **, bảng |, số thứ tự) và xuống dòng.
3. Giữ NGUYÊN mọi placeholder dạng ⟦L0⟧, ⟦L1⟧… đúng vị trí tương ứng.
4. Tên vị thuốc, phương thuốc, huyệt vị, kinh lạc, bệnh danh cổ, Can Chi, tiết khí, quẻ, sao:
   dùng âm Hán-Việt viết hoa (桂枝汤 → Quế Chi Thang, 足三里 → Túc Tam Lý, 太阳病 → bệnh Thái Dương).
   Tuân thủ bảng thuật ngữ nếu được cung cấp.
5. Cổ văn (điều văn kinh điển): dịch nghĩa sát, trang trọng, không diễn giải tự do.
6. Lời giảng: văn nói tự nhiên, rõ ràng, giữ giọng người giảng.
7. Con số, liều lượng giữ chính xác; đơn vị: 钱 → chỉ, 两 → lạng, 克 → g, 升 → thăng, 分 → phân.
8. Không bỏ sót câu nào; không tự thêm nội dung y khoa.''';

  static String _userPrompt(String text) {
    final hits = <String>[];
    for (final k in I18n.termKeysByLength) {
      if (text.contains(k)) {
        hits.add('$k = ${I18n.terms[k]}');
        if (hits.length >= 60) break;
      }
    }
    final glossary =
        hits.isEmpty ? '' : 'Bảng thuật ngữ:\n${hits.join('\n')}\n\n';
    return '${glossary}Dịch sang tiếng Việt:\n\n$text';
  }

  static String _cleanup(String s) {
    var t = s.trim();
    // Một số model bọc kết quả trong ```markdown … ```
    final fence = RegExp(r'^```[a-zA-Z]*\n([\s\S]*?)\n```$');
    final m = fence.firstMatch(t);
    if (m != null) t = m.group(1)!;
    return t;
  }

  // ───────────────────────── Che link ─────────────────────────

  static final RegExp _mdLink = RegExp(r'(!?)\[([^\]]*)\]\(([^)]*)\)');

  static _Shield _shield(String md) {
    final hrefs = <String>[];
    final text = md.replaceAllMapped(_mdLink, (m) {
      hrefs.add(m[3]!);
      return '${m[1]}[${m[2]}](⟦L${hrefs.length - 1}⟧)';
    });
    return _Shield(text, hrefs);
  }

  // ───────────────────────── Cache SQLite ─────────────────────────

  static Future<void> _ensureTable() async {
    if (_tableReady) return;
    final db = await DatabaseHelper.instance.database;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS translation_cache(
        hash TEXT PRIMARY KEY,
        text TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    _tableReady = true;
  }

  static Future<String?> _dbGet(String key) async {
    try {
      await _ensureTable();
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query('translation_cache',
          columns: ['text'], where: 'hash = ?', whereArgs: [key], limit: 1);
      if (rows.isEmpty) return null;
      return rows.first['text'] as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _dbPut(String key, String text) async {
    try {
      await _ensureTable();
      final db = await DatabaseHelper.instance.database;
      await db.rawInsert(
        'INSERT OR REPLACE INTO translation_cache(hash, text, created_at) '
        'VALUES(?, ?, ?)',
        [key, text, DateTime.now().millisecondsSinceEpoch],
      );
    } catch (_) {}
  }

  /// Số đoạn đã lưu và xoá cache (dùng ở Cài đặt).
  static Future<int> cacheCount() async {
    try {
      await _ensureTable();
      final db = await DatabaseHelper.instance.database;
      final r = await db.rawQuery('SELECT COUNT(*) AS c FROM translation_cache');
      return (r.first['c'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> clearCache() async {
    _memCache.clear();
    try {
      await _ensureTable();
      final db = await DatabaseHelper.instance.database;
      await db.delete('translation_cache');
    } catch (_) {}
  }
}

class _Shield {
  _Shield(this.text, this.hrefs);
  final String text;
  final List<String> hrefs;

  String restore(String translated) {
    var out = translated.replaceAllMapped(RegExp(r'⟦L(\d+)⟧'), (m) {
      final i = int.parse(m[1]!);
      return i < hrefs.length ? hrefs[i] : '';
    });
    return out;
  }
}

class TranslationNotConfigured implements Exception {
  const TranslationNotConfigured();
  @override
  String toString() =>
      'Chưa cấu hình AI: vào Cài đặt → AI để nhập địa chỉ API, khoá và mô hình.';
}

import 'dart:convert';

import 'package:flutter/services.dart';

import '../data/settings_repository.dart';

/// Lớp Việt hoá kiểu gettext: **khoá chính là chuỗi tiếng Trung gốc**.
///
/// - `tr('设置')`  → "Cài đặt" (vi) | "Cài đặt (设置)" (song ngữ) | "设置" (zh)
/// - `trf('共 {0} 条', [n])` → chuỗi có tham số.
/// - `term('桂枝汤')` → thuật ngữ / tên riêng: tra glossary, thiếu thì đọc âm
///   Hán-Việt từng chữ ("Quế Chi Thang").
///
/// Chuỗi chưa có bản dịch sẽ rơi về tiếng Trung gốc (không bao giờ hỏng UI),
/// nhờ vậy có thể dịch dần và vẫn merge được với upstream.
///
/// Dữ liệu (đóng gói trong assets/i18n/):
/// - `ui_vi.json`    : chuỗi giao diện  {"中文": "Tiếng Việt"}
/// - `terms_vi.json` : glossary thuật ngữ / tên thuốc, phương, huyệt, kinh…
/// - `hanviet.json`  : âm Hán-Việt từng chữ (từ Unicode Unihan kVietnamese)
class I18n {
  I18n._();

  static Map<String, String> _ui = const {};
  static Map<String, String> _terms = const {};
  static Map<String, String> _hv = const {};
  static List<String>? _termKeysByLength;
  static RegExp? _compoundRe;

  static Future<void> load() async {
    _ui = await _loadMap('assets/i18n/ui_vi.json');
    _terms = await _loadMap('assets/i18n/terms_vi.json');
    _hv = await _loadMap('assets/i18n/hanviet.json');
    _termKeysByLength = null;
    _compoundRe = null;
  }

  static Future<Map<String, String>> _loadMap(String asset) async {
    try {
      final raw = await rootBundle.loadString(asset);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {
      // Thiếu file / lỗi định dạng → chạy với tiếng Trung gốc.
    }
    return const {};
  }

  /// 'vi' | 'bi' | 'zh'
  static String get lang => SettingsRepository.instance.uiLang;
  static bool get isZh => lang == 'zh';
  static bool get isBilingual => lang == 'bi';

  static String? uiLookup(String zh) => _ui[zh];
  static String? termLookup(String zh) => _terms[zh];
  static Map<String, String> get terms => _terms;

  /// Các khoá glossary sắp theo độ dài giảm dần (để khớp dài trước).
  static List<String> get termKeysByLength => _termKeysByLength ??=
      (_terms.keys.where((k) => k.length >= 2).toList()
        ..sort((a, b) => b.length.compareTo(a.length)));

  /// Âm Hán-Việt từng chữ; [titleCase] viết hoa đầu mỗi âm tiết (tên riêng).
  static String hanViet(String s, {bool titleCase = true}) {
    if (_hv.isEmpty || s.isEmpty) return s;
    final out = StringBuffer();
    var prevCjk = false;
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      final hv = _hv[ch];
      if (hv != null) {
        if (prevCjk) out.write(' ');
        out.write(titleCase ? _cap(hv) : hv);
        prevCjk = true;
      } else {
        // Dấu câu Trung → Latin cho dễ đọc.
        out.write(_punct[ch] ?? ch);
        prevCjk = false;
      }
    }
    return out.toString();
  }

  static String _cap(String w) =>
      w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);

  static const Map<String, String> _punct = {
    '，': ', ', '。': '. ', '、': ', ', '：': ': ', '；': '; ', '（': ' (',
    '）': ')', '「': '“', '」': '”', '《': '«', '》': '»', '！': '! ', '？': '? ',
    '·': ' · ',
  };

  static final RegExp _cjk = RegExp(r'[\u3400-\u9fff]');
  static bool hasCjk(String s) => _cjk.hasMatch(s);

  static const String _viFrom =
      'àáảãạăằắẳẵặâầấẩẫậđèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵ'
      'ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬĐÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴ';
  static const String _viTo =
      'aaaaaaaaaaaaaaaaadeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyy'
      'AAAAAAAAAAAAAAAAADEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYY';
  static final Map<int, int> _viStripMap = {
    for (var i = 0; i < _viFrom.length; i++)
      _viFrom.codeUnitAt(i): _viTo.codeUnitAt(i),
  };

  /// Bỏ dấu tiếng Việt + viết thường (để gõ "que chi thang" trúng "Quế Chi Thang").
  static String stripVi(String s) {
    if (s.isEmpty) return s;
    final buf = StringBuffer();
    for (final cu in s.codeUnits) {
      buf.writeCharCode(_viStripMap[cu] ?? cu);
    }
    return buf.toString().toLowerCase();
  }

  /// Kiểm tra chuỗi Hán [zh] (khi chuyển sang Việt / Hán-Việt) có khớp [query]
  /// tiếng Việt (có dấu hoặc không dấu) hay không.
  static bool matchesVi(String zh, String query) {
    final q = query.trim();
    if (q.isEmpty || zh.isEmpty || hasCjk(q)) return false;
    final vi = termVi(zh);
    final qLower = q.toLowerCase();
    if (vi.toLowerCase().contains(qLower)) return true;
    return stripVi(vi).contains(stripVi(q));
  }

  static final RegExp _alphaEnd = RegExp(r'[A-Za-zÀ-ỹ0-9]$');
  static final RegExp _alphaStart = RegExp(r'^[A-Za-zÀ-ỹ0-9]');

  static RegExp? _buildCompoundRe() {
    if (_terms.isEmpty && _ui.isEmpty) return null;
    final keys = <String>{
      ..._terms.keys.where((k) => k.isNotEmpty && hasCjk(k)),
      ..._ui.keys.where((k) => k.length >= 2 && k.length <= 16 && hasCjk(k)),
    }.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (keys.isEmpty) return null;
    return RegExp(keys.map(RegExp.escape).join('|'));
  }

  /// Dịch chuỗi ghép động do engine sinh ra (Can Chi, sao, cung, thập thần,
  /// nạp âm, quan hệ hình xung hợp hại, nghi kỵ hoàng lịch…).
  static String translateCompound(String zh) {
    if (zh.isEmpty || !hasCjk(zh)) return zh;
    final direct = _ui[zh] ?? _terms[zh];
    if (direct != null) return direct;
    final re = _compoundRe ??= _buildCompoundRe();
    if (re == null) return hanViet(zh);

    final out = StringBuffer();
    void appendPart(String part) {
      if (part.isEmpty) return;
      final cur = out.toString();
      if (cur.isNotEmpty &&
          _alphaEnd.hasMatch(cur) &&
          _alphaStart.hasMatch(part)) {
        out.write(' ');
      }
      out.write(part);
    }

    var last = 0;
    for (final m in re.allMatches(zh)) {
      if (m.start > last) {
        final seg = zh.substring(last, m.start);
        appendPart(hasCjk(seg) ? hanViet(seg) : seg);
      }
      final tok = m.group(0)!;
      appendPart(_terms[tok] ?? _ui[tok] ?? hanViet(tok));
      last = m.end;
    }
    if (last < zh.length) {
      final tail = zh.substring(last);
      appendPart(hasCjk(tail) ? hanViet(tail) : tail);
    }
    return out.toString();
  }
}

/// Ghép bản Việt + bản Trung cho chế độ song ngữ.
String _bi(String vi, String zh) {
  if (vi == zh) return vi;
  // Nhãn ngắn: cùng dòng; câu dài: xuống dòng để khỏi rối.
  return zh.runes.length <= 12 ? '$vi ($zh)' : '$vi\n$zh';
}

/// Dịch chuỗi giao diện (khoá = tiếng Trung gốc).
String tr(String zh) {
  if (zh.isEmpty || I18n.isZh) return zh;
  final vi = I18n.uiLookup(zh) ?? I18n.termLookup(zh);
  if (vi == null || vi.isEmpty) return zh;
  return I18n.isBilingual ? _bi(vi, zh) : vi;
}

/// Dịch chuỗi có tham số: template dùng {0}, {1}… thay cho biến.
String trf(String template, List<Object?> args) {
  var s = tr(template);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Tên riêng / thuật ngữ (vị thuốc, phương, huyệt, kinh lạc, can chi, quẻ…).
/// Ưu tiên glossary; thiếu thì đọc âm Hán-Việt.
String term(String zh) {
  if (zh.isEmpty || I18n.isZh || !I18n.hasCjk(zh)) return zh;
  final vi = I18n.termLookup(zh) ?? I18n.uiLookup(zh) ?? I18n.hanViet(zh);
  return I18n.isBilingual ? _bi(vi, zh) : vi;
}

/// Thuật ngữ dạng Việt thuần (không kèm chữ Hán dù đang song ngữ) — dùng cho
/// dòng tiêu đề chính khi dòng phụ đã hiển thị chữ Hán.
String termVi(String zh) {
  if (zh.isEmpty || I18n.isZh || !I18n.hasCjk(zh)) return zh;
  return I18n.termLookup(zh) ?? I18n.uiLookup(zh) ?? I18n.hanViet(zh);
}

/// Thuật ngữ ngắn gọn cho ô lưới hẹp (12 cung Tử Vi, bảng Tứ Trụ, chip nhỏ):
/// hiển thị tiếng Việt ở cả chế độ 'vi' và 'bi', giữ chữ Hán khi 'zh'.
String termShort(String zh) => termVi(zh);

/// Dịch chuỗi ghép động (Can Chi, sao + độ sáng, thập thần, nghi kỵ…):
/// [compact]=true thì không nối thêm bản chữ Hán khi đang ở chế độ song ngữ.
String trTokens(String zh, {bool compact = false}) {
  if (zh.isEmpty || I18n.isZh || !I18n.hasCjk(zh)) return zh;
  final vi = I18n.translateCompound(zh);
  if (compact || !I18n.isBilingual) return vi;
  return _bi(vi, zh);
}

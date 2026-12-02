import 'package:flutter_test/flutter_test.dart';
import 'package:nihaisha_app/data/formula_repository.dart';
import 'package:nihaisha_app/data/herb_repository.dart';
import 'package:nihaisha_app/data/settings_repository.dart';
import 'package:nihaisha_app/i18n/i18n.dart';
import 'package:nihaisha_app/services/translation_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nihaisha_app/data/database_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseHelper.testDbName = 'i18n_test.db';
    await I18n.load();
    await SettingsRepository.instance.load();
    await FormulaRepository.load();
    await HerbRepository.load();
  });

  test('I18n tr() switches cleanly across vi, bi, and zh modes', () async {
    await SettingsRepository.instance.setUiLang('vi');
    expect(tr('设置'), 'Cài đặt');
    expect(term('桂枝汤'), 'Quế Chi Thang');
    expect(
      term('桂枝去桂加茯苓白术汤'),
      'Quế Chi Khứ Quế Gia Phục Linh Bạch Truật Thang',
    );

    await SettingsRepository.instance.setUiLang('bi');
    expect(tr('设置'), 'Cài đặt (设置)');
    expect(term('桂枝汤'), 'Quế Chi Thang (桂枝汤)');

    await SettingsRepository.instance.setUiLang('zh');
    expect(tr('设置'), '设置');
    expect(term('桂枝汤'), '桂枝汤');

    await SettingsRepository.instance.setUiLang('vi');
  });

  test('Vietnamese unaccented & accented search hits Chinese repositories', () {
    expect(I18n.matchesVi('桂枝汤', 'que chi'), isTrue);
    expect(I18n.matchesVi('桂枝汤', 'Quế Chi'), isTrue);

    final formulas = FormulaRepository.search('que chi thang');
    expect(formulas.any((f) => f.name == '桂枝汤'), isTrue);

    final herbs = HerbRepository.search('duong quy');
    expect(herbs.any((h) => h.name == '当归'), isTrue);
  });

  test('TranslationService splits Markdown chunks cleanly', () {
    final md = '#### 标题一\n\n第一段内容。\n\n第二段内容。\n\n#### 标题二\n\n第三段内容。';
    final chunks = TranslationService.splitChunks(md);
    expect(chunks.length, 2);
    expect(chunks.first, contains('标题一'));
    expect(chunks.last, contains('标题二'));
  });

  test('Metaphysics dictionaries cover Ziwei, Bazi, Yijing, Xiaoliuren & Almanac', () async {
    await SettingsRepository.instance.setUiLang('vi');
    expect(term('紫微'), 'Tử Vi');
    expect(term('命宫'), 'Mệnh');
    expect(term('甲子'), 'Giáp Tý');
    expect(term('癸亥'), 'Quý Hợi');
    expect(term('正官'), 'Chính Quan');
    expect(term('海中金'), 'Hải Trung Kim');
    expect(term('水雷屯'), 'Thuỷ Lôi Truân');
    expect(term('天风姤'), 'Thiên Phong Cấu');
    expect(term('大安'), 'Đại An');
    expect(term('嫁娶'), 'Cưới hỏi');

    // Bilingual mode keeps termShort compact for narrow grid cells
    await SettingsRepository.instance.setUiLang('bi');
    expect(term('紫微'), 'Tử Vi (紫微)');
    expect(termShort('紫微'), 'Tử Vi');

    // Compound token translation
    await SettingsRepository.instance.setUiLang('vi');
    expect(trTokens('甲子 · 乙丑'), 'Giáp Tý · Ất Sửu');
    expect(trTokens('紫微(庙) 化禄'), 'Tử Vi(Miếu) Hoá Lộc');
  });
}

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/app_settings.dart';

void main() {
  test('system language maps to supported codes', () {
    expect(AppSettings.systemLang([const Locale('ja', 'JP')]), 'ja');
    expect(AppSettings.systemLang([const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans')]), 'zh-Hant');
    expect(AppSettings.systemLang([const Locale('de'), const Locale('fr')]), 'fr');
    expect(AppSettings.systemLang([const Locale('de')]), 'en');
    expect(AppSettings.systemLang([]), 'en');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SCORE payloads unlock the same trophies as index.html', () async {
    SharedPreferences.setMockInitialValues({});
    final st = await AppSettings.load();
    st.onScore('cat', {'score': 90, 'golden': false});
    expect(st.unlocked, isEmpty);
    st.onScore('cat', {'score': 100, 'golden': true});
    expect(st.unlocked, {'cat_100', 'cat_gold'});
    expect(st.toast.value, isNotNull);
    st.onScore('boxing', {'score': 5, 'ko': true, 'uppercut': true});
    st.onScore('fortress', {'score': 1, 'deflect': true});
    st.onScore('cat', {'score': 200, 'golden': true}); // already unlocked: no change
    expect(st.unlocked, {'cat_100', 'cat_gold', 'boxing_ko', 'boxing_upper', 'fortress_deflect'});
  });
}

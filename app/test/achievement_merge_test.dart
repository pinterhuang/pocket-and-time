import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mergeRemote unions, keeps earliest time, ignores unknown ids', () async {
    SharedPreferences.setMockInitialValues({'gw_achievements_v1': '{"cat_100":2000}'});
    final s = await AppSettings.load();
    var notified = 0;
    s.addListener(() => notified++);

    s.mergeRemote({'cat_100': 1000, 'boxing_ko': 3000, 'bogus': 5, 'chef_150': 'x'});
    expect(s.unlockedTimes, {'cat_100': 1000, 'boxing_ko': 3000});
    expect(notified, 1);

    s.mergeRemote({'cat_100': 1500}); // later than local: no change
    expect(s.unlockedTimes['cat_100'], 1000);
    expect(notified, 1);
  });

  test('unlock fires the sync hook once per new achievement', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppSettings.load();
    var hooks = 0;
    s.onUnlockedChanged = () => hooks++;
    expect(s.unlock('cat_100'), isTrue);
    expect(s.unlock('cat_100'), isFalse);
    expect(hooks, 1);
  });
}

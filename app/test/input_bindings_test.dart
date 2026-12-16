import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_and_time/shell/game_spec.dart';
import 'package:pocket_and_time/shell/input_bindings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GameSpec g(String k) => kGames.firstWhere((x) => x.key == k);

  test('defaults match the old hard-coded keys', () async {
    SharedPreferences.setMockInitialValues({});
    final ib = InputBindings.instance;
    String kb(LogicalKeyboardKey k) => InputBindings.keyBinding(k);
    expect(ib.lookup(g('cat'), kb(LogicalKeyboardKey.keyA)), 'LEFT');
    expect(ib.lookup(g('cat'), kb(LogicalKeyboardKey.arrowUp)), 'UP');
    expect(ib.lookup(g('chef'), kb(LogicalKeyboardKey.arrowUp)), 'ACTION');
    expect(ib.lookup(g('boxing'), kb(LogicalKeyboardKey.keyX)), 'ACTION2');
    expect(ib.lookup(g('fire'), kb(LogicalKeyboardKey.space)), 'ACTION');
    expect(ib.lookup(g('maze'), kb(LogicalKeyboardKey.digit1)), 'GAME_A');
    expect(InputBindings.actionsFor(g('maze')), containsAll(['UP', 'DOWN', 'LEFT', 'RIGHT', 'ACTION']));
  });

  test('custom binding is per game and steals duplicates', () async {
    final ib = InputBindings.instance;
    ib.add(g('cat'), 'LEFT', 'g:Button A');
    ib.add(g('cat'), 'RIGHT', 'g:Button A'); // steals from LEFT
    expect(ib.lookup(g('cat'), 'g:Button A'), 'RIGHT');
    expect(ib.bindingsOf(g('cat'), 'LEFT'), isNot(contains('g:Button A')));
    expect(ib.lookup(g('chef'), 'g:Button A'), isNull); // other game untouched
    ib.resetGame(g('cat'));
    expect(ib.lookup(g('cat'), 'g:Button A'), isNull);
  });
}

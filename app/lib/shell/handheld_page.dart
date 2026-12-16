import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'ads_service.dart';
import 'app_settings.dart';
import 'controls.dart';
import 'manual_sheet.dart';
import 'controls_page.dart';
import 'game_session.dart';
import 'input_bindings.dart';
import 'game_spec.dart';
import 'lcd_view.dart';
import 'social_strings.dart';
import 'tone_synth.dart';

const _orbitron = 'Orbitron';
const _noto = 'NotoSansTC';

/// Full-screen page showing one cartridge in its handheld casing.
class HandheldPage extends StatefulWidget {
  const HandheldPage({super.key, required this.spec, required this.audio});
  final GameSpec spec;
  final SoloudToneOutput audio;
  @override
  State<HandheldPage> createState() => _HandheldPageState();
}

class _HandheldPageState extends State<HandheldPage> with SingleTickerProviderStateMixin {
  GameSession? _session;
  Ticker? _ticker;
  final FocusNode _focus = FocusNode();
  StreamSubscription<String>? _padSub;

  @override
  void initState() {
    super.initState();
    _padSub = GamepadHub.instance.presses.listen(_onPad);
    GameSession.create(widget.spec, widget.audio).then((s) {
      if (!mounted) return;
      setState(() => _session = s);
      _ticker = createTicker((_) => s.tick())..start();
    });
  }

  @override
  void dispose() {
    _padSub?.cancel();
    _ticker?.dispose();
    _session?.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    final s = _session;
    if (s == null || e is KeyUpEvent) return KeyEventResult.ignored;
    final a = InputBindings.instance.lookup(widget.spec, InputBindings.keyBinding(e.logicalKey));
    if (a == null) return KeyEventResult.ignored;
    s.press(a, fromKeyboard: true);
    return KeyEventResult.handled;
  }

  void _onPad(String binding) {
    final a = InputBindings.instance.lookup(widget.spec, binding);
    if (a != null) _session?.press(a, fromKeyboard: true);
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final s = _session;
    final st = AppSettings.instance;
    return ListenableBuilder(listenable: st, builder: (context, _) => Scaffold(
      backgroundColor: const Color(0xFF141312),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141312), foregroundColor: const Color(0xFFE9DCB4),
        title: Text('${spec.num}. ${st.s('game_${spec.key}')}', style: const TextStyle(fontFamily: _noto, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: tr('controls'), icon: const Icon(Icons.sports_esports_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ControlsPage(initial: spec))).then((_) => _focus.requestFocus()),
          ),
          IconButton(tooltip: st.s(st.rotated ? 'rotate_to_port' : 'rotate_to_land'), icon: const Icon(Icons.screen_rotation), onPressed: st.toggleRotated),
          IconButton(tooltip: st.s(st.haptics ? 'haptic_on' : 'haptic_off'), icon: Icon(st.haptics ? Icons.vibration : Icons.phonelink_erase), onPressed: st.toggleHaptics),
          IconButton(
            tooltip: st.s('manual_btn'), icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => showManual(context, initial: spec.key, onDemo: s == null ? null : () => s.game.input('TRAINING')),
          ),
        ],
      ),
      body: Column(children: [const TopBanner(), Expanded(child: Stack(children: [
        s == null
          ? const Center(child: CircularProgressIndicator())
          : Focus(
              focusNode: _focus, autofocus: true, onKeyEvent: _onKey,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ListenableBuilder(
                    listenable: s,
                    builder: (_, _) {
                      // Landscape by default: rotate the wide casing a quarter turn on a portrait screen.
                      final body = SizedBox(width: spec.dual ? 880 + (_dualLeft - 130) : 880, child: spec.dual ? _Clamshell(spec: spec, session: s) : _Handheld(spec: spec, session: s));
                      return Center(child: FittedBox(fit: BoxFit.contain, child: st.rotated && MediaQuery.orientationOf(context) == Orientation.portrait ? RotatedBox(quarterTurns: 1, child: body) : body));
                    },
                  ),
                ),
              ),
            ),
        _AchievementToast(st),
      ]))]),
    ));
  }
}

BoxDecoration _casing(GameSpec spec) => BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [spec.shellLight, spec.shellDark]),
      borderRadius: BorderRadius.circular(28),
      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
    );

BoxDecoration _face(GameSpec spec) => BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [spec.faceLight, spec.faceMid, spec.faceDark], stops: const [0, 0.45, 1]),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFF756230), width: 2),
    );

Widget _screws(Widget child) => Stack(children: [
      child,
      for (final al in const [Alignment.topLeft, Alignment.topRight, Alignment.bottomLeft, Alignment.bottomRight])
        Align(
          alignment: al,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Container(width: 10, height: 10, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: Alignment(-0.3, -0.3), colors: [Color(0xFFF5EEDC), Color(0xFF8C7A4B)]))),
          ),
        ),
    ]);

class _Brand extends StatelessWidget {
  const _Brand(this.spec);
  final GameSpec spec;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(border: Border.all(color: spec.shellLight, width: 1.5), borderRadius: BorderRadius.circular(99)),
          child: Text('RETROTRON', style: TextStyle(fontFamily: _orbitron, fontWeight: FontWeight.w900, fontSize: 9, color: spec.shellLight)),
        ),
        const Text('POCKET & TIME', style: TextStyle(fontFamily: _orbitron, fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF241C11))),
        Text(spec.sub, textAlign: TextAlign.center, style: TextStyle(fontFamily: _noto, fontWeight: FontWeight.w900, fontSize: 9, color: spec.shellLight)),
      ]);
}

class _PadBox extends StatelessWidget {
  const _PadBox({required this.spec, required this.buttons, required this.session, required this.vertical});
  final GameSpec spec;
  final List<PadButton> buttons;
  final GameSession session;
  final bool vertical;
  @override
  Widget build(BuildContext context) {
    if (buttons.isEmpty) return const SizedBox.shrink();
    final items = [for (final b in buttons) RedRubberButton(glyph: b.glyph, label: b.label, size: buttons.length == 1 && spec.key == 'fire' ? 66 : buttons.length == 1 ? 54 : 50, onPress: () => session.press(b.action))];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(color: const Color(0x1F591C21), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x59591C21), width: 1.5)),
      child: vertical ? Column(mainAxisSize: MainAxisSize.min, children: items) : Wrap(alignment: WrapAlignment.center, children: items),
    );
  }
}

class _SystemGrid extends StatelessWidget {
  const _SystemGrid(this.session);
  final GameSession session;
  @override
  Widget build(BuildContext context) {
    final m = session.game.mode;
    Widget pill(String label, String action, bool active) => MetalPillButton(label: label, active: active, onPress: () => session.game.input(action));
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: const Color(0x14000000), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x33520606))),
      child: Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        pill('GAME A', 'GAME_A', m == 'GAME_A'),
        pill('GAME B', 'GAME_B', m == 'GAME_B'),
        pill('TIME', 'TIME', m == 'TIME'),
        pill('SOUND', 'SOUND', false),
        AclPinButton(onPress: () => session.game.input('ACL')),
      ]),
    );
  }
}

class _Handheld extends StatelessWidget {
  const _Handheld({required this.spec, required this.session});
  final GameSpec spec;
  final GameSession session;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _casing(spec),
      child: _screws(Container(
        padding: const EdgeInsets.all(16),
        decoration: _face(spec),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 140, child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _Brand(spec),
              _PadBox(spec: spec, buttons: spec.leftPad, session: session, vertical: spec.key == 'cat'),
            ])),
            const SizedBox(width: 10),
            Expanded(child: _Bezel(spec: spec, session: session)),
            const SizedBox(width: 10),
            SizedBox(width: 140, child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _SystemGrid(session),
              _PadBox(spec: spec, buttons: spec.rightPad, session: session, vertical: false),
            ])),
          ]),
        ),
      )),
    );
  }
}

class _Bezel extends StatelessWidget {
  const _Bezel({required this.spec, required this.session, this.screen = 0, this.strip, this.aspect = 16 / 10.5});
  final GameSpec spec;
  final GameSession session;
  final int screen;

  /// Optional (left, centre, right) strip override; centre null = plain text.
  final List<String?>? strip;
  final double aspect;
  @override
  Widget build(BuildContext context) {
    const gold = TextStyle(fontFamily: _noto, fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFFF4E7C5));
    final banner = gold.copyWith(color: spec.banner, fontFamily: _orbitron, fontFamilyFallback: const [_noto]);
    final sound = session.game.muted ? '♪ OFF' : '♪ ON';
    final List<Widget> cells = strip == null
        ? [Text(spec.model, style: gold.copyWith(fontFamily: _orbitron)), Text('★ ${spec.nameEn} ★ ${spec.nameZh}', style: banner), Text(sound, style: gold)]
        : [
            Text(strip![0] ?? '', style: gold),
            if (strip![1] != null) Text(strip![1]!, style: banner),
            if (strip![2] != null) Text(strip![2] == '#sound' ? sound : strip![2]!, style: gold),
          ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [spec.bezelTop, spec.bezelBottom]),
        borderRadius: BorderRadius.circular(14), border: Border.all(color: spec.bezelBorder, width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: cells)),
        LcdView(session: session, screen: screen, aspect: aspect, minW: spec.dual ? 300 : 320, minH: spec.dual ? 140 : 200),
      ]),
    );
  }
}

/// Left column width of both clamshell halves (identical so the two screens line up and match in size).
const double _dualLeft = 200;

const _dualStrips = {
  'diver': (['UPPER DECK · 海面', '★ PEARL DIVER ★', '#sound'], ['ABYSS CAVE · 深海洞穴', null, 'O₂ & TREASURE']),
  'maze': (['ATTIC · 古堡閣樓', '★ PHANTOM MAZE ★', '#sound'], ['DUNGEON · 地下迷宮', null, 'KEYS & IRON GATE']),
};

/// Two-screen "clamshell" layout used by Pearl Diver and Phantom Maze: two separate shells joined by a ribbon.
class _Clamshell extends StatelessWidget {
  const _Clamshell({required this.spec, required this.session});
  final GameSpec spec;
  final GameSession session;
  @override
  Widget build(BuildContext context) {
    final pod = spec.rightPad.first;
    final strips = _dualStrips[spec.key]!;
    const cap = TextStyle(fontFamily: _orbitron, fontFamilyFallback: [_noto], fontSize: 8, fontWeight: FontWeight.w900, color: Color(0xFF2C2112));
    Widget half(Widget child) => Container(
          padding: const EdgeInsets.all(12),
          decoration: _casing(spec),
          child: _screws(Container(padding: const EdgeInsets.all(14), decoration: _face(spec), child: IntrinsicHeight(child: child))),
        );
    Widget knuckle() => Container(width: 44, height: 8, decoration: BoxDecoration(color: const Color(0xFFD6C38D), borderRadius: BorderRadius.circular(2), border: Border.all(color: const Color(0xFF5C4926))));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      half(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: _dualLeft, child: _Brand(spec)),
        const SizedBox(width: 10),
        Expanded(child: _Bezel(spec: spec, session: session, screen: 0, aspect: 16 / 7.8, strip: strips.$1)),
        const SizedBox(width: 10),
        SizedBox(width: 130, child: _SystemGrid(session)),
      ])),
      Container(
        height: 18, margin: const EdgeInsets.symmetric(horizontal: 14),
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1A0C24), Color(0xFF3A2150), Color(0xFF160A1C)])),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          knuckle(),
          Text('DUAL LCD FLEX CONNECTOR · ${spec.model}', style: const TextStyle(fontFamily: _orbitron, fontSize: 7, fontWeight: FontWeight.w900, color: Color(0xCCF4E7C5), letterSpacing: 1)),
          knuckle(),
        ]),
      ),
      half(Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: _dualLeft, child: Column(mainAxisSize: MainAxisSize.min, children: [CrossPad(onPress: session.press, size: 160), const SizedBox(height: 6), const Text('+ CONTROL PAD', style: cap)])),
        const SizedBox(width: 10),
        Expanded(child: _Bezel(spec: spec, session: session, screen: 1, aspect: 16 / 7.8, strip: strips.$2)),
        const SizedBox(width: 10),
        SizedBox(
          width: 130,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(color: const Color(0x1F591C21), borderRadius: BorderRadius.circular(16)),
            child: RedRubberButton(glyph: pod.glyph, label: pod.label, size: 64, onPress: () => session.press(pod.action)),
          ),
        ),
      ])),
    ]);
  }
}

const _achIcons = <String, IconData>{
  'cat_100': Icons.pets, 'cat_gold': Icons.workspace_premium, 'chef_150': Icons.soup_kitchen, 'chef_sear': Icons.local_fire_department,
  'fire_150': Icons.emergency, 'fire_cat': Icons.favorite, 'diver_150': Icons.scuba_diving, 'diver_full': Icons.diamond,
  'astro_150': Icons.rocket_launch, 'astro_magnet': Icons.bolt, 'fortress_wave': Icons.military_tech, 'fortress_deflect': Icons.shield,
  'maze_chest': Icons.key, 'maze_seal': Icons.lock, 'boxing_ko': Icons.sports_mma, 'boxing_upper': Icons.stars,
};

/// "ACHIEVEMENT UNLOCKED" banner (top of the game page).
class _AchievementToast extends StatelessWidget {
  const _AchievementToast(this.st);
  final AppSettings st;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: st.toast,
        builder: (_, id, _) => Positioned(
          top: 8, left: 16, right: 16,
          child: IgnorePointer(
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 250), offset: id == null ? const Offset(0, -2) : Offset.zero,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 250), opacity: id == null ? 0 : 1,
                child: Material(
                  color: const Color(0xFF2B0B0E), borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(_achIcons[id] ?? Icons.emoji_events, color: const Color(0xFFFFD43B), size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(st.s('ach_unlocked'), style: const TextStyle(fontFamily: _orbitron, fontFamilyFallback: [_noto], fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFFFFD43B))),
                          Text(id == null ? '' : st.achievement(id)['title'].toString(), style: const TextStyle(fontFamily: _noto, fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFFF4E7C5))),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

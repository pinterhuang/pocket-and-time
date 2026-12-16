import 'package:flutter/material.dart';

const _orbitron = 'Orbitron';
const _noto = 'NotoSansTC';

/// Pressable that fires on pointer-down (like the original `pointerdown`).
class PressRegion extends StatefulWidget {
  const PressRegion({super.key, required this.onPress, required this.builder});
  final VoidCallback onPress;
  final Widget Function(bool pressed) builder;
  @override
  State<PressRegion> createState() => _PressRegionState();
}

class _PressRegionState extends State<PressRegion> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          _set(true);
          widget.onPress();
        },
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: widget.builder(_down),
      );
}

class RedRubberButton extends StatelessWidget {
  const RedRubberButton({super.key, required this.glyph, required this.label, required this.onPress, this.size = 50});
  final String glyph, label;
  final VoidCallback onPress;
  final double size;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        PressRegion(
          onPress: onPress,
          builder: (down) => Padding(
            padding: const EdgeInsets.all(6),
            child: Transform.translate(
              offset: Offset(0, down ? 3 : 0),
              child: Container(
                width: size, height: size, alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(center: Alignment(-0.3, -0.4), colors: [Color(0xFFE03131), Color(0xFFC92A2A), Color(0xFF861818)], stops: [0, 0.65, 1]),
                  border: Border.all(color: const Color(0xFF3A1010), width: 2),
                  boxShadow: [BoxShadow(color: const Color(0xFF4A1212), offset: Offset(0, down ? 1 : 4))],
                ),
                child: Text(glyph, softWrap: false, style: TextStyle(color: const Color(0xCCFFE3E3), fontSize: glyph.length > 4 ? size * 0.165 : glyph.length > 1 ? size * 0.24 : size * 0.34, fontFamily: _orbitron, fontFamilyFallback: const [_noto], fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        ),
        Text(label, style: const TextStyle(fontFamily: _orbitron, fontFamilyFallback: [_noto], fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFF3A2B18))),
      ]);
}

class MetalPillButton extends StatelessWidget {
  const MetalPillButton({super.key, required this.label, required this.onPress, this.active = false});
  final String label;
  final VoidCallback onPress;
  final bool active;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        PressRegion(
          onPress: onPress,
          builder: (down) => Padding(
            padding: const EdgeInsets.all(5),
            child: Transform.translate(
              offset: Offset(0, down ? 1.5 : 0),
              child: Container(
                width: 44, height: 18,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: active || down ? const [Color(0xFFFFD43B), Color(0xFFFAB005)] : const [Color(0xFFF0F0F0), Color(0xFFB8B8B8), Color(0xFF8A8A8A)],
                    stops: active || down ? null : const [0, 0.55, 1],
                  ),
                  border: Border.all(color: const Color(0xFF332B1E)),
                  boxShadow: [BoxShadow(color: const Color(0xFF4A3F2B), offset: Offset(0, down ? 1 : 2))],
                ),
              ),
            ),
          ),
        ),
        Text(label, style: const TextStyle(fontFamily: _orbitron, fontSize: 8, fontWeight: FontWeight.w900, color: Color(0xFF2C2112))),
      ]);
}

class AclPinButton extends StatelessWidget {
  const AclPinButton({super.key, required this.onPress});
  final VoidCallback onPress;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        PressRegion(
          onPress: onPress,
          builder: (down) => Padding(
            padding: const EdgeInsets.all(6),
            child: Container(
              width: 18, height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(center: Alignment(-0.2, -0.2), colors: [Color(0xFF777777), Color(0xFF333333)]),
                border: Border.all(color: const Color(0xFF221C14)),
              ),
            ),
          ),
        ),
        const Text('ACL', style: TextStyle(fontFamily: _orbitron, fontSize: 8, fontWeight: FontWeight.w900, color: Color(0xFF2C2112))),
      ]);
}

/// Cross pad used by the clamshell (dual screen) cartridges.
class CrossPad extends StatelessWidget {
  const CrossPad({super.key, required this.onPress, this.size = 150});
  final void Function(String action) onPress;
  final double size;
  @override
  Widget build(BuildContext context) {
    final a = size / 3;
    Widget arm(String glyph, String action, Alignment al) => Align(
          alignment: al,
          child: PressRegion(
            onPress: () => onPress(action),
            builder: (down) => Container(
              width: a, height: a, alignment: Alignment.center,
              decoration: BoxDecoration(
                color: down ? const Color(0xFF2B2B2B) : const Color(0xFF3A3A3A),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF111111), width: 2),
              ),
              child: Text(glyph, style: TextStyle(color: const Color(0xFFBBBBBB), fontSize: a * 0.42)),
            ),
          ),
        );
    return SizedBox(
      width: size, height: size,
      child: Stack(children: [
        arm('▲', 'UP', Alignment.topCenter),
        arm('◀', 'LEFT', Alignment.centerLeft),
        arm('▶', 'RIGHT', Alignment.centerRight),
        arm('▼', 'DOWN', Alignment.bottomCenter),
      ]),
    );
  }
}

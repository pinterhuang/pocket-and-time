import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_settings.dart';
import 'game_spec.dart';
import 'input_bindings.dart';
import 'social_strings.dart';

const _bg = Color(0xFF141312);
const _ink = Color(0xFFE9DCB4);
const _noto = 'NotoSansTC';

/// Per-game keyboard / gamepad mapping editor.
class ControlsPage extends StatefulWidget {
  const ControlsPage({super.key, required this.initial});
  final GameSpec initial;
  @override
  State<ControlsPage> createState() => _ControlsPageState();
}

class _ControlsPageState extends State<ControlsPage> {
  late GameSpec _spec = widget.initial;
  final _ib = InputBindings.instance;

  /// Waits for the next key press or gamepad press and returns its binding (null if cancelled).
  Future<String?> _capture({String? prompt}) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CaptureDialog(prompt: prompt ?? tr('press_any')),
    );
  }

  Future<void> _addTo(String action) async {
    final b = await _capture(prompt: '${tr('a_$action')}\n${tr('press_any')}');
    if (b == null || !mounted) return;
    final prev = _ib.owner(_spec, b, except: action);
    _ib.add(_spec, action, b);
    if (prev != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('moved_from').replaceFirst('%s', tr('a_$prev')))));
    }
  }

  Future<void> _quickSetup() async {
    for (final a in InputBindings.actionsFor(_spec)) {
      if (!mounted) return;
      final b = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CaptureDialog(prompt: '${tr('a_$a')}\n${tr('press_any')}', skippable: true),
      );
      if (b == null) return; // cancelled
      if (b == _CaptureDialog.skipped) continue;
      if (_ib.bindingsOf(_spec, a).isNotEmpty && !_wizardTouched.contains(a)) _ib.clear(_spec, a);
      _wizardTouched.add(a);
      _ib.add(_spec, a, b);
    }
    _wizardTouched.clear();
  }

  final Set<String> _wizardTouched = {};

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([_ib, st]),
      builder: (context, _) {
        final actions = InputBindings.actionsFor(_spec);
        return Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            backgroundColor: _bg, foregroundColor: _ink,
            title: Text(tr('controls'), style: const TextStyle(fontFamily: _noto, fontWeight: FontWeight.w700)),
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
            SizedBox(
              height: 44,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final g in kGames)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(st.s('game_${g.key}'), style: const TextStyle(fontFamily: _noto)),
                      selected: g.key == _spec.key,
                      onSelected: (_) => setState(() => _spec = g),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(tr('controls_hint'), style: TextStyle(color: _ink.withValues(alpha: .7), fontSize: 13, fontFamily: _noto)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: FilledButton.tonalIcon(onPressed: _quickSetup, icon: const Icon(Icons.playlist_add_check), label: Text(tr('quick_setup'), style: const TextStyle(fontFamily: _noto)))),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _ib.isCustom(_spec) ? () => _ib.resetGame(_spec) : null,
                icon: const Icon(Icons.restore), label: Text(tr('reset_game'), style: const TextStyle(fontFamily: _noto)),
              ),
            ]),
            const SizedBox(height: 8),
            for (final a in actions) _row(a),
          ]),
        );
      },
    );
  }

  Widget _row(String action) {
    final list = _ib.bindingsOf(_spec, action);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0xFF1E1D1B), borderRadius: BorderRadius.circular(12), border: Border.all(color: _ink.withValues(alpha: .15))),
      child: Row(children: [
        SizedBox(width: 120, child: Text(tr('a_$action'), style: const TextStyle(color: _ink, fontFamily: _noto, fontWeight: FontWeight.w700))),
        Expanded(
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            if (list.isEmpty) Text(tr('unbound'), style: TextStyle(color: _ink.withValues(alpha: .4), fontFamily: _noto)),
            for (final b in list)
              InputChip(
                label: Text(InputBindings.label(b), style: const TextStyle(fontFamily: 'Orbitron', fontSize: 12)),
                onDeleted: () => _ib.removeOne(_spec, action, b),
              ),
          ]),
        ),
        IconButton(onPressed: () => _addTo(action), icon: const Icon(Icons.add_circle_outline), color: _ink),
      ]),
    );
  }
}

class _CaptureDialog extends StatefulWidget {
  const _CaptureDialog({required this.prompt, this.skippable = false});
  final String prompt;
  final bool skippable;
  static const skipped = '__skip__';
  @override
  State<_CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends State<_CaptureDialog> {
  final FocusNode _focus = FocusNode();
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = GamepadHub.instance.presses.listen(_done);
  }

  void _done(String b) {
    if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop(b);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus, autofocus: true,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.handled;
        _done(InputBindings.keyBinding(e.logicalKey));
        return KeyEventResult.handled;
      },
      child: AlertDialog(
        backgroundColor: const Color(0xFF1E1D1B),
        content: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.sports_esports, color: _ink, size: 36),
          const SizedBox(width: 14),
          Flexible(child: Text(widget.prompt, style: const TextStyle(color: _ink, fontFamily: _noto, fontSize: 16))),
        ]),
        actions: [
          if (widget.skippable) TextButton(onPressed: () => Navigator.pop(context, _CaptureDialog.skipped), child: Text(tr('skip'))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('cancel'))),
        ],
      ),
    );
  }
}

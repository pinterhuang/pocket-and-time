import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';

import 'app_settings.dart';
import 'game_spec.dart';

const _ink = Color(0xFF261B0E);

/// In-app manual: common controls, trophies and one tab per cartridge (ported from index.html).
Future<void> showManual(BuildContext context, {String initial = 'overview', VoidCallback? onDemo}) {
  return showModalBottomSheet<void>(
    context: context, isScrollControlled: true, backgroundColor: const Color(0xFFF4E7C5), useSafeArea: true,
    builder: (_) => FractionallySizedBox(heightFactor: 0.95, child: _Manual(initial: initial, onDemo: onDemo)),
  );
}

class _Manual extends StatefulWidget {
  const _Manual({required this.initial, this.onDemo});
  final String initial;
  final VoidCallback? onDemo;
  @override
  State<_Manual> createState() => _ManualState();
}

class _ManualState extends State<_Manual> {
  late String tab = widget.initial;
  final st = AppSettings.instance;

  static const _css = '''
    .manual-section{background:#fffcf2;border:1px solid #b39b62;border-radius:12px;padding:10px 12px;margin:0 0 10px 0}
  ''';

  String _html() {
    if (tab == 'trophies') return '';
    return st.manualHtml(tab);
  }

  Widget _trophies() {
    final done = st.unlocked;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${st.s('ach_progress')}  ${done.length}/${kAchievements.length}', style: const TextStyle(fontWeight: FontWeight.w900, color: _ink)),
      const SizedBox(height: 8),
      for (final a in kAchievements)
        Card(
          color: done.contains(a.$1) ? const Color(0xFFFFE9A8) : Colors.white70,
          child: ListTile(
            leading: Icon(done.contains(a.$1) ? Icons.emoji_events : Icons.lock_outline, color: done.contains(a.$1) ? const Color(0xFFB8860B) : Colors.black38),
            title: Text(st.achievement(a.$1)['title'].toString(), style: const TextStyle(fontWeight: FontWeight.w900, color: _ink)),
            subtitle: Text(st.achievement(a.$1)['desc'].toString()),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = <(String, String)>[('overview', st.s('tab_overview')), ('trophies', st.s('tab_trophies')), for (final g in kGames) (g.key, st.s('game_${g.key}'))];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 0),
        child: Row(children: [
          Expanded(child: Text(st.s('manual_title'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: _ink))),
          if (widget.onDemo != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onDemo!();
              },
              icon: const Icon(Icons.school_outlined, size: 18),
              label: Text(st.s('training_btn')),
            ),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              child: ChoiceChip(label: Text(t.$2), selected: tab == t.$1, onSelected: (_) => setState(() => tab = t.$1)),
            ),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: tab == 'trophies'
              ? _trophies()
              : DefaultTextStyle.merge(
                  style: const TextStyle(color: _ink, fontFamilyFallback: ['NotoSansTC']),
                  child: HtmlWidget(
                    '<style>$_css</style>${_html()}',
                    textStyle: const TextStyle(color: _ink, fontSize: 13, height: 1.5),
                    customStylesBuilder: (e) {
                      if (e.classes.contains('kbd-badge')) return {'background-color': '#ddd', 'padding': '0 4px', 'font-weight': '900'};
                      if (e.localName == 'th') return {'background-color': '#e6d3c0', 'font-weight': '900'};
                      if (e.localName == 'h3') return {'color': '#591c21', 'font-size': '15px'};
                      if (e.localName == 'table') return {'border': '1px solid #8c723b', 'border-collapse': 'collapse'};
                      if (e.localName == 'td' || e.localName == 'th') return {'border': '1px solid #b39b62', 'padding': '5px'};
                      return null;
                    },
                  ),
                ),
        ),
      ),
    ]);
  }
}

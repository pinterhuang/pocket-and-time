import 'bug_report_page.dart';
import 'social_strings.dart';
import 'package:flutter/material.dart';

import 'app_settings.dart';
import 'ads_service.dart';
import 'game_spec.dart';
import 'leaderboard_page.dart';
import 'manual_sheet.dart';
import 'profile_page.dart';
import 'remove_ads_sheet.dart';
import 'handheld_page.dart';
import 'tone_synth.dart';

/// Cartridge selection screen (top bar is reserved for the banner ad).
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.audio});
  final SoloudToneOutput audio;

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    return ListenableBuilder(listenable: st, builder: (context, _) => Scaffold(
      backgroundColor: const Color(0xFF141312),
      body: SafeArea(
        child: Column(children: [
          const TopBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 4),
            child: Row(children: [
              const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('POCKET & TIME', style: TextStyle(fontFamily: 'Orbitron', fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFFE9DCB4))))),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: 'Language', icon: const Icon(Icons.language, color: Color(0xFFE9DCB4)), initialValue: st.lang, onSelected: st.setLang,
                itemBuilder: (_) => [for (final l in kLanguages) PopupMenuItem(value: l.$1, child: Text(l.$2))],
              ),
              IconButton(tooltip: 'Leaderboard', color: const Color(0xFFE9DCB4), icon: const Icon(Icons.emoji_events_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LeaderboardPage()))),
              IconButton(tooltip: 'Profile', color: const Color(0xFFE9DCB4), icon: const Icon(Icons.person_outline), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilePage()))),
              IconButton(tooltip: tr('bug_title'), color: const Color(0xFFE9DCB4), icon: const Icon(Icons.bug_report_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BugReportPage()))),
              IconButton(tooltip: 'Remove Ads', color: const Color(0xFFE9DCB4), icon: const Icon(Icons.block), onPressed: () => showRemoveAds(context)),
              IconButton(tooltip: st.s('manual_btn'), color: const Color(0xFFE9DCB4), icon: const Icon(Icons.menu_book_outlined), onPressed: () => showManual(context)),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: kGames.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final g = kGames[i];
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HandheldPage(spec: g, audio: audio))),
                    child: Ink(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [g.shellLight, g.shellDark]),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: g.faceDark, width: 1.5),
                      ),
                      child: Row(children: [
                        Container(
                          width: 44, height: 44,
                          decoration: BoxDecoration(color: g.faceMid, borderRadius: BorderRadius.circular(10)),
                          child: Icon(g.icon, color: g.shellDark),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${g.num}. ${st.s('game_${g.key}')}', style: TextStyle(fontFamily: 'NotoSansTC', fontWeight: FontWeight.w900, fontSize: 18, color: g.faceLight)),
                            Text('${g.nameEn} · ${g.model}', style: TextStyle(fontFamily: 'Orbitron', fontWeight: FontWeight.w700, fontSize: 10, color: g.faceMid)),
                          ]),
                        ),
                        Icon(Icons.chevron_right, color: g.faceMid),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    ));
  }
}

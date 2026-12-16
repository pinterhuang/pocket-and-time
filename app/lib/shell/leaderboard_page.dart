import 'package:flutter/material.dart';

import 'api_client.dart';
import 'app_settings.dart';
import 'avatar.dart';
import 'game_spec.dart';
import 'social_strings.dart';

const _ink = Color(0xFFE9DCB4);

/// Per-game leaderboards: week / month / all-time × best score / total score.
class LeaderboardPage extends StatefulWidget {
  const LeaderboardPage({super.key, this.initialGame = 'cat'});
  final String initialGame;
  @override
  State<LeaderboardPage> createState() => _LeaderboardPageState();
}

class _LeaderboardPageState extends State<LeaderboardPage> {
  late String game = widget.initialGame;
  String period = 'week', metric = 'best';
  List<LbItem>? items;
  MyRank? mine;
  String? error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      items = null;
      mine = null;
      error = null;
    });
    final api = ApiClient.instance;
    try {
      await api.flush(); // make sure just-finished runs are counted
      final list = await api.leaderboard(game, period, metric);
      final me = await api.myRank(game, period, metric);
      if (seq != _seq || !mounted) return;
      setState(() {
        items = list;
        mine = me;
      });
    } on ApiException catch (e) {
      if (seq == _seq && mounted) setState(() => error = apiErrorText(e.code));
    }
  }

  void _pick(void Function() f) {
    f();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    final myId = ApiClient.instance.profile?.userId;
    return Scaffold(
      backgroundColor: const Color(0xFF141312),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141312), foregroundColor: _ink,
        title: Text(tr('leaderboard'), style: const TextStyle(fontFamily: 'NotoSansTC', fontWeight: FontWeight.w900)),
      ),
      body: Column(children: [
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            for (final g in kGames)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
                child: ChoiceChip(label: Text(st.s('game_${g.key}')), selected: game == g.key, onSelected: (_) => _pick(() => game = g.key)),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(children: [
            Expanded(
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [for (final p in ['week', 'month', 'all']) ButtonSegment(value: p, label: Text(tr(p)))],
                selected: {period}, onSelectionChanged: (v) => _pick(() => period = v.first),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [for (final m in ['best', 'total']) ButtonSegment(value: m, label: Text(tr(m)))],
            selected: {metric}, onSelectionChanged: (v) => _pick(() => metric = v.first),
          ),
        ),
        Expanded(
          child: error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(error!, style: const TextStyle(color: _ink)), TextButton(onPressed: _load, child: Text(tr('retry')))]))
              : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items!.isEmpty
                      ? Center(child: Text(tr('empty'), style: const TextStyle(color: Colors.white54)))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            itemCount: items!.length,
                            itemBuilder: (_, i) {
                              final it = items![i];
                              final me = it.userId == myId;
                              return ListTile(
                                tileColor: me ? const Color(0x33FFD43B) : null,
                                leading: SizedBox(
                                  width: 84,
                                  child: Row(children: [
                                    Container(
                                      width: 28, height: 28, alignment: Alignment.center,
                                      decoration: it.rank <= 3 ? BoxDecoration(shape: BoxShape.circle, color: [const Color(0xFFFFD43B), const Color(0xFFCED4DA), const Color(0xFFD9822B)][it.rank - 1]) : null,
                                      child: Text('${it.rank}', style: TextStyle(fontFamily: 'Orbitron', fontSize: 13, fontWeight: FontWeight.w900, color: it.rank <= 3 ? Colors.black87 : _ink)),
                                    ),
                                    const SizedBox(width: 8),
                                    AvatarView(it.avatarId, size: 40),
                                  ]),
                                ),
                                title: Text(it.nickname, style: const TextStyle(color: _ink, fontWeight: FontWeight.w700)),
                                trailing: Text('${it.value}', style: const TextStyle(fontFamily: 'Orbitron', color: Color(0xFFFFD43B), fontWeight: FontWeight.w900, fontSize: 18)),
                                onLongPress: me ? null : () => _report(it),
                              );
                            },
                          ),
                        ),
        ),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity, color: const Color(0xFF1E1D1B), padding: const EdgeInsets.all(12),
            child: Text(
              mine == null ? '' : '${tr('my_rank')}: ${mine!.rank == null ? tr('not_ranked') : '#${mine!.rank}  ·  ${mine!.value}'}'
                  '${ApiClient.instance.pending > 0 ? '   (${tr('pending')}: ${ApiClient.instance.pending})' : ''}',
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _report(LbItem it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('report')), content: Text(it.nickname),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('✕')), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('report')))],
      ),
    );
    if (ok != true) return;
    try {
      await ApiClient.instance.reportUser(it.userId, 'nickname');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('reported'))));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e.code))));
    }
  }
}

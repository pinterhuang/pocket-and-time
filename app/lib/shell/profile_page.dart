import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'avatar.dart';
import 'social_strings.dart';

/// Nickname + built-in random avatar editor.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final nick = TextEditingController();
  String avatar = 's0-c7-i0';
  bool loading = true, busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final p = await ApiClient.instance.ensureAccount();
      nick.text = p.nickname;
      avatar = p.avatarId;
      error = null;
    } on ApiException catch (e) {
      error = apiErrorText(e.code);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() async {
    final p = ApiClient.instance.profile;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ApiClient.instance.updateProfile(
        nickname: nick.text.trim() == p?.nickname ? null : nick.text.trim(),
        avatarId: avatar == p?.avatarId ? null : avatar,
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('saved'))));
    } on ApiException catch (e) {
      error = apiErrorText(e.code);
    }
    if (mounted) setState(() => busy = false);
  }

  String _transferError(ApiException e) => e.status == 429 ? tr('e_transfer_limited') : apiErrorText(e.code);

  Future<void> _makeCode() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final code = await ApiClient.instance.createTransferCode();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('transfer_make')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(code, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 2, fontFamily: 'Orbitron')),
            const SizedBox(height: 12),
            Text(tr('transfer_code_note')),
          ]),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('transfer_copied'))));
              },
              child: Text(tr('transfer_copy')),
            ),
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('cancel'))),
          ],
        ),
      );
    } on ApiException catch (e) {
      error = _transferError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _enterCode() async {
    final ctl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('transfer_enter')),
        content: TextField(
          controller: ctl, autofocus: true, textCapitalization: TextCapitalization.characters, maxLength: 11,
          style: const TextStyle(fontSize: 22, letterSpacing: 2, fontFamily: 'Orbitron'),
          decoration: InputDecoration(labelText: tr('transfer_code_label'), hintText: 'XXXXX-XXXXX'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(tr('transfer_apply'))),
        ],
      ),
    );
    if (code == null || code.isEmpty || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr('transfer_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('transfer_apply'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final p = await ApiClient.instance.claimTransferCode(code);
      nick.text = p.nickname;
      avatar = p.avatarId;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('transfer_done'))));
    } on ApiException catch (e) {
      error = _transferError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _deleteData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('delete_data')),
        content: Text(tr('delete_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white), onPressed: () => Navigator.pop(c, true), child: Text(tr('delete_data'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ApiClient.instance.deleteAccount();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(); // a fresh anonymous account is created only if the player uses online features again
      messenger.showSnackBar(SnackBar(content: Text(tr('delete_done'))));
      return;
    } on ApiException catch (e) {
      error = _transferError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFE9DCB4);
    return Scaffold(
      backgroundColor: const Color(0xFF141312),
      appBar: AppBar(backgroundColor: const Color(0xFF141312), foregroundColor: ink, title: Text(tr('profile'), style: const TextStyle(fontFamily: 'NotoSansTC', fontWeight: FontWeight.w900))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(24), children: [
              Center(child: AvatarView(avatar, size: 110)),
              const SizedBox(height: 12),
              Center(child: OutlinedButton.icon(onPressed: () => setState(() => avatar = randomAvatarId()), icon: const Icon(Icons.casino_outlined), label: Text(tr('reroll')))),
              const SizedBox(height: 24),
              TextField(
                controller: nick, maxLength: 16, style: const TextStyle(color: ink),
                decoration: InputDecoration(labelText: tr('nickname'), border: const OutlineInputBorder()),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText('${tr('player_id')}: ${ApiClient.instance.profile?.userId ?? '-'}', style: TextStyle(color: ink.withValues(alpha: .6), fontSize: 13)),
              ),
              if (error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
              FilledButton(onPressed: busy ? null : _save, child: Text(tr('save'))),
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 8),
              Text(tr('transfer_title'), style: const TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.w900, fontFamily: 'NotoSansTC')),
              const SizedBox(height: 8),
              Text(tr('transfer_intro'), style: TextStyle(color: ink.withValues(alpha: .7), height: 1.4)),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: busy ? null : _makeCode, icon: const Icon(Icons.phone_android), label: Text(tr('transfer_make'))),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: busy ? null : _enterCode, icon: const Icon(Icons.login), label: Text(tr('transfer_enter'))),
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : _deleteData,
                style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent, side: const BorderSide(color: Colors.redAccent)),
                icon: const Icon(Icons.delete_forever_outlined),
                label: Text(tr('delete_data')),
              ),
            ]),
    );
  }
}

import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api_client.dart';
import 'app_settings.dart';
import 'game_spec.dart';
import 'social_strings.dart';

const _ink = Color(0xFFE9DCB4);
const _noto = 'NotoSansTC';
const kAppVersion = '1.0.0';

/// In-app problem report: text + up to 3 screenshots picked from the photo library.
class BugReportPage extends StatefulWidget {
  const BugReportPage({super.key});
  @override
  State<BugReportPage> createState() => _BugReportPageState();
}

class _BugReportPageState extends State<BugReportPage> {
  final _msg = TextEditingController();
  final _contact = TextEditingController();
  final List<Uint8List> _shots = [];
  String _game = '';
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    if (_shots.length >= 3) return;
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, maxHeight: 1280, imageQuality: 70);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (b.length > 850000) {
      setState(() => _error = tr('e_invalid_screenshot'));
      return;
    }
    setState(() {
      _shots.add(b);
      _error = null;
    });
  }

  static String _platform() {
    final t = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    return t.length > 100 ? t.substring(0, 100) : t;
  }

  Future<void> _send() async {
    if (_msg.text.trim().length < 5) {
      setState(() => _error = tr('e_invalid_message'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance.submitBug(
        message: _msg.text.trim(), contact: _contact.text.trim(), game: _game, appVer: kAppVersion,
        platform: _platform(),
        lang: AppSettings.instance.lang, screenshots: _shots,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('bug_sent'))));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() {
        _busy = false;
        _error = apiErrorText(e.code);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    const lbl = TextStyle(color: _ink, fontFamily: _noto);
    return Scaffold(
      backgroundColor: const Color(0xFF141312),
      appBar: AppBar(backgroundColor: const Color(0xFF141312), foregroundColor: _ink, title: Text(tr('bug_title'), style: const TextStyle(fontFamily: _noto, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        DropdownButtonFormField<String>(
          initialValue: _game, dropdownColor: const Color(0xFF1E1D1B), style: lbl,
          decoration: InputDecoration(labelText: tr('bug_game'), border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: '', child: Text(tr('bug_none'))),
            for (final g in kGames) DropdownMenuItem(value: g.key, child: Text('${g.num}. ${st.s('game_${g.key}')}')),
          ],
          onChanged: (v) => setState(() => _game = v ?? ''),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _msg, maxLines: 7, minLines: 5, maxLength: 2000, style: lbl,
          decoration: InputDecoration(hintText: tr('bug_hint'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 4),
        TextField(controller: _contact, maxLength: 100, keyboardType: TextInputType.emailAddress, style: lbl, decoration: InputDecoration(labelText: tr('bug_contact'), border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _shots.length; i++)
            Stack(children: [
              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(_shots[i], width: 96, height: 96, fit: BoxFit.cover)),
              Positioned(right: 0, top: 0, child: GestureDetector(
                onTap: () => setState(() => _shots.removeAt(i)),
                child: const CircleAvatar(radius: 11, backgroundColor: Colors.black87, child: Icon(Icons.close, size: 14, color: Colors.white)),
              )),
            ]),
          if (_shots.length < 3)
            InkWell(
              onTap: _pick,
              child: Container(
                width: 96, height: 96, alignment: Alignment.center, padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(border: Border.all(color: _ink.withValues(alpha: .4)), borderRadius: BorderRadius.circular(8)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.add_photo_alternate_outlined, color: _ink),
                  Text(tr('bug_add_shot'), textAlign: TextAlign.center, style: TextStyle(color: _ink.withValues(alpha: .7), fontSize: 10, fontFamily: _noto)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Text(tr('bug_privacy'), style: TextStyle(color: _ink.withValues(alpha: .6), fontSize: 12, fontFamily: _noto)),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontFamily: _noto))),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('bug_send'), style: const TextStyle(fontFamily: _noto)),
        ),
      ]),
    );
  }
}

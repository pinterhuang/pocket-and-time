import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kLanguages = [
  ('zh-Hant', '繁體中文'),
  ('en', 'English'),
  ('ja', '日本語'),
  ('ko', '한국어'),
  ('fr', 'Français'),
  ('it', 'Italiano'),
];

/// Global user settings (language, haptics, landscape rotation) + the ported I18N tables.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs, this._i18n, this.lang, this.haptics, this.rotated);
  static late AppSettings instance;

  final SharedPreferences _prefs;
  final Map<String, dynamic> _i18n;
  String lang;
  bool haptics;
  bool rotated;

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonDecode(await rootBundle.loadString('assets/i18n.json')) as Map<String, dynamic>;
    // Saved choice wins; otherwise follow the system language (not persisted, so it keeps tracking it).
    var lang = prefs.getString('gw_lang') ?? systemLang();
    if (!raw.containsKey(lang)) lang = 'zh-Hant';
    return instance = AppSettings._(prefs, raw, lang, prefs.getBool('gw_haptics_enabled') ?? true, prefs.getBool('gw_rotated') ?? true);
  }

  /// Maps the device's preferred locales to a supported language code (any Chinese -> zh-Hant, unsupported -> en).
  @visibleForTesting
  static String systemLang([List<Locale>? locales]) {
    for (final l in locales ?? PlatformDispatcher.instance.locales) {
      switch (l.languageCode) {
        case 'zh':
          return 'zh-Hant';
        case 'en' || 'ja' || 'ko' || 'fr' || 'it':
          return l.languageCode;
      }
    }
    return 'en';
  }

  Map<String, dynamic> get _t => _i18n[lang] as Map<String, dynamic>;

  /// Plain string table entry (falls back to zh-Hant, then the key).
  String s(String key) => (_t[key] ?? (_i18n['zh-Hant'] as Map)[key] ?? key).toString();

  String manualHtml(String tab) {
    if (tab == 'overview') return s('overview_html');
    return ((_t['manuals'] as Map?)?[tab] ?? ((_i18n['zh-Hant'] as Map)['manuals'] as Map)[tab] ?? '').toString();
  }

  Map<String, dynamic> achievement(String id) => ((_t['ach'] as Map?)?[id] as Map?)?.cast<String, dynamic>() ?? {'title': id, 'desc': ''};

  void setLang(String v) {
    lang = v;
    _prefs.setString('gw_lang', v);
    notifyListeners();
  }

  void toggleHaptics() {
    haptics = !haptics;
    _prefs.setBool('gw_haptics_enabled', haptics);
    notifyListeners();
  }

  void toggleRotated() {
    rotated = !rotated;
    _prefs.setBool('gw_rotated', rotated);
    notifyListeners();
  }

  Map<String, dynamic> get _unlockedMap => jsonDecode(_prefs.getString('gw_achievements_v1') ?? '{}') as Map<String, dynamic>;
  Set<String> get unlocked => _unlockedMap.keys.toSet();

  /// Unlock time (ms since epoch) per achievement id, for syncing.
  Map<String, int> get unlockedTimes => {for (final e in _unlockedMap.entries) e.key: (e.value as num).toInt()};

  /// Called after a new unlock so the server copy can be updated (wired up in main).
  VoidCallback? onUnlockedChanged;

  /// Union with the server's set (earliest time wins); silent, no toast.
  void mergeRemote(Map<String, dynamic> remote) {
    final m = _unlockedMap;
    var changed = false;
    final valid = {for (final a in kAchievements) a.$1};
    remote.forEach((id, v) {
      if (!valid.contains(id) || v is! num) return;
      final cur = m[id] as num?;
      if (cur == null || v < cur) {
        m[id] = v.toInt();
        changed = true;
      }
    });
    if (!changed) return;
    _prefs.setString('gw_achievements_v1', jsonEncode(m));
    notifyListeners();
  }

  /// Id of the achievement whose toast is showing (null when hidden).
  final ValueNotifier<String?> toast = ValueNotifier(null);
  Timer? _toastTimer;

  /// Mirrors the original host: unlock once, persist, show a toast for ~3.2 s.
  bool unlock(String id) {
    final m = _unlockedMap;
    if (m.containsKey(id)) return false;
    m[id] = DateTime.now().millisecondsSinceEpoch;
    _prefs.setString('gw_achievements_v1', jsonEncode(m));
    if (haptics) HapticFeedback.mediumImpact();
    toast.value = id;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 3200), () => toast.value = null);
    notifyListeners();
    onUnlockedChanged?.call();
    return true;
  }

  /// Same rules as the SCORE handler in index.html.
  void onScore(String game, Map<String, Object?> p) {
    final score = (p['score'] as num?) ?? 0;
    bool f(String k) => p[k] == true;
    switch (game) {
      case 'cat':
        if (score >= 100) unlock('cat_100');
        if (f('golden')) unlock('cat_gold');
      case 'chef':
        if (score >= 150) unlock('chef_150');
        if (f('sear')) unlock('chef_sear');
      case 'fire':
        if (score >= 150) unlock('fire_150');
        if (f('cat_rescue')) unlock('fire_cat');
      case 'diver':
        if (score >= 150) unlock('diver_150');
        if (f('full_bag')) unlock('diver_full');
      case 'astro':
        if (score >= 150) unlock('astro_150');
        if (f('magnet_pull')) unlock('astro_magnet');
      case 'fortress':
        if (f('wave_clear')) unlock('fortress_wave');
        if (f('deflect')) unlock('fortress_deflect');
      case 'maze':
        if (f('chest')) unlock('maze_chest');
        if (f('seal_ghost')) unlock('maze_seal');
      case 'boxing':
        if (f('ko')) unlock('boxing_ko');
        if (f('uppercut')) unlock('boxing_upper');
    }
  }
}

const kAchievements = [
  ('cat_100', 'cat'), ('cat_gold', 'cat'), ('chef_150', 'chef'), ('chef_sear', 'chef'),
  ('fire_150', 'fire'), ('fire_cat', 'fire'), ('diver_150', 'diver'), ('diver_full', 'diver'),
  ('astro_150', 'astro'), ('astro_magnet', 'astro'), ('fortress_wave', 'fortress'), ('fortress_deflect', 'fortress'),
  ('maze_chest', 'maze'), ('maze_seal', 'maze'), ('boxing_ko', 'boxing'), ('boxing_upper', 'boxing'),
];

import 'package:flutter/material.dart';

import 'ads_service.dart';
import 'app_settings.dart';

const _t = {
  'title': {'zh-Hant': '移除廣告', 'en': 'Remove Ads', 'ja': '広告を削除', 'ko': '광고 제거', 'fr': 'Supprimer les pubs', 'it': 'Rimuovi pubblicità'},
  'desc': {
    'zh-Hant': '一次付費，永久移除橫幅廣告（NT\$30 / US\$1）。',
    'en': 'One-time purchase removes banner ads forever (about US\$1).',
    'ja': '一度の購入でバナー広告をずっと非表示にします（約 US\$1）。',
    'ko': '한 번 결제로 배너 광고를 영구 제거합니다 (약 US\$1).',
    'fr': 'Achat unique : supprime définitivement les bannières (env. 1 US\$).',
    'it': 'Acquisto unico: rimuove i banner per sempre (circa 1 US\$).',
  },
  'buy': {'zh-Hant': '購買', 'en': 'Buy', 'ja': '購入', 'ko': '구매', 'fr': 'Acheter', 'it': 'Acquista'},
  'restore': {'zh-Hant': '還原購買', 'en': 'Restore purchase', 'ja': '購入を復元', 'ko': '구매 복원', 'fr': 'Restaurer', 'it': 'Ripristina'},
  'done': {'zh-Hant': '已移除廣告，感謝支持！', 'en': 'Ads removed. Thank you!', 'ja': '広告を削除しました。ありがとう！', 'ko': '광고가 제거되었습니다. 감사합니다!', 'fr': 'Pubs supprimées. Merci !', 'it': 'Pubblicità rimossa. Grazie!'},
  'unavail': {'zh-Hant': '商店尚未就緒', 'en': 'Store not available yet', 'ja': 'ストアを利用できません', 'ko': '스토어를 사용할 수 없습니다', 'fr': 'Boutique indisponible', 'it': 'Store non disponibile'},
};

String _s(String k) => _t[k]![AppSettings.instance.lang] ?? _t[k]!['en']!;

Future<void> showRemoveAds(BuildContext context) => showModalBottomSheet<void>(
      context: context, backgroundColor: const Color(0xFFF4E7C5),
      builder: (_) => const _Sheet(),
    );

class _Sheet extends StatelessWidget {
  const _Sheet();
  @override
  Widget build(BuildContext context) {
    final ads = AdsService.instance;
    return ListenableBuilder(
      listenable: ads,
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_s('title'), style: const TextStyle(fontFamily: 'NotoSansTC', fontWeight: FontWeight.w900, fontSize: 20, color: Color(0xFF261B0E))),
            const SizedBox(height: 8),
            Text(ads.adsRemoved ? _s('done') : _s('desc'), style: const TextStyle(color: Color(0xFF261B0E))),
            const SizedBox(height: 16),
            if (!ads.adsRemoved) ...[
              FilledButton(
                onPressed: ads.busy ? null : () => _run(context, ads.buy),
                child: Text(ads.storeReady ? '${_s('buy')}  ${ads.price ?? ''}' : _s('unavail')),
              ),
              TextButton(onPressed: ads.busy ? null : () => _run(context, ads.restore), child: Text(_s('restore'))),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<String?> Function() fn) async {
    final err = await fn();
    if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }
}

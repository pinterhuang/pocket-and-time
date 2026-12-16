import 'dart:async';
import 'dart:io';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Ads + "remove ads" entitlement. Uses the official in_app_purchase plugin; the store (Apple/Google) is the source of truth
/// and the entitlement is cached locally so ads stay off when offline.
class AdsService extends ChangeNotifier {
  AdsService._(this._prefs, this.adsRemoved);
  static late AdsService instance;

  final SharedPreferences _prefs;
  bool adsRemoved;
  bool storeReady = false;
  String? price; // localized price string from the store
  ProductDetails? _product;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool busy = false;
  bool _adsStarted = false;

  bool get canShowAds => !adsRemoved && _adsStarted;

  static Future<AdsService> init() async {
    final prefs = await SharedPreferences.getInstance();
    final s = instance = AdsService._(prefs, prefs.getBool('ads_removed') ?? false);
    // Fire and forget: never block app start on ad / store SDKs.
    s._startStore();
    s._startAds();
    return s;
  }

  /// iOS App Tracking Transparency prompt; ad requests start after the user answers
  /// (a "deny" still gets non-personalised ads).
  Future<void> _askTracking() async {
    if (!Platform.isIOS) return;
    try {
      var st = await AppTrackingTransparency.trackingAuthorizationStatus;
      if (st == TrackingStatus.notDetermined) {
        // The system dialog is only shown while the app is active; give the first frame time to settle.
        await Future<void>.delayed(const Duration(milliseconds: 800));
        st = await AppTrackingTransparency.requestTrackingAuthorization();
      }
    } catch (e) {
      debugPrint('ATT request failed: $e');
    }
  }

  Future<void> _startAds() async {
    if (adsRemoved || !(Platform.isIOS || Platform.isAndroid)) return;
    try {
      // GDPR/UMP consent first (no-op outside regulated regions).
      final done = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
          done.complete();
        },
        (_) => done.complete(),
      );
      await done.future;
      await _askTracking();
      if (await ConsentInformation.instance.canRequestAds()) {
        await MobileAds.instance.initialize();
        _adsStarted = true;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('ads init failed: $e');
    }
  }

  Future<void> _startStore() async {
    if (!(Platform.isIOS || Platform.isAndroid)) return;
    try {
      final iap = InAppPurchase.instance;
      _sub?.cancel();
      _sub = iap.purchaseStream.listen(_onPurchases, onError: (Object e) => debugPrint('purchase stream: $e'));
      if (!await iap.isAvailable()) return;
      final res = await iap.queryProductDetails({AppConfig.removeAdsProductId});
      _product = res.productDetails.firstOrNull;
      price = _product?.price;
      storeReady = _product != null;
      notifyListeners();
      // Silent restore so a reinstall / new device picks up an existing purchase without user action.
      if (!adsRemoved) await iap.restorePurchases();
    } catch (e) {
      debugPrint('store init failed: $e');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != AppConfig.removeAdsProductId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _setRemoved(true);
        case PurchaseStatus.error:
        case PurchaseStatus.canceled:
        case PurchaseStatus.pending:
          break;
      }
      // Must be acknowledged/finished or Google refunds after 3 days and Apple keeps re-delivering it.
      if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
      if (p.status != PurchaseStatus.pending) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void _setRemoved(bool v) {
    if (v == adsRemoved) return;
    adsRemoved = v;
    _prefs.setBool('ads_removed', v);
    notifyListeners();
  }

  /// Returns null when the purchase flow was started (the result arrives via the purchase stream), or a short error message.
  Future<String?> buy() async {
    if (_product == null) return 'store unavailable';
    busy = true;
    notifyListeners();
    try {
      final started = await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: _product!));
      if (!started) busy = false;
      return null;
    } catch (e) {
      busy = false;
      return e.toString();
    } finally {
      notifyListeners();
    }
  }

  Future<String?> restore() async {
    if (!storeReady) return 'store unavailable';
    busy = true;
    notifyListeners();
    try {
      await InAppPurchase.instance.restorePurchases();
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}

/// Banner slot for the top bar. Collapses to nothing when ads are removed or unavailable.
class TopBanner extends StatefulWidget {
  const TopBanner({super.key});
  @override
  State<TopBanner> createState() => _TopBannerState();
}

class _TopBannerState extends State<TopBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AdsService.instance.addListener(_onService);
    _maybeLoad();
  }

  void _onService() {
    _maybeLoad();
    if (mounted) setState(() {});
  }

  void _maybeLoad() {
    final s = AdsService.instance;
    if (!mounted) return;
    if (!s.canShowAds) {
      if (_ad != null) {
        _ad!.dispose();
        _ad = null;
        _loaded = false;
        setState(() {});
      }
      return;
    }
    if (_ad != null) return;
    _ad = BannerAd(
      adUnitId: Platform.isIOS ? AppConfig.adBannerIos : AppConfig.adBannerAndroid,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) => mounted ? setState(() => _loaded = true) : null,
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          _ad = null;
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    AdsService.instance.removeListener(_onService);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reserve the slot until ads are removed so the layout below never jumps when the ad loads.
    if (AdsService.instance.adsRemoved) return const SizedBox.shrink();
    return Container(
      height: 50, width: double.infinity, color: const Color(0xFF1E1D1B), alignment: Alignment.center,
      child: _loaded && _ad != null ? SizedBox(width: _ad!.size.width.toDouble(), height: _ad!.size.height.toDouble(), child: AdWidget(ad: _ad!)) : null,
    );
  }
}

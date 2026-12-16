import 'dart:async';
import 'dart:io';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Ads + "remove ads" entitlement. The entitlement is cached locally and refreshed from RevenueCat.
class AdsService extends ChangeNotifier {
  AdsService._(this._prefs, this.adsRemoved);
  static late AdsService instance;

  final SharedPreferences _prefs;
  bool adsRemoved;
  bool storeReady = false;
  String? price; // localized price string from the store
  Package? _package;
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
    final key = Platform.isIOS ? AppConfig.rcKeyIos : (Platform.isAndroid ? AppConfig.rcKeyAndroid : '');
    if (key.isEmpty) return; // store not configured yet
    try {
      await Purchases.configure(PurchasesConfiguration(key));
      Purchases.addCustomerInfoUpdateListener(_apply);
      _apply(await Purchases.getCustomerInfo());
      final offerings = await Purchases.getOfferings();
      _package = offerings.current?.availablePackages.firstOrNull;
      price = _package?.storeProduct.priceString;
      storeReady = _package != null;
      notifyListeners();
    } catch (e) {
      debugPrint('store init failed: $e');
    }
  }

  void _apply(CustomerInfo info) {
    final active = info.entitlements.active.containsKey(AppConfig.removeAdsEntitlement);
    if (active != adsRemoved) {
      adsRemoved = active;
      _prefs.setBool('ads_removed', active);
      notifyListeners();
    }
  }

  /// Returns null on success, or a short error message.
  Future<String?> buy() async {
    if (_package == null) return 'store unavailable';
    busy = true;
    notifyListeners();
    try {
      _apply((await Purchases.purchase(PurchaseParams.package(_package!))).customerInfo);
      return null;
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      return code == PurchasesErrorCode.purchaseCancelledError ? null : (e.message ?? 'purchase failed');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> restore() async {
    if (!storeReady) return 'store unavailable';
    busy = true;
    notifyListeners();
    try {
      _apply(await Purchases.restorePurchases());
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'restore failed';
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

/// Release-time configuration. Defaults are Google's public TEST ids / empty keys so debug builds are safe.
class AppConfig {
  // AdMob banner unit ids (test units). Replace with real units before release.
  // Release builds use the real AdMob units; debug/profile always use Google's test units (no invalid traffic).
  static const adBannerIos = String.fromEnvironment('ADMOB_BANNER_IOS', defaultValue: bool.fromEnvironment('dart.vm.product') ? 'ca-app-pub-2798162236413648/9729357109' : 'ca-app-pub-3940256099942544/2435281174');
  static const adBannerAndroid = String.fromEnvironment('ADMOB_BANNER_ANDROID', defaultValue: bool.fromEnvironment('dart.vm.product') ? 'ca-app-pub-2798162236413648/9863274389' : 'ca-app-pub-3940256099942544/6300978111');

  // Game Center backend (https://gamecenter.bancheng.tech). Release builds talk to production; debug/profile builds default to a
  // local dev server so test runs never write to the live leaderboards. Override with --dart-define=API_BASE=https://host.
  static const apiBase = String.fromEnvironment('API_BASE', defaultValue: bool.fromEnvironment('dart.vm.product') ? 'https://gamecenter.bancheng.tech' : 'http://127.0.0.1:3120');

  /// This app's id in the Game Center registry (backend/registry/pocket-time.json).
  static const appId = 'pocket-time';

  /// Every game in this app has a single leaderboard called `main` (both play modes share it).
  static const board = 'main';

  // RevenueCat public SDK keys (empty = store disabled). Pass with --dart-define.
  static const rcKeyIos = String.fromEnvironment('RC_KEY_IOS');
  static const rcKeyAndroid = String.fromEnvironment('RC_KEY_ANDROID');

  /// Entitlement id configured in RevenueCat for the one-time "remove ads" product (NT$30 / US$1).
  static const removeAdsEntitlement = 'remove_ads';
}

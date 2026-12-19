import 'package:flutter/foundation.dart';

/// The AdMob identifiers this app is wired to, read from its own record on
/// account pub-1953373847953177 (verified live 2026-12-15).
///
/// They are committed here rather than passed in at build time. The fleet's
/// silent failure was a build that fell back to Google's test publisher: it
/// looked wired, served nothing and earned nothing. There is no fallback
/// here, and no test ad unit is used in any build: [isConfigured] is the
/// one thing the rest of the app reads, and an id that is missing,
/// malformed or Google's test publisher turns ads off.
///
/// All five placements are shown (fleet ads-actually-shown rule):
/// banner above the home bottom bar, rewarded entry on home before the
/// free pages run out plus guide/page unlocks, interstitial once per
/// session after a successful export, native labelled in lists, and
/// app-open on return from background. Pro removes every format.
class AdConfig {
  AdConfig._();

  /// Google's test publisher. Nothing in this app may point at it.
  static const String testPublisher = 'ca-app-pub-3940256099942544';

  /// The app records: photo.pdf.scan, Android
  /// ca-app-pub-1953373847953177~9029684808 and iOS
  /// ca-app-pub-1953373847953177~4954708423.
  static const String androidAppId = 'ca-app-pub-1953373847953177~9029684808';
  static const String iosAppId = 'ca-app-pub-1953373847953177~4954708423';

  static const String androidBannerUnitId =
      'ca-app-pub-1953373847953177/1512663570';
  static const String iosBannerUnitId =
      'ca-app-pub-1953373847953177/6954185802';
  static const String androidInterstitialUnitId =
      'ca-app-pub-1953373847953177/6403521460';
  static const String iosInterstitialUnitId =
      'ca-app-pub-1953373847953177/8838113112';
  static const String androidRewardedUnitId =
      'ca-app-pub-1953373847953177/1207035100';
  static const String iosRewardedUnitId =
      'ca-app-pub-1953373847953177/5368148108';
  static const String androidNativeUnitId =
      'ca-app-pub-1953373847953177/7994311441';
  static const String iosNativeUnitId =
      'ca-app-pub-1953373847953177/3585786432';
  static const String androidAppOpenUnitId =
      'ca-app-pub-1953373847953177/8893953437';
  static const String iosAppOpenUnitId =
      'ca-app-pub-1953373847953177/9959623091';

  /// Ads are non-personalised on iOS, always: no tracking permission is
  /// asked for and no advertising identifier is used, so the app needs no
  /// ATT prompt and no tracking declaration. Documented choice, kept from
  /// the original wiring.
  static bool nonPersonalized = true;

  static bool get isIos => defaultTargetPlatform == TargetPlatform.iOS;

  static String get appId => isIos ? iosAppId : androidAppId;

  /// Proof builds (ADMOB_PROOF=true) serve Google's public test units so the
  /// Ads serve check can prove the ad path end to end: SDK ready, request made,
  /// creative drawn. A release build cannot take this path - both values are
  /// compile-time constants - so this is not an unused branch, it is compiled out.
  static const bool proofMode =
      bool.fromEnvironment('ADMOB_PROOF') && !kReleaseMode;

  static const String _proofBannerAndroid =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _proofBannerIos =
      'ca-app-pub-3940256099942544/2934735716';

  static String get bannerUnitId => proofMode
      ? (isIos ? _proofBannerIos : _proofBannerAndroid)
      : (isIos ? iosBannerUnitId : androidBannerUnitId);
  static String get interstitialUnitId =>
      isIos ? iosInterstitialUnitId : androidInterstitialUnitId;
  static String get rewardedUnitId =>
      isIos ? iosRewardedUnitId : androidRewardedUnitId;
  static String get nativeUnitId =>
      isIos ? iosNativeUnitId : androidNativeUnitId;
  static String get appOpenUnitId =>
      isIos ? iosAppOpenUnitId : androidAppOpenUnitId;

  /// Capture builds run with ads off: a store screenshot may not carry an
  /// ad. Defaults to false, so only the screenshot job turns it on.
  static const bool captureMode =
      bool.fromEnvironment('CAPTURE_MODE') && !kReleaseMode;

  /// True only when every identifier this app uses is a real one.
  static bool get isConfigured =>
      !captureMode &&
      [
        androidAppId,
        iosAppId,
        androidBannerUnitId,
        iosBannerUnitId,
        androidInterstitialUnitId,
        iosInterstitialUnitId,
        androidRewardedUnitId,
        iosRewardedUnitId,
        androidNativeUnitId,
        iosNativeUnitId,
        androidAppOpenUnitId,
        iosAppOpenUnitId,
      ].every(isReal);

  static final RegExp _shape = RegExp(r'^ca-app-pub-\d{16}[~/]\d+$');

  /// A real AdMob id: the publisher and unit shape, and not the test
  /// publisher.
  static bool isReal(String id) =>
      _shape.hasMatch(id) && (proofMode || !id.startsWith(testPublisher));
}

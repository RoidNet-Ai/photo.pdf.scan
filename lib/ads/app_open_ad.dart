import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ads_init.dart';

/// App-open ad on return from background only: never on cold launch,
/// never for Pro, at most once every few minutes, and never while the
/// user is mid-task (the caller passes [allowed]).
class AppOpenAds {
  AppOpenAds._();

  static AppOpenAd? _ad;
  static bool _loading = false;
  static bool _showing = false;
  static DateTime? _lastShown;
  static DateTime? _backgroundedAt;

  /// First backgrounding wins: paused+hidden both fire, and a late
  /// hidden event must not reset the stay timer just before resume
  /// (release-emulator proof showed short-background skips after a
  /// real 10s background stay).
  static void noteBackgrounded() => _backgroundedAt ??= DateTime.now();

  static Future<void> preload() async {
    if (_ad != null || _loading || kIsWeb || !AdConfig.isConfigured) return;
    if (!AdsInit.adsReady.value) return;
    _loading = true;
    try {
      await AppOpenAd.load(
        adUnitId: AdConfig.appOpenUnitId,
        request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalized),
        adLoadCallback: AppOpenAdLoadCallback(
          onAdLoaded: (ad) {
            _ad = ad;
            _loading = false;
            debugPrint('${AdsInit.logTag}: app-open loaded');
          },
          onAdFailedToLoad: (error) {
            _loading = false;
            debugPrint(
              '${AdsInit.logTag}: app-open load failed '
              '${error.code} ${error.message}',
            );
          },
        ),
      );
    } catch (e) {
      _loading = false;
      debugPrint('${AdsInit.logTag}: app-open threw $e');
    }
  }

  /// Call on resume. Shows only after a real background stay.
  static void maybeShowOnResume({required bool pro, required bool allowed}) {
    final bg = _backgroundedAt;
    _backgroundedAt = null;
    if (pro || !allowed || _showing || kIsWeb) {
      debugPrint(
        '${AdsInit.logTag}: app-open skipped pro=$pro allowed=$allowed '
        'showing=$_showing',
      );
      return;
    }
    if (bg == null || DateTime.now().difference(bg).inSeconds < 5) {
      debugPrint('${AdsInit.logTag}: app-open skipped short-background');
      return;
    }
    final last = _lastShown;
    if (last != null && DateTime.now().difference(last).inMinutes < 4) {
      return;
    }
    final ad = _ad;
    if (ad == null) {
      debugPrint('${AdsInit.logTag}: app-open skipped not-loaded');
      preload();
      return;
    }
    _ad = null;
    _showing = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        _lastShown = DateTime.now();
        debugPrint('${AdsInit.logTag}: app-open shown');
      },
      onAdDismissedFullScreenContent: (ad) {
        _showing = false;
        ad.dispose();
        preload();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        _showing = false;
        debugPrint(
          '${AdsInit.logTag}: app-open show failed '
          '${error.code} ${error.message}',
        );
        ad.dispose();
        preload();
      },
    );
    ad.show();
  }
}

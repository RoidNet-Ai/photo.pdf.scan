import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ads_init.dart';

/// One interstitial after a successful export, capped at once per app
/// session and never for Pro users. Never throws and never blocks the
/// export result: no consent, no fill or no network simply shows nothing.
///
/// The ad is preloaded as soon as ads are ready (fleet
/// ads-actually-shown rule): loading only at export time meant the
/// format often never appeared in a short session.
class InterstitialAds {
  InterstitialAds._();

  static bool _shownThisSession = false;
  static InterstitialAd? _preloaded;
  static bool _loading = false;

  @visibleForTesting
  static void debugReset() => _shownThisSession = false;

  static bool get shownThisSession => _shownThisSession;

  static Future<void> preload() async {
    if (_preloaded != null ||
        _loading ||
        _shownThisSession ||
        kIsWeb ||
        !AdConfig.isConfigured) {
      return;
    }
    if (!AdsInit.adsReady.value) return;
    _loading = true;
    try {
      await InterstitialAd.load(
        adUnitId: AdConfig.interstitialUnitId,
        request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalized),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _preloaded = ad;
            _loading = false;
            debugPrint('${AdsInit.logTag}: interstitial loaded');
          },
          onAdFailedToLoad: (error) {
            _loading = false;
            debugPrint(
              '${AdsInit.logTag}: interstitial load failed '
              '${error.code} ${error.message}',
            );
          },
        ),
      );
    } catch (e) {
      _loading = false;
      debugPrint('${AdsInit.logTag}: interstitial threw $e');
    }
  }

  static Future<void> maybeShowAfterExport({required bool pro}) async {
    if (pro || _shownThisSession || kIsWeb || !AdConfig.isConfigured) {
      return;
    }
    if (!AdsInit.adsReady.value) return;
    _shownThisSession = true;
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    void show(InterstitialAd ad) {
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) =>
            debugPrint('${AdsInit.logTag}: interstitial shown'),
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          finish();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          debugPrint(
            '${AdsInit.logTag}: interstitial show failed '
            '${error.code} ${error.message}',
          );
          ad.dispose();
          finish();
        },
      );
      ad.show();
    }

    final preloaded = _preloaded;
    _preloaded = null;
    if (preloaded != null) {
      show(preloaded);
    } else {
      try {
        await InterstitialAd.load(
          adUnitId: AdConfig.interstitialUnitId,
          request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalized),
          adLoadCallback: InterstitialAdLoadCallback(
            onAdLoaded: (ad) {
              debugPrint('${AdsInit.logTag}: interstitial loaded');
              show(ad);
            },
            onAdFailedToLoad: (error) {
              debugPrint(
                '${AdsInit.logTag}: interstitial load failed '
                '${error.code} ${error.message}',
              );
              finish();
            },
          ),
        );
      } catch (e) {
        debugPrint('${AdsInit.logTag}: interstitial threw $e');
        finish();
      }
    }
    // The export already succeeded; never hold the screen hostage to an ad.
    await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
  }
}

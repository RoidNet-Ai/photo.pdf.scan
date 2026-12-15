import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ads_init.dart';

/// One interstitial after a successful export, capped at once per app
/// session and never for Pro users. Never throws and never blocks the
/// export result: no consent, no fill or no network simply shows nothing.
class InterstitialAds {
  InterstitialAds._();

  static bool _shownThisSession = false;

  @visibleForTesting
  static void debugReset() => _shownThisSession = false;

  static bool get shownThisSession => _shownThisSession;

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

    try {
      await InterstitialAd.load(
        adUnitId: AdConfig.interstitialUnitId,
        request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalized),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            debugPrint('${AdsInit.logTag}: interstitial loaded');
            ad.fullScreenContentCallback = FullScreenContentCallback(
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
    // The export already succeeded; never hold the screen hostage to an ad.
    await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
  }
}

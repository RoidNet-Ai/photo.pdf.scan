import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ads_init.dart';

/// Shows one rewarded ad and resolves true only when the reward was
/// earned. Never throws: no consent, no fill, no network or a dismissed
/// ad all resolve false, and nothing is unlocked. The user always asks
/// first (a tap on the unlock button); this is never auto-launched.
typedef RewardedAdRunner = Future<bool> Function();

/// Overridden with a fake in tests so the unlock path can run without
/// the ads SDK.
final rewardedAdRunnerProvider = Provider<RewardedAdRunner>(
  (ref) => RewardedAds.show,
);

class RewardedAds {
  RewardedAds._();

  static Future<bool> show() async {
    if (kIsWeb || !AdConfig.isConfigured) return false;
    if (!AdsInit.adsReady.value) {
      // Consent/init may still be running at first tap; give it a short
      // window, then fail closed rather than hanging the sheet.
      try {
        await AdsInit.whenReady().timeout(const Duration(seconds: 10));
      } catch (_) {
        return false;
      }
      if (!AdsInit.adsReady.value) return false;
    }
    final done = Completer<bool>();
    var earned = false;
    void finish(bool value) {
      if (!done.isCompleted) done.complete(value);
    }

    try {
      await RewardedAd.load(
        adUnitId: AdConfig.rewardedUnitId,
        request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalized),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            debugPrint('${AdsInit.logTag}: rewarded loaded');
            ad.fullScreenContentCallback = FullScreenContentCallback(
              onAdDismissedFullScreenContent: (ad) {
                ad.dispose();
                finish(earned);
              },
              onAdFailedToShowFullScreenContent: (ad, error) {
                debugPrint(
                  '${AdsInit.logTag}: rewarded show failed '
                  '${error.code} ${error.message}',
                );
                ad.dispose();
                finish(false);
              },
            );
            ad.show(
              onUserEarnedReward: (_, _) {
                earned = true;
              },
            );
          },
          onAdFailedToLoad: (error) {
            debugPrint(
              '${AdsInit.logTag}: rewarded load failed '
              '${error.code} ${error.message}',
            );
            finish(false);
          },
        ),
      );
    } catch (e) {
      debugPrint('${AdsInit.logTag}: rewarded threw $e');
      finish(false);
    }
    return done.future;
  }
}

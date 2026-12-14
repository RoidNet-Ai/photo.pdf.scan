import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';

/// How far the ads path got. It ends in exactly one of these, and the app only
/// shows an ad in [ready].
enum AdsState { unconfigured, consentFailed, consentDenied, initFailed, ready }

/// Consent, then the ads SDK, awaited and handled.
///
/// The fleet failure this replaces: the consent callback fired, the initialize
/// future errored inside it with nothing to catch it, the readiness flag never
/// turned true, and every banner rendered nothing. Silent, so a green build
/// proved nothing. Here every step is awaited, every failure is a state with a
/// reason, and [logLine] is what a device run greps for.
class AdsInit {
  AdsInit._();

  /// Set once consent allows ads and the SDK has initialised.
  static final ValueNotifier<bool> adsReady = ValueNotifier<bool>(false);

  /// The same fact as a Future. A listener can be missed and a
  /// ValueListenableBuilder that never rebuilds is what a device run showed;
  /// a Future completes for everyone waiting on it.
  static final Completer<void> _readyCompleter = Completer<void>();

  static Future<void> whenReady() =>
      adsReady.value ? Future<void>.value() : _readyCompleter.future;

  static AdsState state = AdsState.unconfigured;
  static String? error;

  /// The tag a device run looks for. One place, so the check and the code
  /// cannot drift apart.
  static const String logTag = 'AdsInit';

  static String get logLine => error == null
      ? '$logTag: ${state.name}'
      : '$logTag: ${state.name} $error';

  /// Starts the ads path. Never throws: an unconfigured, refused or failing
  /// build runs with ads off.
  ///
  /// [askConsent], [initialize] and [configured] are the seams the tests drive
  /// a refusal and a success through.
  static Future<AdsState> start({
    Future<bool> Function()? askConsent,
    Future<bool> Function()? canRequestAds,
    Future<void> Function()? initialize,
    bool? configured,
  }) async {
    adsReady.value = false;
    error = null;
    if (kIsWeb || !(configured ?? AdConfig.isConfigured)) {
      state = AdsState.unconfigured;
      debugPrint(logLine);
      return state;
    }
    // iOS: non-personalised only, so no prompt and no identifier.
    AdConfig.nonPersonalized = defaultTargetPlatform == TargetPlatform.iOS;
    final check =
        canRequestAds ?? () => ConsentInformation.instance.canRequestAds();
    var allowed = false;
    try {
      allowed = await (askConsent ?? _askConsent)();
    } catch (e) {
      // Google's rule for this case: when consent gathering errors, ask
      // canRequestAds() rather than assuming no consent, because the SDK keeps
      // the status from the previous session. Hard-stopping here is what left
      // an emulator run with no ad at all.
      error = '$e';
      state = AdsState.consentFailed;
      debugPrint('$logTag: consent update failed $error');
      try {
        allowed = await check();
      } catch (_) {
        allowed = false;
      }
    }
    if (!allowed) {
      state = AdsState.consentDenied;
      debugPrint(logLine);
      return state;
    }
    // The value the bootstrap acted on, so a run never has to infer it from
    // which state line appeared.
    debugPrint('$logTag: canRequestAds=$allowed');
    try {
      await (initialize ?? MobileAds.instance.initialize)();
    } catch (e) {
      state = AdsState.initFailed;
      error = '$e';
      debugPrint(logLine);
      return state;
    }
    state = AdsState.ready;
    adsReady.value = true;
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    debugPrint(logLine);
    return state;
  }

  /// Consent where it is required (EEA/UK), awaited, and whether the SDK may
  /// request ads afterwards. iOS asks for no tracking permission, so ads there
  /// are non-personalised.
  static Future<bool> _askConsent() async {
    await _updateConsentInfo(retries: 1);
    await ConsentForm.loadAndShowConsentFormIfRequired((FormError? e) {
      if (e != null) debugPrint('$logTag: consent form ${e.message}');
    });
    return ConsentInformation.instance.canRequestAds();
  }

  /// The consent information update, tried once more after a short wait: the
  /// first attempt at launch can lose to a device that is not on the network
  /// yet, and a single transient failure must not switch ads off for a run.
  static Future<void> _updateConsentInfo({required int retries}) async {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        if (!done.isCompleted) done.complete();
      },
      (FormError e) {
        if (!done.isCompleted) {
          done.completeError(
            StateError('consent ${e.errorCode}: ${e.message}'),
          );
        }
      },
    );
    try {
      await done.future;
    } catch (_) {
      if (retries <= 0) rethrow;
      await Future<void>.delayed(const Duration(seconds: 3));
      await _updateConsentInfo(retries: retries - 1);
    }
  }
}

import 'package:flutter/foundation.dart';

/// The AdMob identifiers this app is wired to, read from its own record on
/// account pub-1953373847953177.
///
/// They are committed here rather than passed in at build time. The fleet's
/// silent failure was a build that fell back to Google's test publisher: it
/// looked wired, served nothing and earned nothing. There is no fallback here.
/// [isConfigured] is the one thing the rest of the app reads, and an id that is
/// missing, malformed or Google's test publisher turns ads off.
class AdConfig {
  AdConfig._();

  /// Google's test publisher. Nothing in this app may point at it.
  static const String testPublisher = 'ca-app-pub-3940256099942544';

  /// The app records: photo.pdf.scan, Android ca-app-pub-1953373847953177~9029684808
  /// and iOS ca-app-pub-1953373847953177~4954708423.
  static const String androidAppId = 'ca-app-pub-1953373847953177~9029684808';
  static const String iosAppId = 'ca-app-pub-1953373847953177~4954708423';

  /// The Banner unit of each record. Only the Banner placement is used.
  static const String androidBannerUnitId =
      'ca-app-pub-1953373847953177/1512663570';
  static const String iosBannerUnitId =
      'ca-app-pub-1953373847953177/6954185802';

  /// Ads are non-personalised on iOS, always: no tracking permission is asked
  /// for and no advertising identifier is used, so the app needs no prompt and
  /// no tracking declaration.
  static bool nonPersonalized = false;

  static bool get isIos => defaultTargetPlatform == TargetPlatform.iOS;

  static String get appId => isIos ? iosAppId : androidAppId;

  static String get bannerUnitId =>
      isIos ? iosBannerUnitId : androidBannerUnitId;

  /// True only when every identifier this app uses is a real one.
  /// Capture builds run with ads off: a store screenshot may not carry an ad.
  /// Defaults to false, so only the screenshot job turns it on.
  static const bool captureMode = bool.fromEnvironment('CAPTURE_MODE');

  static bool get isConfigured =>
      !captureMode &&
      isReal(androidAppId) &&
      isReal(iosAppId) &&
      isReal(androidBannerUnitId) &&
      isReal(iosBannerUnitId);

  static final RegExp _shape = RegExp(r'^ca-app-pub-\d{16}[~/]\d+$');

  /// A real AdMob id: the publisher and unit shape, and not the test publisher.
  static bool isReal(String id) =>
      _shape.hasMatch(id) && !id.startsWith(testPublisher);
}

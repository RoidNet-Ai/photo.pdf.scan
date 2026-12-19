import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The fleet standard, checked at build time.
///
/// Ads are non-personalised, App Tracking Transparency is never requested, the
/// privacy manifest declares no tracking, and Google's test ad units appear in
/// exactly one place: the proof path, which a release build cannot compile in.
void main() {
  test('ads and tracking standard', () {
    final offenders = <String>[];

    final lib = Directory('lib');
    if (lib.existsSync()) {
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final t = f.readAsStringSync();
        if (t.contains('requestTrackingAuthorization') ||
            t.contains('AppTrackingTransparency') ||
            t.contains('app_tracking_transparency')) {
          offenders.add('${f.path}: App Tracking Transparency');
        }
        for (final m in RegExp(r'AdRequest\(([^()]*)\)').allMatches(t)) {
          if (!m.group(1)!.contains('nonPersonalizedAds: true')) {
            offenders.add('${f.path}: AdRequest without nonPersonalizedAds: true');
          }
        }
        if (RegExp(r'ca-app-pub-3940256099942544/\d+').hasMatch(t)) {
          // Allowed in one place only: an ad config whose proof path is gated
          // on a compile-time flag that a release build cannot satisfy.
          final isProofHome = f.path.endsWith('ad_config.dart') &&
              t.contains("bool.fromEnvironment('ADMOB_PROOF')") &&
              t.contains('!kReleaseMode');
          if (!isProofHome) {
            offenders.add('${f.path}: Google test ad unit outside the proof path');
          }
        }
        if (t.contains('ADMOB_PROOF') && !t.contains('!kReleaseMode')) {
          offenders.add('${f.path}: ADMOB_PROOF without a release guard');
        }
      }
    }

    final plist = File('ios/Runner/Info.plist');
    if (plist.existsSync() && plist.readAsStringSync().contains('NSUserTrackingUsageDescription')) {
      offenders.add('ios/Runner/Info.plist: NSUserTrackingUsageDescription');
    }

    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy');
    if (manifest.existsSync()) {
      final m = manifest.readAsStringSync();
      if (RegExp(r'<key>NSPrivacyTracking</key>\s*<true\s*/>').hasMatch(m)) {
        offenders.add('PrivacyInfo.xcprivacy: NSPrivacyTracking true');
      }
      if (m.contains('NSPrivacyAccessedAPICategoryFileTimestamp')) {
        offenders.add('PrivacyInfo.xcprivacy: FileTimestamp declared, no app reads timestamps');
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The name under the icon is one name, in one language, per device.
///
/// photo.pdf.scan and home.cleaning.rotation both shipped their Arabic name in
/// the Android default resource, with English only in values-en. Every device
/// whose language is neither English nor Arabic (a Turkish phone, say) then
/// showed an Arabic app name under the icon, while iOS showed English. The
/// default is English now, Arabic lives in values-ar, and this holds the two
/// platforms to saying the same thing.
String _androidName(String path) {
  final text = File(path).readAsStringSync();
  final match = RegExp(r'<string name="app_name">(.*?)</string>')
      .firstMatch(text);
  expect(match, isNotNull, reason: '$path has no app_name');
  return match!.group(1)!.replaceAll('&amp;', '&').trim();
}

String _iosName(String path) {
  final text = File(path).readAsStringSync();
  final match = RegExp(r'CFBundleDisplayName\s*=\s*"(.*?)"').firstMatch(text);
  if (match != null) return match.group(1)!.replaceAll('&amp;', '&').trim();
  final plist = RegExp(
    r'<key>CFBundleDisplayName</key>\s*<string>(.*?)</string>',
  ).firstMatch(text);
  expect(plist, isNotNull, reason: '$path has no CFBundleDisplayName');
  return plist!.group(1)!.replaceAll('&amp;', '&').trim();
}

void main() {
  test('the icon name is English by default and Arabic only in Arabic', () {
    final checks = <String, String>{
      'android default': _androidName(
        'android/app/src/main/res/values/strings.xml',
      ),
      'android Arabic': _androidName(
        'android/app/src/main/res/values-ar/strings.xml',
      ),
      'iOS default': _iosName('ios/Runner/Info.plist'),
      'iOS English': _iosName('ios/Runner/en.lproj/InfoPlist.strings'),
      'iOS Arabic': _iosName('ios/Runner/ar.lproj/InfoPlist.strings'),
    };
    expect(checks, hasLength(5), reason: 'all five names are read above');

    final arabic = RegExp(r'[\u0600-\u06FF]');
    expect(
      arabic.hasMatch(checks['android default']!),
      isFalse,
      reason:
          'the Android default is what a device in any other language '
          'shows, so it must not be Arabic: ${checks['android default']}',
    );
    expect(
      arabic.hasMatch(checks['iOS default']!),
      isFalse,
      reason: 'the iOS default must not be Arabic either',
    );

    expect(
      checks['android default'],
      checks['iOS default'],
      reason: 'Android and iOS must say the same thing in the same language',
    );
    expect(
      checks['android default'],
      checks['iOS English'],
      reason: 'the English names have to match across the platforms',
    );
    expect(
      checks['android Arabic'],
      checks['iOS Arabic'],
      reason: 'the Arabic names have to match across the platforms',
    );
    expect(
      arabic.hasMatch(checks['android Arabic']!),
      isTrue,
      reason: 'the Arabic resource has to actually be Arabic',
    );

    expect(
      File('android/app/src/main/res/values-en/strings.xml').existsSync(),
      isFalse,
      reason: 'English is the default now; a second English copy can drift',
    );
  });
}

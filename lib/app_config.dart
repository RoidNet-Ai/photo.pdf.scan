import 'package:material_ui/material_ui.dart';

abstract final class AppConfig {
  static const nameEn = 'Photo to PDF & Compress';
  static const nameAr = 'تحويل الصور إلى PDF وضغطه';
  static const packageName = 'com.roidnet.photo.pdf.scan';
  static const packageSuffix = 'photo.pdf.scan';
  static const seed = Color(0xFF252B45);
  static const pageWidth = 590.0;
  static const pagePadding = 22.0;
  static const localeKey = 'app.locale';
  static final terms = Uri.https('roidnet.com', '/links/app-terms.html', {
    'utm_source': packageSuffix,
  });
  static final portfolioPrivacy = Uri.https(
    'roidnet.com',
    '/links/app-privacy.html',
    {'utm_source': packageSuffix},
  );
}

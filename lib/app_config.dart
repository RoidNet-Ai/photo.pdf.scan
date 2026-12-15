import 'package:material_ui/material_ui.dart';

abstract final class AppConfig {
  static const nameEn = 'Photo to PDF & Compress';
  static const nameAr = 'تحويل الصور إلى بي دي إف';
  static const packageName = 'com.roidnet.photo.pdf.scan';
  static const packageSuffix = 'photo.pdf.scan';
  static const seed = Color(0xFF182D4C);
  static const pageWidth = 590.0;
  static const pagePadding = 22.0;
  static const localeKey = 'app.locale';
  // In-app contact is WhatsApp only, on the owner's Syrian number, and the
  // number is never displayed as text in the UI (fleet rule, 2026-12-15).
  // Prefilled message states development intent, not app feedback
  // (fleet rule, 2026-12-15).
  static final whatsappUri = Uri.https('wa.me', '/963933025098', {
    'text': 'مرحبًا، أرغب بتطوير تطبيقات. هل يمكننا الحديث عن مشروعي؟',
  });
  static final website = Uri.https('roidnet.com', '/', {
    'utm_source': packageSuffix,
  });
  static final terms = Uri.https('roidnet.com', '/links/app-terms.html', {
    'utm_source': packageSuffix,
  });
  static final portfolioPrivacy = Uri.https(
    'roidnet.com',
    '/links/app-privacy.html',
    {'utm_source': packageSuffix},
  );
  // Short names for the paywall and settings links.
  static Uri get privacy => portfolioPrivacy;
}

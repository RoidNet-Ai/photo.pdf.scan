# Play Data Safety + Apple App Privacy answers (copy-ready)

State: ads ON (Google AdMob), purchases ON (RevenueCat). Photo/PDF processing
is fully on-device; selected photos and generated PDFs are never uploaded.

## Google Play Data safety

Collected / shared:

- Advertising ID: collected YES, shared YES with Google (AdMob).
  Purpose: Advertising or marketing. Optional: yes where consent is required
  (Google UMP consent form runs before the ads SDK starts).
- Financial info > Purchase history: collected YES, shared NO.
  Purpose: App functionality. Optional: no.
  Four products via RevenueCat: pro_weekly, pro_monthly, pro_yearly
  (subscriptions) and pro_lifetime (one-time).
- Device or other IDs > Device or other IDs: collected YES, shared NO.
  Purpose: App functionality. Optional: no.
  Anonymous RevenueCat app user ID so a purchase can be restored.

Everything else NOT collected: location, personal info, messages, photos and
videos, audio, files and docs, calendar, contacts, health, web browsing,
app activity, app info and performance (crash logs, diagnostics), in-app
search history. (Photos the user picks are processed on the device only and
are not collected.)

Security practices:

- Data encrypted in transit: YES (ads/billing HTTPS).
- Users can request data deletion: YES, via info@roidnet.com; app data can
  also be cleared on the device. Purchase records are held by Google Play /
  Apple under their own policies.
- No account is created; the core workflow works offline.

## Apple App Privacy

- Identifiers > Device ID: collected, Third-Party Advertising (AdMob).
- Identifiers > User ID: collected, App Functionality (RevenueCat app user ID).
- Purchases > Purchase History: collected, App Functionality.
- Tracking: NO. No ATT prompt is requested; iOS ads are non-personalized and
  the advertising identifier is not used to track the user across apps.
  PrivacyInfo.xcprivacy must match this (no tracking, no tracking domains).
- Everything else: not collected. Photos/PDFs stay on-device.

## AdMob record (for reference)

- Android app ~9029684808, iOS app ~4954708423, 5 ad units per platform
  (verified live 2026-12-15, run 49543646935).

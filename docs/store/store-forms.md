# Store record: Photo to PDF & Compress

Written 14 Dec 2026, updated 15 Dec 2026 (products, links, contact). This is the answer sheet for Play Console and App Store Connect. Nothing here is uploaded automatically, and the listing copy is in `fastlane/metadata/`.

## Category

- Google Play: **Tools**
- App Store: **Tools** (primary). No secondary category.

## Links the listing carries

- Privacy policy URL: https://roidnet.com/links/app-privacy.html
- Terms of use URL: https://roidnet.com/links/app-terms.html
- Both are the RoidNet policy pages linked from the listing descriptions (labeled Terms of Use (EULA) + Privacy Policy footer in every locale), the paywall and settings.
- Support email: info@roidnet.com. Contact phone: +905510185488.

## Ads and purchases

- Contains ads: **yes**. The app id and banner unit are in `lib/ads/ad_config.dart`, and the SDK starts on launch behind Google's UMP consent form.
- In-app purchases: **yes**. Pro unlocks all six paperwork guides via RevenueCat (entitlement `pro`, offering `default`): `pro_weekly` $2.99/week, `pro_monthly` $4.99/month, `pro_yearly` $24.99/year (auto-renewing, one group), `pro_lifetime` $39.99 one-time. US base price; other regions equalized/converted by the stores. The core photo-to-PDF workflow is free.
- AdMob: Android app ~9029684808, iOS app ~4954708423, 5 ad units per platform (live-verified 2026-12-15, run 49543646935). iOS ads are non-personalized, no ATT prompt.
- Every answer below about the advertising identifier is the ads-on set. This app has no ads-off state.

## Google Play content rating (IARC questionnaire)

Every content question is "No". The app ships no user-generated content, no user-to-user interaction, no third-party web browsing, no violence, no sexual content, no profanity, no drugs and no gambling.

| Question | Answer |
| --- | --- |
| Violence (cartoon, realistic, blood) | No |
| Sexuality, nudity, suggestive content | No |
| Profanity or crude humour | No |
| Controlled substances (drugs, alcohol, tobacco) | No |
| Gambling (real or simulated) | No |
| User-generated content, or users interacting | No |
| Shares the user's location | No |
| Shares personal information | No |
| Digital purchases | Yes |
| Contains ads | Yes |

## App Store age rating

The app rates **4+**.

| Question | Answer |
| --- | --- |
| Cartoon or fantasy violence | None |
| Realistic violence | None |
| Prolonged graphic or sadistic realistic violence | None |
| Profanity or crude humour | None |
| Mature or suggestive themes | None |
| Horror or fear themes | None |
| Medical or treatment information | None |
| Alcohol, tobacco or drug use | None |
| Simulated gambling | None |
| Sexual content or nudity | None |
| Graphic sexual content and nudity | None |
| Gambling and contests | None |
| Unrestricted web access | None |
| User-generated content | None |

## Data safety (Play) and App Privacy (Apple)

In short:

- Advertising ID: collected **yes**, shared **yes** with Google (AdMob), purpose advertising or marketing, optional yes where consent is required (the app runs Google's UMP consent form before the SDK starts).
- Purchase history: collected **yes**, shared no, purpose app functionality (RevenueCat).
- Device or other IDs: collected **yes**, shared no, purpose app functionality (anonymous RevenueCat app user ID).
- Everything else: not collected. No location, personal info, messages, photos or videos, audio, files, calendar, contacts, health, web browsing, app activity, crash logs or in-app search history.
- Data is encrypted in transit: **yes**.
- Users can request deletion: **yes**, by writing to info@roidnet.com; the app's own data can be cleared on the device.

Apple's App Privacy, same state:

- Identifiers > Device ID: collected, used for **third-party advertising**.
- Identifiers > User ID: collected, app functionality (RevenueCat).
- Purchases > Purchase history: collected, app functionality.
- **Tracking: no.** No app in this fleet asks for tracking permission: `NSUserTrackingUsageDescription` may still sit in `Info.plist`, but nothing requests authorisation, so the advertising identifier is never used for tracking across apps. If a request is added later, this answer changes to yes.

## What this document does not prove

It is a reading of the source, the manifests and the app's own data on 14 Dec 2026. No network capture has been made on a device, and the Data safety form itself is filled by hand.

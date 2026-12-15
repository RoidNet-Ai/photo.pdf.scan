# Photo to PDF & Compress: listing copy, and where every field lives

Written 14 Dec 2026. The copy itself lives in `fastlane/metadata/`, one file per field, and that is the only copy in this repo. This sheet maps each field to its file and records the console answers. If a value here disagrees with a file under `fastlane/metadata/`, the file is right and this sheet is stale.

Default language on both stores: English (United States). Arabic is an additional language with a full listing of its own, not a translation stub.

## Google Play

| Field | Value | Characters |
| --- | --- | --- |
| App name, en-US (limit 30) | `Photo to PDF: Scan & Compress` | 29 / 30 |
| Short description, en-US (limit 80) | `Photo to PDF: arrange pages, edit images and set a file size before export.` | 75 / 80 |
| Full description, en-US (limit 4,000) | `fastlane/metadata/android/en-US/full_description.txt` | 3364 / 4,000 |
| App name, ar (limit 30) | `تحويل الصور إلى بي دي إف مضغوط` | 30 / 30 |
| Short description, ar (limit 80) | `تحويل الصور إلى بي دي إف: رتّب الصفحات وحررها واضبط الحجم قبل الحفظ.` | 68 / 80 |
| Full description, ar (limit 4,000) | `fastlane/metadata/android/ar/full_description.txt` | 2561 / 4,000 |
| Category | Tools |  |
| Contains ads | yes. Every ad answer on both stores is the ads-on set (see `docs/store/store-forms.md`) |  |
| In-app purchases | **no**. Nothing can be bought in this build. The pro offer UI exists, but its catalogue is empty, so no paywall and no locked tile is ever shown. |  |
| Privacy policy | https://roidnet-ai.github.io/roidnet-dashboard/legal/app-privacy.html |  |
| Terms of use | https://roidnet-ai.github.io/roidnet-dashboard/legal/app-terms.html |  |
| Support email | none: the app shows no email, so the listing carries none |  |

## App Store

| Field | en-US | ar-SA |
| --- | --- | --- |
| Name | `Photo to PDF & Compress` (23 / 30) | `تحويل الصور إلى بي دي إف` (24 / 30) |
| Subtitle | `Photos to PDF, size capped` (26 / 30) | `صور إلى ملف بي دي إف واحد` (25 / 30) |
| Keywords | `scan,image,documents,merge,convert,jpg,png,reduce,crop,pages,preview,share` (74 / 100 bytes) | `مسح,ضغط,مستندات,تصوير,حجم,دمج,صفحات,اقتصاص,معاينة,حفظ` (97 / 100 bytes) |
| Description | `description.txt` (1746 / 4,000) | `description.txt` (1381 / 4,000) |

| App Store record | Value |
| --- | --- |
| Category | Tools |
| Age rating | 4+ |
| Privacy policy URL | https://roidnet-ai.github.io/roidnet-dashboard/legal/app-privacy.html |
| Support URL | https://roidnet.com/ |
| Default language | English (United States) |

## Contact in the listing

- Privacy policy: https://roidnet-ai.github.io/roidnet-dashboard/legal/app-privacy.html (English and Arabic on one page, written for these ten apps).
- Terms of use: https://roidnet-ai.github.io/roidnet-dashboard/legal/app-terms.html (English and Arabic, same page pair).
- Support email: none: this app shows no email address, so none is put in the listing.
- Support URL for the App Store record: https://roidnet.com/ (the company site, which carries the contact address).
- No phone number goes in any listing field. This app shows no phone number at all.

## Claims in this copy, and where each was checked

| Claim | Checked against |
| --- | --- |
| up to 30 pages, 0.1 to 25 MB | `lib/pdf_engine.dart` `PdfSettings.maxPages`, `minMb` and `maxMb` |
| six editing tools | the page editor: enhance, rotate, crop, straighten, black and white, undo |
| 21 preparation steps and 15 sample pages in six guides | `assets/guides.json`: 21 checks and 15 sample pages across iqama, school, visa, employer, expense and rental |

## Language

The UI is in Arabic and English.

## Ads

The app carries a live Google AdMob banner. The app id and the banner unit are in `lib/ads/ad_config.dart`, and the SDK starts on launch behind Google's UMP consent form. The Play "contains ads" answer and every data-safety and App Privacy answer about the advertising identifier are the ads-on set, recorded in `docs/store/store-forms.md`.

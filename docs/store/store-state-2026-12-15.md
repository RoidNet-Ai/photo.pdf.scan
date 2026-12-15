# Store state, live-verified 2026-12-15 (API/CI only, no submission)

App: Photo to PDF & Compress, package/bundle `com.roidnet.photo.pdf.scan`,
locales en-US + ar (Play) / ar-SA (Apple). No AAB/IPA uploaded, no review or
production submission sent in this pass. Play listing edits commit with
`changesNotSentForReview=true` attempted first; Play rejects that flag for
this app ("Changes are sent for review automatically", run 49547633676), so
listing text changes go through Play's automatic review path. The production
track was not touched.

## Products (standard set, both stores + RevenueCat)

| Product | Price (US base) | Play | Apple | RevenueCat |
| --- | --- | --- | --- | --- |
| pro_weekly | $2.99 / P1W | ACTIVE, 174 regions | READY_TO_SUBMIT, 175 territories | both platforms |
| pro_monthly | $4.99 / P1M | ACTIVE, 174 regions | READY_TO_SUBMIT, 175 territories | both platforms |
| pro_yearly | $24.99 / P1Y | ACTIVE, 174 regions | READY_TO_SUBMIT, 175 territories | both platforms |
| pro_lifetime | $39.99 one-time | ACTIVE, 174 regions | READY_TO_SUBMIT, 175 territories | both platforms |

Play product IDs are `com.roidnet.photo.pdf.scan.pro_*` (base plans
weekly/monthly/yearly, purchase option buy); Apple IDs are the same dotted
form in subscription group "Pro" + non-consumable lifetime. Regional prices
come from one US base (Play `pricing:convertRegionPrices`, Apple USA price
point + equalizations). Product localizations en + ar on both stores; Apple
review screenshots uploaded and COMPLETE for all four.

Legacy product `photo_pdf_scan_lifetime` ($4.99) still exists: Play DRAFT,
Apple READY_TO_SUBMIT, RevenueCat product present but detached from
entitlement `pro` and from the default offering. It was not deleted.

## Google Play

- Details: default en-US, contact info@roidnet.com, +905510185488,
  https://roidnet.com/ (verified run 49547792948).
- Listings en-US/ar carry the Pro subscription disclosure and labeled
  Terms of Use (EULA) + Privacy Policy footer (roidnet.com links).
- Tracks: production/beta/alpha empty; internal completed versionCode 2
  ("internal 1.0.0 keyed"), bundles [2]. Nothing withdrawn.
- Images as found (not changed in this pass): feature graphic 1 per locale,
  phone screenshots 6 per locale, listing icon 0.

## Apple (appId 6847138170, version 1.0 PREPARE_FOR_SUBMISSION, no build)

- releaseType MANUAL (was AFTER_APPROVAL), copyright "2026 RoidNet",
  content rights DOES_NOT_USE_THIRD_PARTY_CONTENT, free price schedule set.
- appAvailability created: 175/175 territories available incl. TUR/USA,
  availableInNewTerritories true (run 49550487504).
- Version localizations en-US/ar-SA: description with Pro section + labeled
  Terms of Use (EULA)/Privacy footer, keywords, support/marketing URLs,
  promotional text. whatsNew is not editable on a first version (409,
  run 49551048982); release_notes.txt is ready in the repo.
- AppInfo localizations: name/subtitle, privacyPolicyUrl
  https://roidnet.com/links/app-privacy.html both locales.
- App Review Notes filled (2,698 chars: purpose/audience, free vs Pro
  access, AdMob/RevenueCat, regional note, what each product unlocks),
  contact Muhammad Ramadan / info@roidnet.com / +905510185488, no demo
  account (run 49551656859, read-back match).
- Screenshots as found: APP_IPHONE_61 6 + APP_IPHONE_67 6 per locale,
  COMPLETE. No header/search placements yet; designed header/search assets
  exist in fastlane/screenshots/*/designed for asc_creative_assets.
- Age rating 4+, advertising declared. No review submission exists.

## RevenueCat (project proj327a4ced, discovered by bundle/package)

- iOS app app3db65d6f4e + Play app appa63f86341d; credentials configured from
  org secrets (ASC API key, subscription key, vendor 91129713, Play service
  account) — all configured flags true (run 49552280217).
- Entitlement `pro` carries the 8 standard products (4 per platform).
- Offering `default` (current) packages $rc_weekly/$rc_monthly/$rc_yearly/
  $rc_lifetime each carry both platform products. A `welcome` offering exists
  empty and is not current.
- Play store identifiers in RevenueCat use the bare form
  (pro_weekly:weekly, pro_monthly:monthly, pro_yearly:yearly, pro_lifetime),
  matching the securityplusprep reference pattern, while the Play product IDs
  themselves are dotted. Confirm on the first sandbox purchase that
  RevenueCat resolves them; if not, recreate the Play products in RevenueCat
  with dotted identifiers.

## AdMob (documented, verified earlier 2026-12-15 run 49543646935)

Android app ~9029684808, iOS app ~4954708423, 5 ad units per platform.
iOS ads non-personalized, no ATT prompt.

## Copy-ready forms

docs/store/data-safety.md (Play Data safety + Apple App Privacy) and
docs/store/store-forms.md (category, content/age rating, links, contact).
Changelogs: fastlane/metadata/android/*/changelogs/default.txt and
fastlane/metadata/ios/*/release_notes.txt.

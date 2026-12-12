# Photo to PDF & Compress | تحويل الصور إلى بي دي إف

A local-only RoidNet Flutter utility for Android and iOS (`com.roidnet.photo.pdf.scan`). Arabic-first layout and English are built in. Take a photo or pick existing photos, reorder the pages, set a file limit, inspect the exact images embedded in the output, then save or share. No account, tracking, ads, Firebase, or automatic network calls from the app.

## Limits and privacy

- Edit any page before exporting: rotate it a quarter turn, or drag over a spot to paint it white and hide it, with undo. The edit is written into the page file, so the PDF carries it.
- Enter 0.1 to 25 MB (decimal, 1 MB = 1,000,000 bytes); select up to 30 pages. The finished PDF is measured before preview or export. If the cap is not achievable at the lowest supported preset, raise it or remove pages rather than receiving an oversized PDF.
- This is an image-to-PDF tool, not OCR or perspective correction. Preview and zoom in before exporting. A low cap cannot guarantee that poor source photos or fine print are readable.
- The encoder handles JPEG and PNG data and strips source metadata when normalizing. Availability of other formats depends on the platform picker conversion. Mobile camera imports are temporary. Clear the draft to remove its working copies; other apps and destinations manage copies that you explicitly send there. A system photo picker may retrieve cloud-backed items you choose.
- Six original guides contain 21 preparation steps and 15 fictional sample pages. The Saudi guides are examples, not attachment requirements. Confirm directly with [Absher / National Platform](https://my.gov.sa/en/services/112096), the [Ministry of Education](https://moe.gov.sa/en/education/education-in-ksa/registration), or the [Visa Platform](https://visa.mofa.gov.sa/Home/Index2), as applicable.

## Verify

Use Flutter 3.50.3 or the fleet-approved newer SDK. Run `flutter pub get`, `flutter analyze`, and `flutter test`. Tests cover measurable caps, hard failure, page order, and the sample flow. Camera/gallery permissions, saving, share-sheet and large input should be tested on physical Android and iOS devices before release. No Play or App Store record is included. The shared RoidNet policy and terms are linked from the Settings page; app-specific processing is explained in-app.

## Pro preparation

Planned SKU: `photo_pdf_scan_lifetime` (lifetime), entitlement `pro`. The final first-use offer is placed after the first successful save/share. A locked premium feature can also open it when tapped. This build includes the offer UI and an empty-catalog adapter only, so the offer and any locked premium tiles stay hidden. A verified product with its price and bilingual benefits is required, and the free workflow remains intact. No live billing, store products, trial, feature limits or promises, payment SDK, or RevenueCat connection are present. Implement the paid benefit, purchase verification/restore, and review native store and privacy configuration before enabling an offer.

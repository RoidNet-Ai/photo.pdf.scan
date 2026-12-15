# Photo to PDF & Compress | تحويل الصور إلى بي دي إف

A local-only RoidNet Flutter utility for Android and iOS (`com.roidnet.photo.pdf.scan`). Arabic-first layout and English are built in. Take a photo or pick existing photos, reorder the pages, set a file limit, inspect the exact images embedded in the output, then save or share. No account and no Firebase. PDFs are made on the device; the only network calls are ads (Google AdMob) and purchases (your store, through RevenueCat). On iOS ads are non-personalised and no tracking permission is asked.

## My documents

Every export that succeeds, by saving or by sharing, is also kept inside the app: the PDF is copied into the app's own documents folder and listed on **مستنداتي / My documents** with its page count, size and date. A row opens the document: one page is rasterised at a time through pdfx 2.11.1, and only the page on screen and its neighbours are held in memory, so a twenty-page file does not cost twenty bitmaps. The viewer shares the stored copy again through the system share sheet. Renaming a row renames the file on disk, keeping the record's id in front so two documents can share a name, and strips slashes so a typed name cannot leave the documents folder. Deleting a row deletes this app's copy only, which the confirmation says in as many words. The list follows the disk: a file removed in a file manager stops being offered rather than failing when tapped. Nothing is uploaded, and clearing the app's data removes the copies with it.

## Limits and privacy

- Edit any page before exporting with six named tools: enhance a dim photo, rotate a quarter turn, crop to the sheet, straighten a tilted page, take a black-and-white copy, and undo. Hiding a line of text does not need drawing: tap the line and the whole row box under your finger is covered edge to edge. Dragging still paints white over any shape for anything a row cannot cover. The edit is written into the page file, so the PDF carries it.
- A hidden row's box is measured once from the page's own ink, in page coordinates, and stored as fractions of the page, so the white patch drawn while editing is the white patch saved at full resolution. Any change to the page (rotate, crop, straighten, black and white) clears the pending marks rather than letting them drift.
- Edits are replayed from the page as it was opened and encoded once on write, so rotate then crop then straighten is one generation from the capture, not three. The screen is that same replay, so the preview is the output rather than a second path that has to agree with it.
- When measuring image quality, compare against the picture before it was ever encoded. Repeated JPEG passes add ringing around edges, and an edge-strength or sharpness metric rewards that ringing as if it were detail: the more damaged file can score higher. Distance from the original is the honest measure, and the test for this feature uses it for that reason.
- Counted nouns use the ICU plural rules rather than arithmetic on the number: ١ دقيقة، ٢ دقيقتان، ٣ دقائق، ١١ دقيقة، ١٠١ دقيقة، ١٠٣ دقائق. Do not hand-roll a remainder check; a remainder of one is not the number one, and a remainder of two is not the dual. Numerals are formatted by the app's own digit helper and passed into the message, because the plural formatter itself renders Latin digits.
- Enter 0.1 to 25 MB (decimal, 1 MB = 1,000,000 bytes); select up to 30 pages. The finished PDF is measured before preview or export. If the cap is not achievable at the lowest supported preset, raise it or remove pages rather than receiving an oversized PDF.
- This is an image-to-PDF tool, not OCR or perspective correction. Preview and zoom in before exporting. A low cap cannot guarantee that poor source photos or fine print are readable.
- The encoder handles JPEG and PNG data and strips source metadata when normalizing. Availability of other formats depends on the platform picker conversion. Mobile camera imports are temporary. Clear the draft to remove its working copies; other apps and destinations manage copies that you explicitly send there. A system photo picker may retrieve cloud-backed items you choose.
- Six original guides contain 21 preparation steps and 15 fictional sample pages. The Saudi guides are examples, not attachment requirements. Confirm directly with [Absher / National Platform](https://my.gov.sa/en/services/112096), the [Ministry of Education](https://moe.gov.sa/en/education/education-in-ksa/registration), or the [Visa Platform](https://visa.mofa.gov.sa/Home/Index2), as applicable.

## Verify

Use Flutter 3.50.3 or the fleet-approved newer SDK. Run `flutter pub get`, `flutter analyze`, and `flutter test`. Tests cover measurable caps, hard failure, page order, and the sample flow. Camera/gallery permissions, saving, share-sheet and large input should be tested on physical Android and iOS devices before release. No Play or App Store record is included. The shared RoidNet policy and terms are linked from the Settings page; app-specific processing is explained in-app.

## Free tier, ads and Pro

Version 1.0.0+3. The free tier is complete for ordinary paperwork:

- 2 of the 6 paperwork guides are open; 4 are locked, with the counts shown on the guides screen. A rewarded ad opens 1 more guide for the day, at most 2 rewarded guide unlocks per day.
- A free document holds up to 10 pages (of the 30-page maximum), with the counter shown while ordering pages. A rewarded ad adds 10 more pages to the current document, repeatable up to 30.
- Ads: a banner on the home screen, rewarded ads only when the user taps an unlock, and one interstitial per session after a successful export. No test ad units are used in any build; native and app-open unit ids are recorded in `AdConfig` but those placements are not shown.
- Pro (`pro_weekly`, `pro_monthly`, `pro_yearly`, `pro_lifetime`; entitlement `pro`, offering `default`) opens all six guides, raises every document to the full 30 pages, and removes ads. Prices are read from the store through RevenueCat and are never invented in the UI; a plan the store does not return is not shown.
- Gating fails closed: with no RevenueCat key, a configure failure or no network, paid content stays locked and the free tier stays open. A previously verified Pro entitlement is cached (`pro_cached`) so a subscriber is not locked out by an outage.
- The paywall appears once, after the first successful export, and from locked guides, the page-limit sheet and Settings. It carries Restore, Terms of Use (https://roidnet.com/links/app-terms.html) and Privacy (https://roidnet.com/links/app-privacy.html) links. Support: +905510185488.

## Release checks

`gates.yml` runs analyze + tests on every push/PR. `crash_repro.yml` builds the release APK (R8, same dart-defines as the shipped build), fresh-installs it on an emulator, cold-launches, walks home, the free and locked guides, the paywall and Settings, and fails on any FATAL. `android_release.yml` builds the signed APK/AAB with version/build-type/Telegram inputs; `send_apk.yml` re-sends a released APK to Telegram.

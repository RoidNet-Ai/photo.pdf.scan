# Arabic notes - Photo to PDF & Compress

Read this before adding or changing an Arabic string in this app.

## What an audit found (20 December 2026)

Strings changed: 4 - 1 wrong word, 1 wrong name, 2 register.

Register, and it is the finding that matters here: `libraryIntro` and
`websiteBody` were written in Egyptian dialect - الملفات اللي تحفظها، عشان تغيّر
اسمه، شوف تطبيقاتنا - in an app that is Modern Standard Arabic in all 176 other
strings. A reader hears two different people in one app. Both are MSA now:
الملفات التي تحفظها تبقى هنا... لتغيير اسمه أو حذفه، and اطّلع على تطبيقاتنا
الأخرى على موقعنا.

Wrong word: `editPageHint` dropped a verb. "Drag over any part you want hidden"
read اسحب على جزء تريده أنت - "a part you want" - so the reader is never told
what happens to the part they drag over. Now أي جزء تريد إخفاءه.

Wrong name: `homeTitle` said حوّل صور أوراقك إلى ملف, "into a file", where every
other string in the app names the output ملف بي دي إف (`save`, `share`,
`pageLimit`, `export`, the whole flow). One object, two names, and the one on the
home screen was the vague one. It says ملف بي دي إف now.

Nothing else was changed. The size-cap, compression and quality copy - the part
where a wrong word costs a rejected upload - reads correctly, including
"compression cannot fix an out-of-focus photo" and the instruction to check dates,
ID numbers, signatures and small print at full zoom before exporting.

## How the audit was done, and what it did not do

`app_en.arb` and `app_ar.arb` have the same 178 keys; the pair was taken by key
and all 178 were read. The Arabic outside the ARB is in `assets/guides.json`
(paperwork guides), `lib/pro.dart`, `lib/app_config.dart`, `lib/pdf_engine.dart`
and `lib/ui_shared.dart`; all five were read. There is no sample in this app -
everything a reader can see was compared.

Three checks were carried beside the key-by-key pass, because each string can be
right on its own and wrong beside its neighbours: does one Arabic word mean two
different things on two screens; does one thing carry two Arabic names; and is
this string in the same register as the rest of the app. The third one found the
two dialect strings above.

## How much was looked at

178 of 178 ARB keys, plus the five files outside it. No percentage: complete.

Gates, run here: Flutter 3.50.3, `flutter analyze` no issues, `flutter test` 118
of 118. The generated `lib/l10n/app_localizations*.dart` is gitignored in this
repo, so the ARB is the only file that commits and generation is a build step.

## Traps for the next reader

- Parse string tables as Dart, not line by line. An entry written across two
  lines read singly invents a missing key; adding it back breaks the build with
  a duplicate.
- The goldens in this fleet reproduce exactly on Flutter 3.50.3, so a golden that
  moves here moved because of an edit and not because of the machine.

## Third read, 21 December 2026 (a third reader, full ARB, gates run)

178 keys in en and 178 in ar, all read again by key.

Strings changed: 2, both Arabic.

- meaning, in the privacy body: the English names the two services that process
  data - "Google AdMob" and "RevenueCat" - and the Arabic had replaced both with
  descriptions: خدمة إعلانات غوغل and خدمة إدارة الاشتراكات. A reader of the Arabic
  privacy text could not tell which subscription service sees their purchase.
  Both are named now: غوغل أدموب and ريفينيو كات. They are transliterated, not
  written in Latin, because this app's own `test/pro_test.dart` fails any Arabic
  string containing a Latin word - a guard this pass hit when it first wrote the
  names as Latin, and kept rather than worked around.
- voice: `marksCleared` said أزلت العلامات - "I removed the marks" - in an app that
  otherwise speaks in the passive (تعذّر، حُفظ، ستُمسح). Now أُزيلت العلامات.

Left alone on purpose: `brand` says تحويل الصور إلى بي دي إف and drops "& Compress";
that is the product's store name in Arabic, not a translation of the screen.
`ofCap` drops "maximum" after الحجم {actual} من أصل {cap}; the number is the cap
and the label is unambiguous in place.

## How much was looked at (third read)

178 of 178 ARB keys, every pair read for meaning. Not re-read in this pass: the
Arabic outside the ARB - `assets/guides.json` (paperwork guides), `lib/pro.dart`,
`lib/app_config.dart`, `lib/pdf_engine.dart`, `lib/ui_shared.dart`. The earlier
pass read all five; this pass did not, and that is stated rather than implied.

Gates, run here on Flutter 3.50.3: `flutter gen-l10n` regenerated the mirror (the
generated files are gitignored in this repo, so only the ARB commits);
`flutter analyze --no-fatal-infos` no issues; `flutter test` run in three batches
at two to four workers - 50, 5 and 61 tests, all passing. The whole suite in one
command crashes the Dart compiler in this environment under parallel load
("The Dart compiler exited unexpectedly"), which is memory, not the code. Declared
as a gap: the suite has not been seen green in a single run here.

## A class half-fixed looks done

Read the strings as a class, not one at a time. Three classes have bitten this
audit four separate times: a count with its noun dropped ("{n}" where the English
says "{n} questions"), one label for two different actions, and one thing named
two ways in the same app. When you fix one member of a class, find every other
member in the same file before you close the app - the next reader will not
re-open it, and a half-fixed class reads exactly like a finished one. In this
fleet the count strings are the ones most often left half-fixed: check every
string whose English contains a number.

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

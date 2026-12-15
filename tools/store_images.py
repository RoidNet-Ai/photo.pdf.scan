#!/usr/bin/env python3
"""Regenerate the designed store image set for photo.pdf.scan.

English panels embed the real emulator captures already in the repo
(fastlane/screenshots/en-US/raw + the guides/settings captures).
Arabic panels are rendered from the app's own Arabic strings
(lib/l10n/app_ar.arb) mirroring the same layouts, because the only
captures in the repo are English; the previous Arabic set showed an
English phone UI under Arabic headlines. The editor and library
panels (no capture exists for either locale) are rendered the same
way from the app strings in both locales. Nothing here claims a
feature the app does not have: no OCR, no cloud, no prices.

Run from the repo root:  python3 tools/store_images.py
Outputs: Apple 10 x (1320x2868 + 1179x2556) per locale, Play 8 x
1080x1920 per locale, featureGraphic per locale, header/search per
locale, and the Play icon for the ar locale.
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.environ.get("STORE_IMG_ROOT", ".")
FONTS = os.path.join(ROOT, "assets/fonts")
NAVY = (22, 50, 74)
NAVY_D = (15, 39, 57)
INK = (24, 38, 52)
ACCENT = (38, 84, 124)
PANEL_BG = (238, 242, 245)
CARD = (226, 233, 240)
CHIP = (215, 227, 242)
GREY = (96, 110, 122)
RED = (178, 52, 52)


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), size)


def ar_font(size, bold=True):
    return font("Almarai-ExtraBold.ttf" if bold else "Almarai-Regular.ttf", size)


def en_font(size, bold=True):
    return font("NotoSans-Bold.ttf" if bold else "NotoSans-Regular.ttf", size)


def tw(d, text, f, rtl=False):
    return d.textlength(text, font=f, direction="rtl" if rtl else "ltr",
                        language="ar" if rtl else "en")


def wrap(d, text, f, max_w, rtl=False):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if tw(d, t, f, rtl) <= max_w or not cur:
            cur = t
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def draw_text(d, xy, text, f, fill, rtl=False, anchor="la"):
    d.text(xy, text, font=f, fill=fill, anchor=anchor,
           direction="rtl" if rtl else "ltr", language="ar" if rtl else "en")


def gradient(w, h, top, bottom):
    img = Image.new("RGB", (w, h), top)
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(h - 1, 1)
        d.line([(0, y), (w, y)],
               fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return img


def rounded(img, rad):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.width - 1, img.height - 1],
                                           radius=rad, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img.convert("RGB"), (0, 0))
    out.putalpha(mask)
    return out


# ---------------------------------------------------------------- panels
PW, PH = 1080, 2290  # panel canvas, same aspect as the raw captures


def page_thumb(d, x, y, w, h, lines=7, bars=()):
    d.rounded_rectangle([x, y, x + w, y + h], radius=10, fill=(255, 255, 255),
                        outline=(205, 214, 222), width=2)
    for i in range(lines):
        ly = y + int(h * 0.14) + i * int(h * 0.72 / max(lines - 1, 1))
        lw = int(w * (0.72 if i % 3 else 0.5))
        if i in bars:
            d.rectangle([x + int(w * 0.14), ly - 15, x + int(w * 0.86), ly + 15],
                        fill=(20, 24, 28))
        else:
            d.line([(x + int(w * 0.14), ly), (x + int(w * 0.14) + lw, ly)],
                   fill=(178, 188, 198), width=7)


def panel_base(rtl, brand, back=True):
    img = Image.new("RGB", (PW, PH), PANEL_BG)
    d = ImageDraw.Draw(img)
    f = ar_font(34, False) if rtl else en_font(32, False)
    if back:
        ax = PW - 70 if rtl else 70
        s = -1 if rtl else 1
        d.line([(ax, 92), (ax - 34 * s, 92)], fill=INK, width=6)
        d.line([(ax - 34 * s, 92), (ax - 14 * s, 74)], fill=INK, width=6)
        d.line([(ax - 34 * s, 92), (ax - 14 * s, 110)], fill=INK, width=6)
        bx = PW - 150 if rtl else 150
        draw_text(d, (bx, 92), brand, f, GREY, rtl, anchor="rm" if rtl else "lm")
    return img, d


def chip(d, rtl, y=210):
    x = PW - 190 if rtl else 70
    d.rounded_rectangle([x, y, x + 120, y + 120], radius=30, fill=CHIP)
    cx, cy = x + 60, y + 60
    d.rounded_rectangle([cx - 26, cy - 34, cx + 26, cy + 34], radius=6,
                        outline=ACCENT, width=6)
    for i in range(3):
        d.line([(cx - 14, cy - 14 + i * 16), (cx + 14, cy - 14 + i * 16)],
               fill=ACCENT, width=5)


def title_block(d, rtl, step, title, body, y=380):
    x = PW - 70 if rtl else 70
    anchor = "ra" if rtl else "la"
    if step:
        draw_text(d, (x, y), step, ar_font(34) if rtl else en_font(32), GREY, rtl, anchor)
        y += 62
    tf = ar_font(66) if rtl else en_font(62)
    for line in wrap(d, title, tf, PW - 140, rtl):
        draw_text(d, (x, y), line, tf, INK, rtl, anchor)
        y += 84
    y += 8
    bf = ar_font(40, False) if rtl else en_font(38, False)
    for line in wrap(d, body, bf, PW - 140, rtl):
        draw_text(d, (x, y), line, bf, GREY, rtl, anchor)
        y += 58
    return y + 26


def button(d, y, text, rtl, filled=True, h=118):
    fill = NAVY if filled else (255, 255, 255)
    d.rounded_rectangle([70, y, PW - 70, y + h], radius=26, fill=fill,
                        outline=None if filled else (190, 202, 212), width=3)
    f = ar_font(42) if rtl else en_font(40)
    draw_text(d, (PW // 2, y + h // 2), text, f,
              (255, 255, 255) if filled else INK, rtl, anchor="mm")
    return y + h + 30


def row_card(d, rtl, y, label, h=128, thumb=True, right=""):
    d.rounded_rectangle([70, y, PW - 70, y + h], radius=24, fill=CARD)
    if thumb:
        tx = PW - 70 - 96 if rtl else 96
        page_thumb(d, tx, y + 18, 72, h - 36, lines=5)
    lx = PW - 200 if rtl else 200
    f = ar_font(42, False) if rtl else en_font(40, False)
    draw_text(d, (lx, y + h // 2), label, f, INK, rtl, anchor="rm" if rtl else "lm")
    if right:
        rx = 110 if rtl else PW - 110
        draw_text(d, (rx, y + h // 2), right, f, GREY, rtl, anchor="lm" if rtl else "rm")
    return y + h + 26


# Arabic panels: strings copied from lib/l10n/app_ar.arb.
def ar_home():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف", back=False)
    draw_text(d, (PW - 70, 92), "تحويل الصور إلى بي دي إف", ar_font(34, False), GREY, True, "rm")
    y = title_block(d, True, "", "حوّل صور أوراقك إلى ملف",
                    "على جهازك فقط. لا رفع للملفات ولا حساب.", y=210)
    d.rounded_rectangle([70, y, PW - 70, y + 520], radius=30, fill=NAVY_D)
    for cx, cy, sx, sy in [(130, y + 60, 1, 1), (PW - 130, y + 60, -1, 1),
                           (130, y + 460, 1, -1), (PW - 130, y + 460, -1, -1)]:
        d.line([(cx, cy), (cx + 70 * sx, cy)], fill=(200, 216, 230), width=7)
        d.line([(cx, cy), (cx, cy + 70 * sy)], fill=(200, 216, 230), width=7)
    d.rounded_rectangle([PW // 2 - 70, y + 190, PW // 2 + 70, y + 290],
                        radius=22, outline=(255, 255, 255), width=8)
    d.ellipse([PW // 2 - 30, y + 210, PW // 2 + 30, y + 270],
              outline=(255, 255, 255), width=8)
    draw_text(d, (PW // 2, y + 360), "ابدأ إنشاء الملف", ar_font(46),
              (255, 255, 255), True, "ma")
    y += 580
    draw_text(d, (PW - 70, y), "آخر صفحات المسودة", ar_font(42), INK, True, "ra")
    draw_text(d, (70, y + 6), "عدد الصفحات: 3", ar_font(34, False), GREY, True, "la")
    y += 80
    for i in range(3):
        x = PW - 70 - 270 - i * 300
        page_thumb(d, x, y, 270, 360, lines=8)
        draw_text(d, (x + 135, y + 385), f"الصفحة {'123'[i]}",
                  ar_font(32, False), GREY, True, "ma")
    y += 480
    d.rounded_rectangle([PW - 470, y, PW - 70, y + 110], radius=24,
                        outline=(170, 184, 196), width=3)
    draw_text(d, (PW - 270, y + 55), "مستنداتي", ar_font(40, False), INK, True, "mm")
    draw_text(d, (PW - 70, y + 150), "من هذه الجلسة فقط. لا يحتفظ التطبيق بسجل للمسح.",
              ar_font(32, False), GREY, True, "ra")
    return img


def ar_source():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "الخطوة ⁦1⁩ من ⁦4⁩", "من أين تريد إضافة الصفحات؟", "")
    y = button(d, y, "اختيار الصور", True)
    y = button(d, y, "التقاط صورة", True, filled=False)
    y += 30
    draw_text(d, (PW - 70, y), "أدلة تجهيز الأوراق ونماذج للتجربة",
              ar_font(40, False), INK, True, "ra")
    return img


def ar_order():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "الخطوة ⁦2⁩ من ⁦4⁩", "رتّب الصفحات",
                    "اسحب الصفحة أو استخدم سهمي الأعلى والأسفل.")
    for i in range(4):
        y = row_card(d, True, y, f"الصفحة {'1234'[i]}", right="↑  ↓  ⋮")
    bf = ar_font(34, False)
    for line in wrap(d, "من زر النقاط في كل صفحة: تعديل الصفحة أو حذفها. والتدوير وإخفاء الأجزاء داخل التعديل.",
                     bf, PW - 200, True):
        draw_text(d, (PW // 2, y), line, bf, GREY, True, "ma")
        y += 52
    y += 16
    draw_text(d, (PW // 2, y), "مسح المسودة", ar_font(38, False), RED, True, "ma")
    y += 110
    draw_text(d, (PW // 2, y), "+  إضافة صفحات", ar_font(40, False), INK, True, "ma")
    y += 90
    button(d, y, "التالي", True)
    return img


def editor_panel(rtl):
    if rtl:
        img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
        title, hint = "تعديل الصفحة", "اضغط على سطر لإخفائه كاملاً، أو اسحب على جزء تريده أنت، ثم اضغط تم."
        tools = ["تدوير", "تحسين", "قصّ إلى الصفحة", "أبيض وأسود"]
        done = "تم"
    else:
        img, d = panel_base(False, "Photo to PDF & Compress")
        title, hint = "Edit page", "Tap a line to hide it whole, or drag over any part you want hidden, then tap Done."
        tools = ["Rotate", "Enhance", "Crop to page", "Black and white"]
        done = "Done"
    y = title_block(d, rtl, "", title, hint, y=210)
    page_thumb(d, 190, y + 10, PW - 380, 900, lines=11, bars=(3, 7))
    y += 970
    f = ar_font(36, False) if rtl else en_font(34, False)
    for i, t in enumerate(tools):
        col = i % 2
        if rtl:
            x1 = PW - 70 - col * 480
            x0 = x1 - 450
        else:
            x0 = 70 + col * 480
            x1 = x0 + 450
        yy = y + (i // 2) * 140
        d.rounded_rectangle([x0, yy, x1, yy + 110], radius=24,
                            outline=(170, 184, 196), width=3)
        draw_text(d, ((x0 + x1) // 2, yy + 55), t, f, INK, rtl, "mm")
    button(d, y + 300, done, rtl)
    return img


def ar_size():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "الخطوة ⁦3⁩ من ⁦4⁩", "حدّد الحدّ الأقصى لحجم الملف",
                    "اختر الحد الذي تطلبه الجهة المستلمة. يمكنك كتابة قيمة أخرى.")
    opts = [("1 ميغابايت", "حتى 3 صفحات"), ("2 ميغابايت", "حتى 6 صفحات"),
            ("5 ميغابايت", "حتى 16 صفحة"), ("10 ميغابايت", "30 صفحة · حدّ الصفحات")]
    for i, (a, b) in enumerate(opts):
        col = i % 2
        x1 = PW - 70 - col * 480
        x0 = x1 - 450
        yy = y + (i // 2) * 200
        d.rounded_rectangle([x0, yy, x1, yy + 170], radius=24,
                            outline=(170, 184, 196), width=3)
        draw_text(d, ((x0 + x1) // 2, yy + 34), a, ar_font(44), INK, True, "ma")
        draw_text(d, ((x0 + x1) // 2, yy + 100), b, ar_font(32, False), GREY, True, "ma")
    y += 430
    bf = ar_font(32, False)
    for line in wrap(d, "الأعداد تقريبية، والصفحة المصوّرة تأخذ مساحة أكبر من صفحة نصية.",
                     bf, PW - 140, True):
        draw_text(d, (PW - 70, y), line, bf, GREY, True, "ra")
        y += 50
    y += 64
    d.rounded_rectangle([70, y, PW - 70, y + 130], radius=20,
                        outline=(150, 166, 180), width=3)
    draw_text(d, (PW - 110, y + 65), "2", ar_font(44, False), INK, True, "rm")
    draw_text(d, (PW - 110, y - 24), "الحدّ بالميغابايت", ar_font(30, False),
              GREY, True, "ra")
    button(d, y + 190, "إنشاء معاينة", True)
    return img


def ar_check():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "الخطوة ⁦4⁩ من ⁦4⁩", "راجع النتيجة",
                    "اضغط على أي صفحة لتكبيرها. راجع التواريخ والأرقام والتواقيع والنصوص الصغيرة.")
    draw_text(d, (PW - 70, y), "الحجم 458 كيلوبايت من أصل 2 ميغابايت",
              ar_font(42), INK, True, "ra")
    y += 90
    for i in range(4):
        y = row_card(d, True, y, f"الصفحة {'1234'[i]}", right="⌕")
    d.rounded_rectangle([PW - 130, y + 8, PW - 70, y + 68], radius=10,
                        outline=(120, 136, 150), width=4)
    bf = ar_font(38, False)
    for line in wrap(d, "راجعت الصفحات وتأكدت من وضوحها", bf, PW - 280, True):
        draw_text(d, (PW - 170, y), line, bf, INK, True, "ra")
        y += 56
    y += 40
    d.rounded_rectangle([70, y, PW - 70, y + 118], radius=26, fill=(205, 213, 220))
    draw_text(d, (PW // 2, y + 59), "حفظ أو مشاركة", ar_font(42),
              (240, 244, 247), True, "mm")
    return img


GUIDES_AR = ["السعودية · تجديد الإقامة", "السعودية · تسجيل طالب مستجد",
             "السعودية · ملف زيارة عائلية", "ملف التوظيف لدى جهة العمل",
             "طلب تعويض المصروفات", "تسليم مسكن مؤجّر"]


def ar_guides():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "", "جهّز أوراقك",
                    "هذه أمثلة وليست قوائم رفع رسمية. تحقّق مما تطلبه الجهة المستلمة فعلاً.")
    for g in GUIDES_AR:
        y = row_card(d, True, y, g, h=118, thumb=False, right="‹")
        # row_card puts label at thumb offset; redraw label right-aligned
    draw_text(d, (PW - 70, y + 30), "كيف تحصل على صورة واضحة؟",
              ar_font(44), INK, True, "ra")
    return img


def library_panel(rtl):
    if rtl:
        img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
        title = "مستنداتي"
        body = "كل ملف تحفظه أو تشاركه يبقى هنا، لترسله مرة أخرى دون إعادة إنشائه."
        rows = [("ملف بي دي إف · 4 صفحات", "إرسال مرة أخرى"),
                ("ملف بي دي إف · صفحتان", "إرسال مرة أخرى")]
    else:
        img, d = panel_base(False, "Photo to PDF & Compress")
        title = "My documents"
        body = "Every file you save or share stays here, so you can send it again without building it a second time."
        rows = [("PDF · 4 pages", "Send again"), ("PDF · 2 pages", "Send again")]
    chip(d, rtl)
    y = title_block(d, rtl, "", title, body)
    for label, act in rows:
        y0 = y
        y = row_card(d, rtl, y, label, h=190)
        f = ar_font(36) if rtl else en_font(34)
        lx = PW - 200 if rtl else 200
        draw_text(d, (lx, y0 + 138), act, f, ACCENT, rtl, "rm" if rtl else "lm")
    return img


def ar_settings():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "", "الإعدادات", "")
    draw_text(d, (PW - 70, y), "اللغة", ar_font(44), INK, True, "ra")
    y += 90
    d.rounded_rectangle([PW - 430, y, PW - 70, y + 110], radius=24, fill=CHIP)
    draw_text(d, (PW - 250, y + 55), "✓  العربية", ar_font(40), INK, True, "mm")
    d.rounded_rectangle([PW - 790, y, PW - 470, y + 110], radius=24,
                        outline=(170, 184, 196), width=3)
    draw_text(d, (PW - 630, y + 55), "الإنجليزية", ar_font(40, False), INK, True, "mm")
    y += 200
    for label in ["خصوصية التطبيق", "الشروط وإخلاء المسؤولية"]:
        draw_text(d, (PW - 70, y), label, ar_font(42, False), INK, True, "ra")
        draw_text(d, (70, y), "‹", ar_font(48, False), GREY, True, "la")
        y += 130
    draw_text(d, (PW - 70, y + 20), "من تطوير رويدنت", ar_font(36, False),
              GREY, True, "ra")
    return img


def ar_tips():
    img, d = panel_base(True, "تحويل الصور إلى بي دي إف")
    chip(d, True)
    y = title_block(d, True, "", "كيف تحصل على صورة واضحة؟",
                    "ضع الورقة على سطح سادة يختلف لونه عنها. أمسك الهاتف موازياً للورقة وأظهر زواياها الأربع. أطفئ الفلاش للأوراق اللامعة واستخدم إضاءة ناعمة من الجانب. كبّر النصوص الصغيرة والأختام وتأكد من وضوحها قبل التصدير.")
    page_thumb(d, 240, y + 30, PW - 480, 760, lines=10)
    return img


def tips_panel(rtl):
    if rtl:
        return ar_tips()
    img, d = panel_base(False, "Photo to PDF & Compress")
    chip(d, False)
    y = title_block(d, False, "", "How to get a clear scan",
                    "Use a plain, contrasting surface. Keep the phone parallel to the page. Leave all four corners visible. Turn off flash on glossy documents and use soft light from the side. Check tiny text and stamps at full zoom before you export.")
    page_thumb(d, 240, y + 30, PW - 480, 760, lines=10)
    return img


def capture(path, crop=None):
    im = Image.open(os.path.join(ROOT, path)).convert("RGB")
    if crop:
        im = im.crop(crop)
    return im


def en_panels():
    raw = "fastlane/screenshots/en-US/raw"
    guides = capture("fastlane/screenshots/en-US/03-guides.png")
    settings = capture("fastlane/screenshots/en-US/04-settings.png")
    return [
        capture(f"{raw}/01.png"),
        capture(f"{raw}/08.png"),
        capture(f"{raw}/02.png"),
        editor_panel(False),
        capture(f"{raw}/03.png"),
        capture(f"{raw}/04.png"),
        guides.crop((0, 0, guides.width, 1560)),
        library_panel(False),
        settings.crop((0, 0, settings.width, 1300)),
        tips_panel(False),
    ]


def ar_panels():
    return [ar_home(), ar_source(), ar_order(), editor_panel(True), ar_size(),
            ar_check(), ar_guides(), library_panel(True), ar_settings(), ar_tips()]


FRAMES = [
    ("TURN PHOTOS INTO A PDF", "NO WATERMARK, NO ACCOUNT, ON DEVICE",
     "حوّل الصور إلى PDF", "بلا علامة مائية، بلا حساب، على جهازك"),
    ("CHOOSE PHOTOS OR USE THE CAMERA", "FROM YOUR LIBRARY OR ON THE SPOT",
     "اختر الصور أو التقطها", "من مكتبتك أو بالكاميرا"),
    ("PUT THE PAGES IN ORDER", "DRAG OR USE THE ARROWS",
     "رتّب الصفحات قبل التصدير", "بالسحب أو بالأسهم"),
    ("HIDE A LINE BEFORE YOU SEND", "ROTATE AND EDIT IN THE EDITOR",
     "أخفِ سطرًا قبل الإرسال", "تدوير وتعديل داخل المحرر"),
    ("PICK THE SIZE THE OFFICE ACCEPTS", "1, 2, 5 OR 10 MB",
     "اختر الحجم الذي يقبله المكتب", "1 أو 2 أو 5 أو 10 ميجابايت"),
    ("CHECK EVERY PAGE BEFORE YOU SEND", "ZOOM IN ON DATES AND IDS",
     "راجع كل صفحة قبل الإرسال", "قرّب على التواريخ والأرقام"),
    ("KNOW WHAT TO BRING BEFORE YOU QUEUE", "PAPERWORK GUIDES",
     "اعرف ما تحمله قبل أن تصفّ", "أدلة المعاملات"),
    ("YOUR DOCUMENTS, KEPT ON DEVICE", "SEND AGAIN WITHOUT REBUILDING",
     "مستنداتك محفوظة عندك", "أرسلها مرة أخرى دون إعادة إنشائها"),
    ("ENGLISH OR ARABIC", "YOUR CHOICE, REMEMBERED",
     "عربي أو إنجليزي", "اختيارك محفوظ"),
    ("GET A CLEAR SCAN FIRST TIME", "CHECK TINY TEXT AND STAMPS",
     "صورة واضحة من أول مرة", "راجع النصوص الصغيرة والأختام"),
]


def frame(panel, headline, sub, rtl, w, h, dark):
    img = gradient(w, h, NAVY, NAVY_D) if dark else \
        gradient(w, h, (219, 227, 233), (147, 164, 176))
    d = ImageDraw.Draw(img)
    hf = ar_font(int(w * 0.088)) if rtl else en_font(int(w * 0.082))
    lines = wrap(d, headline, hf, int(w * 0.92), rtl)
    lh = int(w * 0.105)
    y = int(h * 0.035)
    for line in lines:
        draw_text(d, (w // 2, y), line, hf,
                  (255, 255, 255) if dark else INK, rtl, "ma")
        y += lh
    sf = ar_font(int(w * 0.046), False) if rtl else en_font(int(w * 0.038))
    for line in wrap(d, sub, sf, int(w * 0.92), rtl):
        draw_text(d, (w // 2, y + int(h * 0.008)), line, sf,
                  (168, 192, 214) if dark else ACCENT, rtl, "ma")
        y += int(w * 0.055)
    min_h = int(panel.width * PH / PW)
    if panel.height < min_h:
        padded = Image.new("RGB", (panel.width, min_h),
                           panel.getpixel((4, panel.height - 4)))
        padded.paste(panel, (0, 0))
        panel = padded
    pw = int(w * 0.84)
    ph = int(pw * panel.height / panel.width)
    p = panel.resize((pw, ph), Image.LANCZOS)
    top = max(y + int(h * 0.03), int(h * 0.30))
    shadow = Image.new("RGBA", (pw, ph), (0, 0, 0, 110))
    img.paste(Image.new("RGB", (pw, ph), (60, 72, 82)),
              ((w - pw) // 2, top + 18),
              rounded(shadow, int(w * 0.055)).split()[3].filter(
                  ImageFilter.GaussianBlur(18)))
    img.paste(p, ((w - pw) // 2, top), rounded(p, int(w * 0.055)).split()[3])
    return img


def feature(panel, rtl):
    w, h = 1024, 500
    img = gradient(w, h, (232, 238, 242), (214, 224, 231))
    d = ImageDraw.Draw(img)
    pw = 300
    ph = int(pw * panel.height / panel.width)
    p = panel.resize((pw, ph), Image.LANCZOS)
    px = 90 if rtl else w - pw - 90
    img.paste(p, (px, 70), rounded(p, 36).split()[3])
    if rtl:
        title, sub = "تحويل الصور إلى بي دي إف", \
            "صور إلى بي دي إف واحد: رتّب وحرّر وحدّد الحجم ثم احفظ أو شارك."
        tx, anchor = w - 60, "ra"
        tf, sf = ar_font(52), ar_font(30, False)
    else:
        title, sub = "Photo to PDF & Compress", \
            "Photos to one PDF: reorder, edit, cap the size, then save or share."
        tx, anchor = 60, "la"
        tf, sf = en_font(50), en_font(29, False)
    y = 120
    for line in wrap(d, title, tf, 520, rtl):
        draw_text(d, (tx, y), line, tf, INK, rtl, anchor)
        y += 66
    y += 10
    for line in wrap(d, sub, sf, 500, rtl):
        draw_text(d, (tx, y), line, sf, ACCENT, rtl, anchor)
        y += 44
    lx = tx if rtl else tx
    d.line([(lx - (120 if rtl else 0), y + 26), (lx + (0 if rtl else 120), y + 26)],
           fill=ACCENT, width=6)
    return img


def header(panel, rtl, w, h):
    img = gradient(w, h, (219, 227, 233), (130, 148, 161))
    d = ImageDraw.Draw(img)
    pw = int(min(h * 0.60, w * 0.30))
    ph = int(pw * panel.height / panel.width)
    p = panel.resize((pw, ph), Image.LANCZOS)
    px = int(w * 0.08) if rtl else w - pw - int(w * 0.08)
    img.paste(p, (px, int(h * 0.16)), rounded(p, int(h * 0.05)).split()[3])
    if rtl:
        title = "صور إلى PDF"
        sub = "صوّر أوراقك، رتّبها، اختر الحجم، واحصل على ملف واحد يبقى على جهازك."
        tx, anchor = w - int(w * 0.07), "ra"
        tf, sf = ar_font(int(min(h * 0.115, w * 0.055))), ar_font(int(min(h * 0.045, w * 0.021)), False)
    else:
        title = "Photos to PDF"
        sub = "Photograph your pages, set the order, pick a size, and get one PDF that stays on your device."
        tx, anchor = int(w * 0.07), "la"
        tf, sf = en_font(int(min(h * 0.115, w * 0.055))), en_font(int(min(h * 0.042, w * 0.02)), False)
    y = int(h * 0.30)
    draw_text(d, (tx, y), title, tf, INK, rtl, anchor)
    y += int(h * 0.17)
    for line in wrap(d, sub, sf, int(w * 0.44), rtl):
        draw_text(d, (tx, y), line, sf, ACCENT, rtl, anchor)
        y += int(h * 0.068)
    return img


def save(img, path):
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    img.convert("RGB").save(full, optimize=True)
    print(path, img.size)


def main():
    panels = {"en-US": en_panels(), "ar-SA": ar_panels()}
    for loc, rtl in [("en-US", False), ("ar-SA", True)]:
        for i, (panel, fr) in enumerate(zip(panels[loc], FRAMES), 1):
            head, sub = (fr[2], fr[3]) if rtl else (fr[0], fr[1])
            dark = i % 2 == 0
            save(frame(panel, head, sub, rtl, 1320, 2868, dark),
                 f"fastlane/screenshots/{loc}/designed/{i:02d}.png")
            save(frame(panel, head, sub, rtl, 1179, 2556, dark),
                 f"fastlane/screenshots/{loc}/designed-1179x2556/{i:02d}.png")
            if i <= 8:
                play_loc = "ar" if rtl else "en-US"
                save(frame(panel, head, sub, rtl, 1080, 1920, dark),
                     f"fastlane/metadata/android/{play_loc}/images/"
                     f"phoneScreenshots/designed/{i:02d}.png")
        play_loc = "ar" if rtl else "en-US"
        save(feature(panels[loc][0], rtl),
             f"fastlane/metadata/android/{play_loc}/images/featureGraphic.png")
        save(header(panels[loc][4], rtl, 3840, 1646),
             f"fastlane/screenshots/{loc}/designed/header-3840x1646.png")
        save(header(panels[loc][4], rtl, 3840, 2560),
             f"fastlane/screenshots/{loc}/designed/search-3840x2560.png")


if __name__ == "__main__":
    main()

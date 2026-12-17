# Chrome Web Store Listing — ממשק עברי לקלוד

> Last Updated: 2026-12-13
> Store page: https://chromewebstore.google.com/detail/dcpanhgbmioblmipokegbmiipjmggapk (live: 1.0.1)

## Store Listing

**Extension Name** [REQUIRED]
ממשק עברי לקלוד
<!-- Matches manifest.json "name"; the store takes the name from the package. Hebrew only: mixed-direction names look broken on the store page. -->

**Short Description** [REQUIRED]
מעביר את כל הממשק של claude.ai לעברית: תפריטים, כפתורים והגדרות, בתרגום הרשמי של Anthropic ומימין לשמאל. לא רק RTL.
<!-- 115 chars. Matches manifest.json "description". -->

**Detailed Description (Hebrew, primary)** [REQUIRED]
<!-- Plain text: the store strips markdown. Copy everything between the lines. -->
---
כל הממשק של Claude בעברית: תפריטים, כפתורים, הגדרות והודעות, מימין לשמאל.

זה לא עוד תוסף RTL. תוספי RTL הופכים את כיוון הטקסט, אבל התפריטים, הכפתורים וההגדרות נשארים באנגלית. התוסף הזה מעביר את שפת הממשק עצמה לעברית.

התרגום הוא התרגום הרשמי של Anthropic. הוא כבר קיים ב-claude.ai, באותה רמה של גרמנית, יפנית ועוד 33 שפות, אבל העברית מוסתרת מבורר השפות. התוסף מוסיף אותה לרשימה ומפעיל אותה.

מה מקבלים:
• כל הממשק של claude.ai בעברית: סרגל הצד, ההגדרות, החלונות, ההודעות והכפתורים
• תצוגה מלאה מימין לשמאל
• תרגום רשמי ומקצועי, לא תרגום מכונה
• תיקון כיוון בשיחות: פסקאות, רשימות וטבלאות בעברית שמתחילות במילה באנגלית מוצגות מימין לשמאל. אפשר לכבות בלחיצה
• גופן לעברית: Heebo שמצורף לתוסף, או כל גופן שמותקן במחשב. בוחרים בחלון התוסף ומפעילים בהגדרות המראה של Claude
• "עברית" מופיעה בבורר השפות של Claude, ליד שאר השפות

שלושה מצבים, בלחיצה על סמל התוסף:
• עברית אוטומטית: האתר נפתח בעברית בכל כניסה
• רק להוסיף לרשימת השפות: אתם בוחרים בעברית בעצמכם, בתפריט החשבון ← שפה
• כבוי: האתר חוזר לשפה שהייתה בו קודם

איך מתחילים:
1. מתקינים את התוסף.
2. זהו. claude.ai נפתח בעברית, ולשוניות שכבר היו פתוחות נטענות מחדש לבד.
3. רוצים לחזור לאנגלית? לוחצים על סמל התוסף ובוחרים "כבוי".

פרטיות:
התוסף לא אוסף ולא שולח שום מידע. אין שרת, אין אנליטיקה ואין קוד מרוחק. הוא פועל רק ב-claude.ai, ושומר בדפדפן רק את ההגדרות שבחרתם. כיוון הטקסט נבדק בתוך הדף, והטקסט לא נשמר ולא נשלח. הוא לא משנה דבר בחשבון Claude שלכם.

טוב לדעת:
• הבחירה בעברית נשמרת בדפדפן הזה בלבד. באפליקציות של Claude לטלפון ולמחשב השפה לא משתנה.
• התוסף משנה את שפת הממשק, את כיוון הטקסט ואת הגופן, לא את תוכן התשובות. Claude עונה בשפה שבה כותבים לו.

תוסף לא רשמי. אינו קשור ל-Anthropic. Claude הוא סימן מסחרי של Anthropic.
---

**Detailed Description (English, for the English locale)** [RECOMMENDED]
---
Switch the entire claude.ai interface to Hebrew: menus, buttons, settings and messages, right to left.

This is not another RTL extension. RTL extensions flip the text direction but leave the menus, buttons and settings in English. This extension changes the interface language itself.

The translation is Anthropic's own official Hebrew translation. It already ships on claude.ai, as complete as German, Japanese and 33 other languages, but Hebrew is hidden from the language picker. This extension adds it to the list and turns it on.

What you get:
• The whole claude.ai interface in Hebrew: sidebar, settings, dialogs, notifications and buttons
• Full right-to-left layout
• The official, professional translation, not machine translation
• Text direction fix in chats: Hebrew paragraphs, lists and tables that open with an English word are shown right to left. One click turns it off
• A font for Hebrew: Heebo, included, or any font installed on your computer. Pick it in the popup and turn it on in Claude's appearance settings
• "עברית" listed in Claude's own language picker

Hebrew is on as soon as you install: open claude.ai tabs reload by themselves.

Three modes, from the toolbar icon:
• Hebrew, automatically: claude.ai opens in Hebrew every time
• Add to the language list only: choose Hebrew yourself in the account menu → Language
• Off: claude.ai returns to the language it was in before

Privacy: the extension collects and sends nothing. No server, no analytics, no remote code. It runs only on claude.ai and stores only your settings in your browser. Text direction is checked inside the page; the text is never stored or sent. It never changes your Claude account.

Good to know: the Hebrew choice lives in this browser only; Claude's phone and desktop apps are not affected. The extension changes the interface language, text direction and font, not the content of Claude's answers.

Unofficial; not affiliated with Anthropic. Claude is a trademark of Anthropic.
---

**Category** [REQUIRED]
Productivity
<!-- Alternative: Accessibility (language access). Productivity fits how users find Claude tools. -->

**Single Purpose** [REQUIRED]
Makes claude.ai readable in Hebrew: it displays the interface in Hebrew, using the Hebrew language that claude.ai already includes but hides from its language list, and shows Hebrew text right to left, in a Hebrew font the user can choose.

**Primary Language** [REQUIRED]
Hebrew (עברית)

## Graphics & Assets

| Asset | Dimensions | Status | Filename |
|-------|-----------|--------|----------|
| Store Icon [REQUIRED] | 128×128 PNG | ✅ Ready | `icons/icon-128.png` |
| Screenshot 1 [REQUIRED] | 1280×800 | ✅ Ready | `store/screenshot-1.png` |
| Screenshot 2 [RECOMMENDED] | 1280×800 | ✅ Ready | `store/screenshot-2.png` |
| Screenshot 3 [RECOMMENDED] | 1280×800 | ✅ Ready | `store/screenshot-3.png` |
| Small Promo Tile [RECOMMENDED] | 440×280 | ✅ Ready | `store/promo-small-440x280.png` |
| Marquee Promo Tile | 1400×560 | ✅ Ready | `store/promo-marquee-1400x560.png` |

All images are 24-bit PNG without alpha, as the store requires.

### Screenshot Notes
1. **Before / after**: the same claude.ai settings window in English and in Hebrew. Headline: "כל הממשק של Claude בעברית", with the tag "לא עוד תוסף RTL: הממשק עצמו מדבר עברית". This is the key message: a translated interface, not just text direction.
2. **Language picker**: Claude's own "בחירת שפה" dialog with עברית selected among 36 languages.
3. **Settings + popup**: the Hebrew settings window next to the extension popup with its three modes, the text direction switch and the Hebrew font (updated for 1.2.0: upload the new file).

Every screenshot is cropped to dialogs only, so it shows no chat titles, names or other personal data. Each carries "תוסף לא רשמי. אינו קשור ל-Anthropic."

**Regenerating:** the layouts are in `store/src/promo.html` (open with `#shot1`, `#shot2`, `#shot3`, `#tile`, `#marquee`), rendered in Chrome at the exact size. The source crops are in `store/raw/`. The 1400px marquee is rendered in two 700px halves (`#marquee&half=1`, `#marquee&half=2`) and stitched.

## Permissions Justification

| Permission | Type | Justification |
|------------|------|---------------|
| `storage` | permissions | Saves the settings the user picks in the popup (Hebrew automatically / add to the language list only / off, the text direction fix on / off, and the name of the font for Hebrew letters), so the choices persist between visits. Nothing else is stored. |
| `https://claude.ai/*` | content_scripts matches (host access) | The extension's only job is to make claude.ai readable in Hebrew. Its scripts run only on claude.ai: one adds Hebrew to the list of languages that the site loads at startup, selects it when the user asked for automatic Hebrew, and lets Claude's own language picker accept Hebrew (claude.ai's server cannot save Hebrew as the account language, so the extension answers that one save request inside the browser instead of sending it); another passes the user's chosen mode from the popup to the page; a third checks, inside the page, whether a displayed paragraph, list or table is mostly Hebrew and marks it right to left, because claude.ai shows Hebrew that opens with an English word left to right. It does not change, store or send any text, and the user can turn it off. A fourth shows Hebrew letters in the font the user picked. The scripts run on no other site. |
| `https://claude.ai/*` | host_permissions | Used once, right after installation: the service worker finds the claude.ai tabs that are already open and reloads them, because Chrome does not run a new extension in existing tabs and they would stay in English. The same site as the content scripts, so it adds no install warning. It does not run on updates and reads nothing from the tabs. |

**Remote code:** none. All code is in the package. No `eval`, no external scripts, no fonts or files from the web (the Heebo font is bundled).

## Privacy & Data Use

### Data Collection

**Does the extension collect user data?** No

| Data Type | Collected? | Transmitted Off-Device? | Purpose | Shared with Third Parties? |
|-----------|-----------|------------------------|---------|---------------------------|
| Personally identifiable info | No | No | — | No |
| Health info | No | No | — | No |
| Financial info | No | No | — | No |
| Authentication info | No | No | — | No |
| Personal communications | No | No | — | No |
| Location | No | No | — | No |
| Web history | No | No | — | No |
| User activity | No | No | — | No |
| Website content | No | No | — | No |

Notes for the reviewer: to set text direction, the extension looks at the letters of text displayed on claude.ai, in memory only, and sets a direction attribute on the element; no text is stored or sent. The extension also reads claude.ai's own startup response inside the browser, only to add "he" to the list of available interface languages. Nothing from it is stored or sent. It writes claude.ai's own language preference (`spa:locale`) in the site's localStorage, and remembers the previous value so turning the extension off restores it. When the user picks Hebrew in claude.ai's language picker, the site tries to save it to the account and the server refuses Hebrew; the extension answers that request in the page with the user's own profile (read from claude.ai) marked as Hebrew. The change is never sent, and no data leaves the browser.

### Data Use Certification
- [x] Data is NOT sold to third parties
- [x] Data is NOT used for purposes unrelated to the extension's core functionality
- [x] Data is NOT used for creditworthiness or lending purposes

## Privacy Policy

**Privacy Policy URL** [REQUIRED]
⬜ Not yet hosted. The text is ready in `extension/PRIVACY.md` of github.com/shraga100/claude-desktop-rtl-patch (the extension's source moved there, next to the Claude Desktop patch it shares its RTL code with). Once the repository is public, use that file's GitHub URL (or GitHub Pages).

## Distribution

**Visibility**: Public
**Regions**: All regions

## Developer Info

**Publisher Name** [REQUIRED]
⬜ To fill in

**Contact Email** [REQUIRED]
⬜ To fill in (shown publicly)

**Support URL / Email** [RECOMMENDED]
⬜ The repository's Issues page, once published

**Homepage URL** [RECOMMENDED]
⬜ The repository URL, once published

## Version History

| Version | Date | Changes | Status |
|---------|------|---------|--------|
| 1.4.0 | 2026-12-18 | New: Arabic interface. A language choice in the popup (עברית / العربية) unlocks Anthropic's official Arabic translation of claude.ai the same way as Hebrew (full catalog, refused by the server as an account language, right to left). With no choice, an Arabic browser gets Arabic and every other browser Hebrew. No new permissions. | Ready to upload |
| 1.3.0 | 2026-12-13 | Hebrew shows right after installation: claude.ai tabs that were already open reload once by themselves. Adds a service worker and `host_permissions` for claude.ai (the same site the content scripts already run on, so no new warning). Direction fix: a Hebrew list item full of module or file names (mod_aac, MP3) no longer counts as English, source chips ("github") no longer vote, and a list split evenly follows the heading above it, so such lists show right to left. Fix: claude.ai now sends its feature flags already evaluated (`value` instead of `defaultValue`), so Hebrew had dropped out of Claude's language picker and the account language was no longer overridden; both work again. | Ready to upload |
| 1.2.0 | 2026-12-13 | New: a font for Hebrew letters (bundled Heebo or any installed font), picked in the popup and turned on in Claude's own appearance settings. Off by default. No new permissions; one bundled font file is now readable by claude.ai. | Published (live 2026-12-13) |
| 1.1.0 | 2026-12-13 | New: text direction fix in conversations. Hebrew paragraphs, lists and tables that open with an English word are shown right to left, with a switch in the popup (on by default). New name, in Hebrew only: ממשק עברי לקלוד. No new permissions. | Published as part of 1.2.0 |
| 1.0.1 | 2026-12-11 | Fix: picking עברית in Claude's language picker ("add to the language list only" mode) did nothing, because claude.ai's server refuses to save Hebrew to the account. The choice now works and survives reloads. | Published |
| 1.0.0 | 2026-12-11 | First version: Hebrew in Claude's language picker, automatic Hebrew mode, "list only" and "off" modes, popup in Heebo. Minified store build (41 KB ZIP) from a GitHub Action. | Draft |

## Review Notes

### Known Issues / Limitations
- **Trademark:** the name uses "קלוד" (Claude) descriptively ("Hebrew interface for Claude"), and every image and both descriptions say the extension is unofficial and not affiliated with Anthropic. If a reviewer objects, a fallback name is "ממשק עברי לעוזר ה-AI".
- **Depends on claude.ai internals.** If Anthropic changes the startup response, the extension does nothing and the site stays in English (no errors, no broken page). If Anthropic releases Hebrew officially, the extension becomes unnecessary and harmless.
- The server does not accept Hebrew or Arabic as the account language (checked 2026-12-18: `he`, `he-IL`, `iw`, `ar`, `ar-SA`, `ar-EG` all return 400), so the choice is per browser.
- Arabic (1.4.0): only the interface language is Arabic. The popup and the store listing are still in Hebrew, with the language choice labelled in both languages.
- The direction fix corrects only Hebrew that claude.ai shows left to right. The message box keeps claude.ai's own per-line direction (see `docs/rtl-comparison.md`).

### Packaging
Upload the ZIP from the GitHub Action: push a tag `v<version>` (equal to `manifest.json` "version") and take the ZIP from the Release it creates, or from the run's artifact on any push to main. Locally: `npm ci && npm run build && npm run test:dist` → `dist/claude-hebrew-unlock-<version>.zip`.

The ZIP contains only `manifest.json`, `src/`, `popup/`, `icons/`, fully minified (JS: terser; CSS: lightningcss; HTML: html-minifier-terser; JSON compacted; Latin Heebo subset to the popup's characters, Hebrew Heebo whole, font licence included). It never contains `.git/`, `node_modules/`, `store/`, `test/`, `tools/`, `docs/`, `package.json` or `*.md`; `test/dist.check.js` enforces this. Minified code is allowed by the store (no obfuscation, no remote code); the readable source is in the repository if a reviewer asks.

Before each new upload: bump `version` in `manifest.json`, add a row to Version History, tag and push.

### Rejection History
None yet.

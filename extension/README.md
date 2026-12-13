# ממשק עברי לקלוד

תוסף ל-Chrome שמעביר את **כל הממשק של claude.ai לעברית**: תפריטים, כפתורים, הגדרות והודעות, מימין לשמאל.

זה לא עוד תוסף RTL. תוספי RTL הופכים את כיוון הטקסט, אבל התפריטים נשארים באנגלית. כאן הממשק עצמו בעברית, בתרגום הרשמי של Anthropic.

![לפני ואחרי](store/screenshot-1.png)

## איך זה עובד

Anthropic כבר תרגמה את ממשק claude.ai לעברית. קובץ התרגום הרשמי (כ-50,000 מחרוזות, כמו בגרמנית או ביפנית) כבר נמצא באתר, וגם תמיכה מלאה בכיוון מימין לשמאל. העברית רק לא מופיעה בבורר השפות, כי רשימת השפות ה"משוחררות" מגיעה מהשרת בלי עברית.

התוסף עושה שני דברים, בדפדפן שלכם בלבד:

1. **מוסיף עברית לרשימת השפות** בתגובה שהאתר מקבל בטעינה (ה-bootstrap של `app_start`). הוא מזהה את הרשימה לפי המבנה שלה (רשימה שמכילה `en-US` ו-`de-DE`), לא לפי מזהה קבוע.
2. **במצב "עברית אוטומטית"** הוא גם בוחר עברית כשפת הממשק לפני שהאתר נטען, כך שהאתר נפתח ישר בעברית.

התוסף לא כולל שום תרגום משלו, ולא משנה טקסטים בדף. הוא לא שולח מידע לשום מקום.

### תיקון כיוון הטקסט בשיחות

Claude קובע את הכיוון של כל פסקה, רשימה וטבלה לפי האות הראשונה. לכן `React היא ספרייה...`, רשימה שהפריט הראשון שלה באנגלית, או טבלה שהכותרת הראשונה שלה `API`, מוצגות משמאל לימין גם כשכל השאר בעברית. `src/rtl.js` מתקן רק את הבלוקים האלה:

- **פסקה, כותרת או ציטוט:** מימין לשמאל כשיותר מ-40% מהאותיות עבריות, או כשהפתיח הוא כתובת או שם קובץ.
- **רשימה:** לפי רוב הפריטים. פריט באנגלית שומר על התבליט בצד ימין.
- **טבלה:** העמודות מתהפכות כשרוב הכותרות בעברית.
- **שורות בשתי שפות באותה פסקה:** כל שורה לצד שלה.

הוא לא נוגע במה ש-Claude כבר הציג מימין לשמאל, לא משנה טקסט (רק מאפיינים), ולא פועל בתיבת הכתיבה, בקוד ובנוסחאות. המנוע משותף לפאטץ' של Claude Desktop שבשורש המאגר: הקוד נמצא ב-`../shared/rtl-core.js` וב-`../shared/rtl-dom.js`, ו-`tools/build.mjs` משלב אותו בתוך `src/rtl.js`. לכן התוסף רץ רק מהבנייה (`dist/extension`), ותיקון במנוע נכנס לשני המוצרים.

המתג "תיקון עברית שנפתחת באנגלית" בחלון התוסף מדליק ומכבה אותו, מיד ובלי רענון. הוא דלוק כברירת מחדל, ועובד גם כשהממשק באנגלית.

### גופן לעברית

בחלון התוסף בוחרים גופן לאותיות העבריות: Heebo, שמצורף לתוסף, או כל גופן שמותקן במחשב. הגופן לא נכפה על האתר. הוא הופך למה שמציגה האפשרות "לפי המערכת" בהגדרות של Claude עצמו:

1. **הגדרות ← מראה ← גופן הממשק ← לפי המערכת · Heebo** (באנגלית: Settings → Appearance → Interface font → System · Heebo) מפעיל אותו בממשק. כל בחירה אחרת מכבה אותו.
2. **גופן התשובות ← התאמה לממשק** (Response font → Match interface) מפעיל אותו גם בתשובות.

הגופן חל רק על אותיות עבריות. האנגלית מוצגת בגופן המערכת, כי זו המשמעות של "לפי המערכת" ב-Claude. הקוד נשאר בגופן הקוד. ההחלפה מיידית, בלי רענון. כבוי כברירת מחדל.

המימוש (`src/font.js`) הוא CSS בלבד: `@font-face` מוגבל לאותיות עבריות, והוספה שלו לפני `--cds-font-system`. אם Claude ישנה את שמות המשתנים, הגופן פשוט לא יופעל.

## התקנה (גרסת פיתוח)

1. פתחו את `chrome://extensions` והפעילו **Developer mode**.
2. לחצו **Load unpacked** ובחרו את התיקייה הזו.

העברית פעילה מיד: claude.ai נפתח בעברית, ולשוניות claude.ai שכבר היו פתוחות נטענות מחדש פעם אחת, לבד (`src/background.js`). בעדכון גרסה הלשוניות לא נטענות מחדש.

## שלושה מצבים (בחלון התוסף)

| מצב | מה קורה |
|-----|---------|
| **עברית אוטומטית** (ברירת מחדל) | האתר נפתח בעברית ומימין לשמאל בכל כניסה. |
| **רק להוסיף לרשימת השפות** | עברית מופיעה בבורר השפות של Claude (תפריט החשבון ← שפה), ואתם בוחרים בה בעצמכם. |
| **כבוי** | האתר חוזר לשפה שהייתה בו לפני שהתוסף העביר אותו לעברית. |

לשוניות claude.ai פתוחות נטענות מחדש אוטומטית כשמשנים מצב.

## מגבלות שחשוב לדעת

- **ההגדרה נשמרת רק בדפדפן.** השרת של Anthropic לא מקבל עברית כשפת חשבון (`PUT /api/account_profile {"locale":"he"}` מחזיר שגיאה 400), ובלי עזרה הבחירה בעברית בבורר השפות פשוט לא עושה כלום. לכן התוסף עונה על הבקשה הזו בעצמו: הוא קורא את הפרופיל ומחזיר אותו לאתר עם עברית, בלי לשלוח שום שינוי לשרת. הבחירה נשמרת בדפדפן, והחשבון שלכם לא משתנה. באפליקציות אחרות (טלפון, מחשב) הממשק יישאר בשפה הרגילה.
- **דפדפן בעברית.** אם שפת הדפדפן הראשונה היא עברית ולא נבחרה שפה במפורש, Claude עצמו בוחר עברית ברגע שהיא זמינה, גם במצב "רק להוסיף לרשימה".
- **חזרה לאנגלית:** בחרו "כבוי" בחלון התוסף, או בחרו English בבורר השפות של Claude במצב "רק להוסיף לרשימה". הסרת התוסף מחזירה את האתר לאנגלית בטעינה הבאה.
- **אם Anthropic תשנה את האתר**, התוסף לא מוסיף עברית אם קובץ התרגום העברי לא מופיע בדף, ובכל שגיאה הוא מחזיר את התגובה המקורית בלי שינוי. במקרה הגרוע האתר פשוט יופיע באנגלית.
- תשובות של Claude עצמו לא מושפעות. Claude עונה בשפה שבה כותבים לו.
- **תיבת הכתיבה:** Claude קובע שם את הכיוון לכל שורה לפי האות הראשונה, והתוסף לא מתערב. שורה כמו `Claude Code הוא כלי...` תישאר משמאל לימין בזמן ההקלדה, ותוצג נכון אחרי השליחה. ראו [המדידות](docs/rtl-comparison.md).
- ערבית ואורדו מוסתרות באותו אופן. כרגע התוסף פותח רק עברית.

## מבנה הפרויקט

```
manifest.json          MV3, הרשאות: storage, וגישה ל-claude.ai בלבד
src/background.js      מרענן לשוניות claude.ai פתוחות, פעם אחת, מיד אחרי ההתקנה
src/main-world.js      רץ בעולם של הדף ב-document_start: עוטף fetch ו-XHR של ה-bootstrap.
                       פונקציות העזר שלו ב-../shared/hebrew-ui-core.js
src/bridge.js          מעביר את המצב מ-chrome.storage לדף (localStorage)
src/rtl.js             מתג לתיקון הכיוון; המנוע עצמו ב-../shared, ומשולב בבנייה
src/font.js            גופן לעברית, דרך "לפי המערכת" בהגדרות של Claude.
                       שמות המשקלים והתווית בתפריט ב-../shared/font-core.js
popup/                 חלון ההגדרות (בגופן Heebo, מצורף לתוסף)
icons/                 אייקונים (נוצרים עם tools/make-icons.py)
test/                  בדיקות יחידה (Node), ובדיקת החבילה המכווצת (dist.check.js).
                       בדיקות מנוע הכיוון נמצאות ב-../test/rtl-text.test.js
tools/build.mjs        בונה את החבילה לחנות: מיניפיקציה ו-ZIP
../.github/workflows/extension.yml  GitHub Action שבונה את ה-ZIP בכל push
store/                 תמונות לחנות, ומקור ה-HTML שלהן ב-store/src
CHROMEWEBSTORE.md      טקסטים, הרשאות ופרטיות לחנות
PRIVACY.md             מדיניות פרטיות
```

בדיקות:

```
npm test
```

### בנייה לחנות

```
npm ci
npm run build
npm run test:dist
```

`npm run build` יוצר שני דברים:
- `dist/claude-hebrew-unlock-<version>.zip`: הקובץ שמעלים לחנות.
- `dist/extension/`: אותה חבילה פתוחה, לטעינה ב-Chrome לבדיקה (טעינת תוסף לא ארוז).

בחבילה רק קובצי ההרצה, מכווצים עד הסוף: JavaScript עם terser, CSS עם lightningcss, HTML עם html-minifier-terser, JSON בלי רווחים, וקובץ Heebo הלטיני מצומצם לתווים שחלון ההגדרות מציג בפועל (הקובץ העברי נשאר שלם, כי הוא משמש גם ב-claude.ai). ה-ZIP דטרמיניסטי: אותו קוד מקור נותן תמיד אותו קובץ. `npm run test:dist` מריץ את בדיקות היחידה על הקוד המכווץ, ובודק שה-ZIP מכיל רק את הקבצים הנכונים.

**GitHub Action** (`.github/workflows/build.yml`): בכל push ל-main ובכל pull request הוא מריץ את הבדיקות, בונה, בודק את החבילה ומעלה את ה-ZIP כ-artifact של הריצה (בלשונית Actions). תג גרסה, למשל `v1.0.1`, יוצר גם Release עם ה-ZIP מצורף. התג חייב להיות זהה ל-`version` ב-`manifest.json`:

```
git tag v1.0.0
git push origin v1.0.0
```

## רישיון

הקוד: MIT. הגופן Heebo: SIL Open Font License (ראו `popup/fonts/OFL.txt`).
תוסף לא רשמי. אינו קשור ל-Anthropic. Claude הוא סימן מסחרי של Anthropic.

---

## English

**Hebrew UI for Claude** switches the whole claude.ai interface (menus, buttons, settings, messages) to Hebrew, right-to-left. It is not another RTL extension: RTL extensions flip text direction but leave the menus in English. This one turns on the interface language itself.

**How it works.** Anthropic already ships a complete, official Hebrew UI catalog on claude.ai (about 50,000 strings, the same as German) and full RTL support. Hebrew is only missing from the remote "released locales" list that the app receives in its `app_start` bootstrap. A MAIN-world content script, injected at `document_start`, wraps `fetch` (and XHR, as a fallback) for that one request and adds `"he"` to the list. It finds the list by shape (an array containing `en-US` and `de-DE`), never by a hard-coded hash, and only if the page's `meta[name="i18n-catalogs"]` lists a `he` catalog. In "auto" mode it also sets Claude's own `localStorage['spa:locale']` to `he` before the app boots, and overrides an explicit account locale in the bootstrap so Hebrew wins. Any error returns the original response untouched, so a site change degrades to English.

**Text direction.** Claude directs each block by its first strong letter, so Hebrew paragraphs, lists and tables that open with a Latin word come out left to right. The engine is shared with the Claude Desktop patch at the root of this repository (`../shared/rtl-core.js`, `../shared/rtl-dom.js`, inlined into `src/rtl.js` by `tools/build.mjs`, so the extension runs from `dist/extension` only). It corrects only those, judging by the whole block, and writes only attributes. It never touches blocks Claude got right, the message box, code or math. On by default; a popup switch turns it off live, independently of the interface language.

**Hebrew font.** The popup offers Heebo (bundled) or any installed font for Hebrew letters. It becomes what Claude's own "System" font shows: Settings → Appearance → Interface font → System · Heebo, and Response font → Match interface for replies. `src/font.js` is CSS only: a Hebrew-only `@font-face` placed in front of `var(--cds-font-system)`. Off by default.

**Limits.** The server rejects `he` as an account locale (`PUT /api/account_profile {"locale":"he"}` returns 400), and the picker only switches the UI after that save succeeds. So the extension answers that one request in the page: it reads the profile (GET) and hands it back with `locale: "he"`, never sending the change. The choice lives in the browser only and the account is never changed. Once Hebrew is picked in "list only" mode, an explicit account locale in the bootstrap is overridden too, as in "auto". A browser whose first language is Hebrew gets Hebrew automatically once it is unlocked. To go back to English, pick "Off" in the popup; the extension restores the previous `spa:locale`.

**On install.** Hebrew is on by default. Chrome does not run a new extension in tabs that are already open, so `src/background.js` reloads the open claude.ai tabs once, on first install only.

**Privacy.** No data leaves the browser. The permissions are `storage` (for the settings) and access to `https://claude.ai/*`, the only site the extension runs on. Nothing is collected, sent or shared.

**Develop.** Load unpacked from `chrome://extensions`. Run `npm test` (Node 20+). Store build: `npm ci && npm run build && npm run test:dist` gives a fully minified `dist/claude-hebrew-unlock-<version>.zip`; the GitHub Action builds the same ZIP on every push and attaches it to a Release for every `v*` tag.

Unofficial; not affiliated with Anthropic.

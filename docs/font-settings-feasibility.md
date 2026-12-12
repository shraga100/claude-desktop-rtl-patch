# בדיקת היתכנות: בחירת גופן מתוך מסך ההגדרות של Claude Desktop

תאריך: 2026-12-11. גרסת Claude Desktop: ‏19.9903.1.0 (MSIX). build של claude.ai: ‏`f77bcbc2ac`.

> **סטטוס:** מומש כ-`-CustomFontPlacement everywhere|settings` (תפריט B, שאלה שלישית). נבדק בדף חי של claude.ai: הפריט מוצג כ-"System · David", וטקסט עברי מוצג ב-David כשנבחר System. אפשרויות "System" אחרות (Motion, Contrast) לא הושפעו.

## בקצרה

- **הוספת פריט חדש לגמרי לרשימה ("Vazirmatn") — לא מעשי.** הרשימות קשיחות בקוד ה-JS, לא מגיעות משרת ולא מדגל. וגם אם היינו מוסיפים פריט, השרת היה מקבל ערך לא מוכר ב-`chat_font`.
- **לחבר את הגופן המותאם לאפשרות הקיימת "System" — קל.** כל אפשרות שאינה Anthropic Sans עוברת דרך משתנה CSS אחד, `--cds-font-system`. אם הפאטצ'ר מגדיר אותו מחדש ל-`"<הגופן>", <המחסנית המקורית>`, הבחירה ב-Settings → Appearance → Interface font → System מפעילה את הגופן של המשתמש. כדי שהוא יופיע גם בתשובות, בוחרים ב-Response font את "Match interface". התווית ברשימה יכולה להפוך ל-"System · Vazirmatn" ב-CSS בלבד (`::after`), בלי לגעת ב-React.
- בדיקת היתכנות חיה (שינוי DOM זמני ב-claude.ai, הוחזר מיד) הצליחה: ה-`font-family` של `body` הפך ל-`David, ui-sans-serif, …`.

## שאלה 1: מאיפה מגיעות הרשימות

הקוד הוא ה-frontend "v2" של claude.ai. Claude Desktop טוען אותו מ-`assets-proxy.anthropic.com/claude-ai/v2/assets/v1/…`. עותק זהה נמצא ב-`app/resources/ion-dist.asar`, והאפליקציה מגישה אותו רק במצב custom-3p (localhost). זה עולה מ-`Ren()` ו-`o3o()` ב-`app.asar/.vite/build/index.chunk-*.js`. הפניות לשמות קבצים למטה הן לעותק ב-ion-dist. השמות עם hash משתנים בכל build.

| רכיב | קובץ | מה יש בו |
|---|---|---|
| רשימת Interface font | `shared-1-*.js` | `var a9=["anthropic","system","dyslexic","atkinson"]` (**קשיח**) |
| ערכים מותרים | `shared-1-*.js` | `var p_={anthropic:!1,system:!0,dyslexic:!0,atkinson:!0}`. ‏`vb()` מחזיר `"default"` לכל ערך שלא נמצא ב-`p_` |
| תוויות ומשתני CSS | `c0db37792-*.js` (קטע ההגדרות) | `b3={anthropic,system,dyslexic,atkinson}`, ‏`NV={anthropic:"--font-ui",system:"--font-system",dyslexic:"--font-ui-dyslexic",atkinson:"--font-atkinson-hyperlegible"}`; הרכיב `$G()` בונה את הרשימה, ו-`he()` מצייר כל פריט כ-`<span class="block truncate" style="font-family:var(<fontVar>)">` |
| הסתרה בדגל | `c0db37792-*.js` | `Nd=new Set(["atkinson"])` מוסתר אלא אם `pr("__gb__936258914")`. בחשבון שלך הדגל ב-`/edge-api/bootstrap/…/app_start` הוא `{"defaultValue":true}`, ולכן Atkinson כבר מוצג |
| רשימת Response font | `shared-41-*.js` + `c0db37792-*.js` | `BB=["serif","sans","system","atkinson","dyslexia"]`. הרכיב `h7()` מציג רק "Match interface" ו-"Anthropic Serif". את system, atkinson ו-dyslexia הוא מציג רק אם הערך הנוכחי כבר אחד מהם |
| משתני Response | `shared-48-*.js` | `Pz={serif,sans,system:{claude:"--font-system"},atkinson,dyslexia}` |

**אפשרויות מוסתרות:** אין, מעבר ל-Atkinson שמוסתר בדגל. OpenDyslexic ו-System גלויים תמיד. ברירת המחדל היא `HN()`: ‏`"system"` בפלטפורמות מסוימות (לפי `wq(navigator.userAgent)`) ו-`"anthropic"` בשאר.

**ההבדל מהעברית:** ב-Hebrew UI רשימת השפות הגיעה **מנתונים**, כלומר מ-dynamic config ב-bootstrap, ולכן היה מספיק לשכתב תגובת fetch. כאן הרשימה היא **קבוע בתוך מודול JS**. אין נתונים לשכתב. כדי להוסיף ערך היה צריך לשנות את קובצי ה-JS עצמם, שנטענים כ-ES modules מ-assets-proxy ולא דרך `fetch`.

## שאלה 2: איך הבחירה נשמרת ואיך היא מוחלת

**Interface font** נשמר **מקומית בלבד**:
- `localStorage["persisted.interface-font"]` נכתב ב-`AP()` וב-`l$()` (shared-1).
- גם ב-zustand store `xt`, בשדה `interfaceFont` (נשמר מקומית יחד עם `systemFont`).
- אין שמירה בשרת.

**Response font** נשמר **מקומית ומסונכרן לחשבון**:
- `localStorage["customStyles:chatFont"]` ו-`customStyles:chatFontSynced`.
- `U2()` ו-`FZ()` שולחים mutation של `{chat_font: <value>}` להגדרות החשבון. אם השמירה נכשלת, הקוד **מחזיר את הבחירה הקודמת** (`.catch(()=>…jq("customStyles:chatFont",l.font))`).
- בחשבון שלך `account.settings.chat_font` הוא `null`.

**ההחלה היא כולה ב-CSS:**
- `uY()` כותב על `<html>` את `data-font="system"` לכל בחירה שאינה anthropic, ובנוסף אחד מ-`data-system-font`, ‏`data-dyslexic-font` או `data-atkinson-font`.
- ב-CSS (`c6a992d55-*.css`):
  - `.cds-root[data-font=system]{--cds-font-sans:var(--cds-font-system);…}`
  - `--font-system:var(--cds-font-system, ui-sans-serif, system-ui, …)`
  - dyslexic ו-atkinson מגדירים מחדש את `--cds-font-sans` לפי ה-attribute שלהם.
- `--cds-font-system` מוגדר ב-`:root` של CDS, ובנוסף בכלל `html[data-cjk-order], :root:lang(ja|ko|zh-…)` שגובר עליו. ל-`<html>` שלך יש `data-cjk-order="none"`, ולכן העקיפה חייבת לגבור על הספציפיות של הכלל הזה, או להשתמש ב-`!important`.
- Response font מוחל דרך `data-reply-face` ומשתנים כמו `--font-claude-response` ב-style של `<html>`.

## שאלה 3: אפשר להזריק פריטים כמו ב-hebrew-ui.js?

**פריט חדש באמת: לא מעשי.**
- **אין נתיב נתונים.** `a9`, ‏`p_`, ‏`b3`, ‏`NV` ו-`uY` הם קבועים פנימיים של מודולים. ערך לא מוכר ב-`persisted.interface-font` מתאפס ל-`"default"` (‏`Object.hasOwn(p_,e)`).
- **אין גישה לקוד.** האפשרות היחידה היא ליירט ולשכתב את קובצי ה-JS בתהליך הראשי, דרך `protocol.handle('https')` על assets-proxy. קובצי החבילה משתנים בכל build, ולכן ה-regex יישברו כל שבוע. זה גם מסוכן: חבילה שבורה פירושה ממשק לבן.
- **הזרקת פריט ל-DOM של התפריט הנפתח** אפשרית, אבל React לא יכיר את הערך: התווית של הכפתור לא תתעדכן, ואין ערך לשמור.
- **השרת:** ערך חדש ב-Response font יישלח כ-`chat_font` ויידחה כנראה, כמו ש-`he` נדחה. הלקוח היה מחזיר את הבחירה, ולכן היה צריך גם לענות על הבקשה מתוך הדף, כמו `answerLocaleUpdate` ב-hebrew-ui. זה לא נבדק, כי בדיקה כזו משנה את הגדרות החשבון.

**ניצול האפשרות "System": קל, ובלי שום קשר לשרת.**
- `system` הוא ערך תקין גם ב-Interface font וגם ב-`chat_font`. אין מה ליירט ואין שום בקשה לשרת שצריך לזייף.
- עקיפת `--cds-font-system` משנה מיד את "System" בשני התפריטים. נבדק בדף חי:
  - לפני: `body` = `anthropic-sans, …`
  - עם `data-font=system`: ‏`ui-sans-serif, system-ui, …`
  - עם העקיפה: ‏`David, ui-sans-serif, system-ui, "Segoe UI", sans-serif`
  - אחרי ההחזרה: חזר ל-`anthropic-sans, …`
- התווית אפשרית ב-CSS בלבד: ‏`span.block.truncate[style*="font-family: var(--font-system)"]::after{content:" · Vazirmatn"}`. כך מתקבל "System · Vazirmatn" בפריט ובכפתור, בלי לשנות אף text node של React. לא כדאי לשנות את המחרוזת `ghSj3dz9nV` ("System") בקטלוג: אותו id משמש גם לאפשרות "System" של Reduced motion. הוא גם חסר בקטלוג העברי, ולכן מוצג כרגע באנגלית.

## שאלה 4: איך זה מתיישב עם `-CustomFont` הקיים

היום `injectCustomFont()` (‏`patch.ps1`, בערך שורות 846–937) מוסיף את המשפחה `claude-rtl-custom` **לכל** הצהרת `font-family` בדף, דרך גיליון צל. המשמעות: הגופן המותאם גובר על **כל** בחירה בתפריט של Claude. לכן שתי השיטות **מתנגשות** ואי אפשר להפעיל את שתיהן יחד. ההצעה היא להוסיף מצב השמה (placement) לאותה תכונה:

| מצב | התנהגות |
|---|---|
| `everywhere` (ברירת מחדל, כמו היום) | הזרקה גלובלית. התפריט של Claude לא משפיע על הטווח שנבחר |
| `settings` | בלי גיליון הצל. מגדירים רק את `@font-face` של `claude-rtl-custom` (כולל `unicode-range` לפי ה-scope), ו-`html:root:root{--cds-font-system:"claude-rtl-custom", <המחסנית המקורית> !important}`. התווית "System · <שם>" מתקבלת דרך `::after`. המשתמש מפעיל ומכבה את הגופן מתוך Settings → Appearance |

**היתרון:** ה-scope הקיים (all/arabic/hebrew) נשמר כמו שהוא. עם scope=hebrew ובחירה ב-"System", העברית מוצגת בגופן של המשתמש והלטינית בגופן המערכת. החריגים הקיימים (mono, icon, katex) לא נחוצים כאן, כי רק משתנה ה-sans מוחלף.

## שרטוט מימוש

1. **פרמטר:** ‏`-CustomFontPlacement everywhere|settings`, ומשתנה סביבה `CLAUDE_RTL_CUSTOM_FONT_PLACEMENT`. נשמר כשורה שלישית ב-`custom-font.txt` (`Get-CustomFontConfig` / `Save-CustomFontConfig`), ומועבר לריצה המוגבהת דרך `HKCU:\Software\ClaudeRtlPatch\CustomFontPlacementPending`, כמו שאר הפרמטרים.
2. **תפריט B** (`Set-CustomFontMenu`): אחרי בחירת ה-scope, שאלה נוספת: "Where do you switch it on? 1. Always on  2. From Claude's Settings → Interface font → System". השורה ב-`Write-MenuSetting 'B'` תציג גם את המצב.
3. **Payload** (‏`$RTL_INJECTION_CODE` ב-`patch.ps1`, ליד `injectCustomFont`):
   - placeholder חדש `__RTL_CUSTOM_FONT_PLACEMENT__`, שיוחלף בשורה 5539 לצד `__RTL_CUSTOM_FONT__`.
   - פונקציה `injectCustomFontSlot()`:
     - בונה את ה-`@font-face` (אותו קוד כמו היום).
     - קוראת את `getComputedStyle(document.documentElement).getPropertyValue('--cds-font-system')` **לפני** שהעקיפה שלה נכנסת, ומסירה ממנו את `claude-rtl-custom` אם הוא כבר שם.
     - כותבת `<style id="claude-rtl-custom-font">` עם העקיפה וה-`::after`.
     - רצה שוב בלוח הזמנים הקיים (1.5/4/10/25 שניות ו-`document.fonts.ready`), כי ה-CSS של CDS נטען באיחור.
   - ב-`init()`: ‏`placement==='settings' ? injectCustomFontSlot() : injectCustomFont()`.
4. **בדיקות:** אם יש בדיקות יחידה ל-payload, להוסיף בדיקה לבניית מחרוזת ה-CSS, כולל בריחה של שם הגופן. ה-regex של השם כבר מגביל לאותיות, ספרות, רווח ומקף.
5. **תיעוד:** ‏README: "Settings → Appearance → Interface font → System · <font>; for replies pick Response font → Match interface".

**קבצים:** ‏`patch.ps1` בלבד (payload, ‏`Get/Save/Resolve-CustomFont*`, ‏`Set-CustomFontMenu`, תפריט ההגדרות, החלפת ה-placeholder) ו-README. אין צורך בקובץ `src/` חדש.

## סיכונים ומגבלות

- **"System" מאבד את המשמעות המקורית שלו** כל עוד המצב פעיל. אין דרך לבחור את גופן המערכת האמיתי, כי הוא נשאר רק כ-fallback. זה מקובל ומתועד.
- **`data-system-font` מחליף גם את גופן הקוד** ל-`"SF Mono", ui-monospace, Menlo, Consolas`. זו התנהגות של Claude עצמו, והמשתמש מקבל אותה כשהוא בוחר System.
- **Response font:** כדי שהגופן יופיע בתשובות, בוחרים "Match interface". `chat_font` נשמר בחשבון בערך `sans` ומסתנכרן למכשירים אחרים; במכשיר בלי הפאטצ'ר הוא פשוט יוצג ב-Anthropic Sans.
- **תלות בשמות פנימיים:** `--cds-font-system`, ‏`data-font=system` והמבנה `span.block.truncate[style*=…]`. כל אלה הם CSS, לא JS עם hash, ולכן יציבים יותר. אם הם ישתנו, התוצאה היא no-op שקט: הגופן פשוט לא יופעל, ושום דבר לא יישבר.
- **ספציפיות CSS:** חובה לגבור על `html[data-cjk-order]`. לכן נדרשים `!important` ו-`html:root:root`. נבדק בדף החי.
- **Atkinson כחלופה:** אפשר היה "לחטוף" את Atkinson במקום System. זה פחות טוב: האפשרות מוסתרת בדגל אצל חלק מהמשתמשים, ויש לה כללי משקל (`--cds-font-weight-*:initial`) שמתאימים לגופן אחר.

## מה נבדק ואיך

- חילוץ לקריאה בלבד של `ion-dist.asar` ו-`app.asar` לתיקייה זמנית, וחיפוש מחרוזות.
- ב-Chrome של המשתמש (chrome-devtools MCP), ב-claude.ai:
  - קריאה של `localStorage`, תגובת `app_start` ו-`/i18n/s/he.json`.
  - שינוי DOM זמני (attribute ו-`<style>`) שהוחזר בסוף אותו סקריפט.
- לא שונתה אף הגדרה, לא בחשבון ולא ב-localStorage, ולא הורץ `patch.ps1`.

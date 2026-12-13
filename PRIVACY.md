# מדיניות פרטיות: ממשק עברי לקלוד

עודכן: 2026-12-13

**התוסף לא אוסף, לא שומר ולא שולח שום מידע אישי.**

- התוסף פועל רק בכתובות `https://claude.ai/*`.
- הוא קורא את תגובת הטעינה של האתר רק כדי להוסיף את העברית לרשימת השפות, בתוך הדפדפן. שום דבר מהתגובה לא נשמר ולא נשלח.
- כדי לתקן את כיוון הטקסט, התוסף בודק בתוך הדף אם פסקה, רשימה או טבלה כתובה ברובה בעברית, ומסמן אותה מימין לשמאל. הטקסט עצמו לא משתנה, לא נשמר ולא נשלח. אפשר לכבות את זה בחלון התוסף.
- הוא שומר בדפדפן שלוש הגדרות: המצב שבחרתם (עברית אוטומטית, רק ברשימה, או כבוי), אם תיקון הכיוון דלוק, ושם הגופן שבחרתם לעברית. כדי להציע גופנים, החלון של התוסף בודק אילו גופנים עבריים נפוצים מותקנים במחשב. התוצאה לא נשמרת ולא נשלחת. ההגדרות נשמרות ב-`chrome.storage.local`, המצב גם באחסון המקומי של claude.ai, והן לא יוצאות מהמחשב.
- כדי לבחור עברית, התוסף כותב את בחירת השפה של Claude עצמו (`spa:locale`) באחסון המקומי של claude.ai, ושומר שם את הבחירה הקודמת כדי להחזיר אותה כשמכבים את התוסף.
- מיד אחרי ההתקנה התוסף מרענן פעם אחת את הלשוניות הפתוחות של claude.ai, כדי שיוצגו בעברית. הוא לא קורא מהן דבר.
- אין לתוסף שרת, אין אנליטיקה, אין קוד מרוחק ואין שיתוף עם צד שלישי.
- התוסף לא משנה דבר בחשבון Claude שלכם.

## English

Hebrew UI for Claude collects, stores and transmits no personal data. It runs only on `https://claude.ai/*`. It reads the site's startup response in the browser only to add Hebrew to the language list; nothing from it is stored or sent. To correct text direction, it checks inside the page whether a paragraph, list or table is mostly Hebrew and marks it right-to-left; the text itself is never changed, stored or sent, and this can be turned off in the popup. To offer fonts, the popup checks which common Hebrew fonts are installed; the result is neither stored nor sent. It stores three settings (the chosen mode, whether the direction fix is on, and the name of the Hebrew font) in `chrome.storage.local`, the mode also in claude.ai's localStorage, and writes Claude's own locale choice (`spa:locale`) locally, keeping the previous value so it can be restored. Right after installation it reloads the open claude.ai tabs once, so they show in Hebrew; it reads nothing from them. There is no server, no analytics, no remote code, and no third-party sharing. Your Claude account is never changed.

Questions: open an issue in the project's repository.

# מדיניות פרטיות: ממשק עברי ל-Claude

עודכן: 2026-12-11

**התוסף לא אוסף, לא שומר ולא שולח שום מידע אישי.**

- התוסף פועל רק בכתובות `https://claude.ai/*`.
- הוא קורא את תגובת הטעינה של האתר רק כדי להוסיף את העברית לרשימת השפות, בתוך הדפדפן. שום דבר מהתגובה לא נשמר ולא נשלח.
- הוא שומר בדפדפן הגדרה אחת: המצב שבחרתם (עברית אוטומטית, רק ברשימה, או כבוי). ההגדרה נשמרת ב-`chrome.storage.local` ובאחסון המקומי של claude.ai, ולא יוצאת מהמחשב.
- כדי לבחור עברית, התוסף כותב את בחירת השפה של Claude עצמו (`spa:locale`) באחסון המקומי של claude.ai, ושומר שם את הבחירה הקודמת כדי להחזיר אותה כשמכבים את התוסף.
- אין לתוסף שרת, אין אנליטיקה, אין קוד מרוחק ואין שיתוף עם צד שלישי.
- התוסף לא משנה דבר בחשבון Claude שלכם.

## English

Hebrew UI for Claude collects, stores and transmits no personal data. It runs only on `https://claude.ai/*`. It reads the site's startup response in the browser only to add Hebrew to the language list; nothing from it is stored or sent. It stores one setting (the chosen mode) in `chrome.storage.local` and in claude.ai's localStorage, and writes Claude's own locale choice (`spa:locale`) locally, keeping the previous value so it can be restored. There is no server, no analytics, no remote code, and no third-party sharing. Your Claude account is never changed.

Questions: open an issue in the project's repository.

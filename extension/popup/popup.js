'use strict';

const MODES = ['auto', 'menu', 'off'];
const DEFAULT_MODE = 'auto';
const STATUS_TEXT = {
  auto: 'נשמר. claude.ai יוצג בעברית.',
  menu: 'נשמר. עברית זמינה בבורר השפות של Claude.',
  off: 'נשמר. claude.ai חוזר לשפה הקודמת.',
};

const BUNDLED_FONT = 'Heebo';
const OTHER_FONT = '?';
const FONT_STYLES = ['Regular', 'Light', 'Medium', 'SemiBold', 'Bold', 'Thin', 'ExtraLight', 'ExtraBold', 'Black'];
// Common fonts with Hebrew letters; the ones installed on this computer are offered.
const KNOWN_FONTS = [
  'Alef', 'Arial', 'Assistant', 'David', 'David Libre', 'Frank Ruhl Libre', 'FrankRuehl', 'Gisha', 'IBM Plex Sans Hebrew',
  'Miriam', 'Miriam Libre', 'Narkisim', 'Noto Sans Hebrew', 'Noto Serif Hebrew', 'Open Sans', 'Rubik',
  'Secular One', 'Segoe UI', 'Tahoma', 'Times New Roman', 'Varela Round',
];

const LOCALES = ['he', 'ar'];
const LOCALE_STATUS = {
  he: 'נשמר. הממשק שנפתח הוא העברי.',
  ar: 'تم الحفظ. الواجهة التي تُفتح هي العربية.',
};
// Same default as the bridge: Arabic for an Arabic browser, else Hebrew.
const defaultLocale = () => (/^ar\b/i.test(navigator.language || '') ? 'ar' : 'he');

const radios = [...document.querySelectorAll('input[name="mode"]')];
const localeSelect = document.getElementById('locale');
const rtlFix = document.getElementById('rtl-fix');
const fontSelect = document.getElementById('font');
const fontName = document.getElementById('font-name');
const fontHelp = document.getElementById('font-help');
const fontEntry = document.getElementById('font-entry');
const status = document.getElementById('status');

/** Whether a font is installed, checked by loading it (no permission needed). */
async function isInstalled(name) {
  // Any weight will do. Same names as fontSources in src/font.js.
  const bare = name.replace(/ /g, '');
  const names = [name, bare, ...FONT_STYLES.flatMap((s) => [`${name} ${s}`, `${name}-${s}`, `${bare}-${s}`])];
  try {
    await new FontFace('probe', names.map((n) => `local("${n}")`).join(',')).load();
    return true;
  } catch {
    return false;
  }
}

function addFontOption(name) {
  if ([...fontSelect.options].some((o) => o.value === name)) return;
  fontSelect.add(new Option(name, name), fontSelect.options.length - 1); // before "other"
}

function showFontChoice(font) {
  fontSelect.value = font;
  fontName.hidden = fontSelect.value !== OTHER_FONT;
  fontHelp.hidden = !font || font === OTHER_FONT;
  fontEntry.textContent = `לפי המערכת · ${font}`;
}

async function showFonts(font) {
  const found = await Promise.all(KNOWN_FONTS.map(isInstalled));
  KNOWN_FONTS.filter((_, i) => found[i]).forEach(addFontOption);
  if (font) addFontOption(font);
  showFontChoice(font);
}

async function saveFont(font) {
  try {
    await chrome.storage.local.set({ font });
    showFontChoice(font);
    status.textContent = font ? `נשמר. ${font} יופעל מההגדרות של Claude.` : 'נשמר. Claude משתמש בגופנים שלו.';
  } catch (err) {
    status.textContent = 'השמירה נכשלה.';
    console.error(err);
  }
}

async function init() {
  try {
    const { mode, rtlFix: fix, font, locale } = await chrome.storage.local.get(['mode', 'rtlFix', 'font', 'locale']);
    localeSelect.value = LOCALES.includes(locale) ? locale : defaultLocale();
    const current = MODES.includes(mode) ? mode : DEFAULT_MODE;
    for (const r of radios) r.checked = r.value === current;
    rtlFix.checked = fix !== false;
    await showFonts(font || '');
  } catch (err) {
    status.textContent = 'לא ניתן לקרוא את ההגדרה.';
    console.error(err);
  }
}

for (const r of radios) {
  r.addEventListener('change', async () => {
    if (!r.checked) return;
    try {
      await chrome.storage.local.set({ mode: r.value });
      status.textContent = STATUS_TEXT[r.value];
    } catch (err) {
      status.textContent = 'השמירה נכשלה.';
      console.error(err);
    }
  });
}

localeSelect.addEventListener('change', async () => {
  try {
    await chrome.storage.local.set({ locale: localeSelect.value });
    status.textContent = LOCALE_STATUS[localeSelect.value] || '';
  } catch (err) {
    status.textContent = 'השמירה נכשלה.';
    console.error(err);
  }
});

rtlFix.addEventListener('change', async () => {
  try {
    await chrome.storage.local.set({ rtlFix: rtlFix.checked });
    status.textContent = rtlFix.checked ? 'נשמר. תיקון הכיוון פועל.' : 'נשמר. Claude קובע את הכיוון לבד.';
  } catch (err) {
    status.textContent = 'השמירה נכשלה.';
    console.error(err);
  }
});

fontSelect.addEventListener('change', () => {
  if (fontSelect.value !== OTHER_FONT) {
    saveFont(fontSelect.value);
    return;
  }
  showFontChoice(OTHER_FONT);
  status.textContent = '';
  fontName.focus();
});

fontName.addEventListener('change', async () => {
  const name = fontName.value.trim().replace(/\s+/g, ' ');
  if (!name) return;
  // Same rule as normalizeFont in src/font.js.
  const valid = /^[\p{L}\p{N}][\p{L}\p{N} ._-]{0,62}$/u.test(name);
  if (name !== BUNDLED_FONT && !(valid && (await isInstalled(name)))) {
    status.textContent = `לא נמצא במחשב גופן בשם "${name}".`;
    return;
  }
  addFontOption(name);
  await saveFont(name);
});

init();

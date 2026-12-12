/*
 * Claude Hebrew Unlock — a font for Hebrew letters (ISOLATED world, top frame of claude.ai).
 *
 * The font picked in the popup becomes what Claude's own "System" font shows, in
 * Settings > Appearance > Interface font (and in replies, with Response font on "Match
 * interface"). So it is switched on and off from Claude's settings, and every other font
 * choice there works as usual. Same idea as "-CustomFontPlacement settings" in
 * claude-desktop-rtl-patch.
 *
 * How: CSS only. Every "System" stack on claude.ai is var(--cds-font-system), read through
 * --cds-font-sans (the page) and --font-system (the menu preview). Both get our family in
 * front. Its @font-face covers Hebrew letters only, so Latin, code and icons keep Claude's
 * fonts. If Claude renames the variables, or the font is missing, nothing changes.
 *
 * Setting: chrome.storage.local "font": '' (off, default), 'Heebo' (bundled) or the name of
 * an installed font. Applied live.
 */
(function () {
  'use strict';

  const FAMILY = 'claude-hebrew-unlock-font';
  const STYLE_ID = 'claude-hebrew-unlock-font';
  const BUNDLED = 'Heebo';
  const BUNDLED_FILE = 'popup/fonts/heebo-hebrew-wght-normal.woff2';
  const WEIGHTS = [['Thin', 100], ['ExtraLight', 200], ['Light', 300], ['Regular', 400], ['Medium', 500],
    ['SemiBold', 600], ['Bold', 700], ['ExtraBold', 800], ['Black', 900]];
  const HEBREW = 'U+0590-05FF,U+20AA,U+FB1D-FB4F';

  /** A font name that is safe inside a CSS string, or '' (off) for anything else. */
  function normalizeFont(value) {
    const name = typeof value === 'string' ? value.trim().replace(/\s+/g, ' ') : '';
    return /^[\p{L}\p{N}][\p{L}\p{N} ._-]{0,62}$/u.test(name) ? name : '';
  }

  /** Where each weight of a font may come from: [{ weight, src }], src in CSS syntax. */
  function fontSources(value, bundledUrl) {
    const name = normalizeFont(value);
    if (!name) return [];
    if (name === BUNDLED) return [{ weight: '100 900', src: `url("${bundledUrl}") format("woff2")` }];
    // local() matches full and PostScript names, never the family name, and those vary:
    // "Heebo Bold", "Heebo-Bold", or no spaces at all ("Asimon AAA" is AsimonAAA-Bold).
    const bare = name.replace(/ /g, '');
    return WEIGHTS.map(([style, weight]) => {
      const names = [`${name} ${style}`, `${name}-${style}`, `${bare}-${style}`];
      if (style === 'Regular') names.unshift(name, bare);
      return { weight: String(weight), src: [...new Set(names)].map((n) => `local("${n}")`).join(',') };
    });
  }

  /**
   * The whole stylesheet for a font name and its available sources; '' when there are none.
   * Only weights that exist may be declared: text in a weight whose face fails to load
   * skips to the next font, while an undeclared weight is taken from the closest one.
   */
  function fontCss(value, sources) {
    const name = normalizeFont(value);
    if (!name || !sources.length) return '';
    const faces = sources.map(({ weight, src }) =>
      `@font-face{font-family:"${FAMILY}";src:${src};font-weight:${weight};font-display:swap;unicode-range:${HEBREW}}`);
    const system = `"${FAMILY}",var(--cds-font-system)!important`;
    // OpenDyslexic and Atkinson also use data-font="system", plus an attribute of their own.
    const root = ':root:not([data-dyslexic-font],[data-atkinson-font])';
    return faces.join('') +
      `${root}.cds-root[data-font="system"],${root} .cds-root[data-font="system"]{--cds-font-sans:${system}}` +
      `:root{--font-system:${system}}` +
      // The "System" entry of the font menus also names the font.
      `span.truncate[style*="var(--font-system)"]::after{content:" · ${name}"}`;
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = { normalizeFont, fontSources, fontCss };
  }

  if (typeof document === 'undefined' || typeof chrome === 'undefined' || !chrome.storage) return;

  async function installed(sources) {
    const found = await Promise.allSettled(sources.map(({ src }) => new FontFace('probe', src).load()));
    return sources.filter((_, i) => found[i].status === 'fulfilled');
  }

  let latest; // the last value asked for, so a slow check cannot overwrite a newer choice

  async function apply(value) {
    latest = value;
    const all = fontSources(value, chrome.runtime.getURL(BUNDLED_FILE));
    const sources = normalizeFont(value) === BUNDLED ? all : await installed(all);
    if (latest !== value) return;
    const css = fontCss(value, sources);
    let style = document.getElementById(STYLE_ID);
    if (!css) {
      if (style) style.remove();
      return;
    }
    if (!style) {
      style = document.createElement('style');
      style.id = STYLE_ID;
      document.documentElement.append(style);
    }
    style.textContent = css;
  }

  async function init() {
    chrome.storage.onChanged.addListener((changes, area) => {
      if (area === 'local' && changes.font) apply(changes.font.newValue);
    });
    try {
      const { font } = await chrome.storage.local.get('font');
      apply(font);
    } catch (err) {
      console.debug('[claude-hebrew-unlock] font setting unavailable', err);
    }
  }

  init();
})();

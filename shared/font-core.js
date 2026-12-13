// font-core.js -- pure helpers for the custom font, shared by the Claude Desktop
// patch (src/rtl-payload.js) and the Chrome extension (extension/src/font.js).
//
// Both build a font family of their own from a font installed on the computer, one
// @font-face per weight, and both name the font next to Claude's "System" entry in its
// font menus. How the family is then put in front of Claude's own fonts differs between
// the two (the Desktop patch also has an "everywhere" mode), so that stays in each
// wrapper.
//
// Each build inlines this file at the __FONT_SHARED__ marker of its wrapper,
// without the module.exports guard at the bottom (tools/shared-inline.cjs).
// Keep it DOM-free and ASCII-only (see shared/rtl-core.js).
'use strict';

// The weights a font may have, as [style name, CSS weight].
var FONT_WEIGHTS = [['Thin', 100], ['ExtraLight', 200], ['Light', 300],
    ['Regular', 400], ['Medium', 500], ['SemiBold', 600], ['Bold', 700],
    ['ExtraBold', 800], ['Black', 900]];

// The CSS src for one weight of an installed font. local() matches a font's full or
// PostScript name, never its family name, and the names vary: "Heebo Bold",
// "Heebo-Bold", or no spaces at all ("Asimon AAA" is installed as AsimonAAA and
// AsimonAAA-Bold). The regular weight may also go by the bare name.
function fontLocalSrc(name, style) {
    var bare = name.replace(/ /g, '');
    var names = [name + ' ' + style, name + '-' + style, bare + '-' + style];
    if (style === 'Regular') names = [name].concat(names, bare);
    return names.filter(function (n, i) { return names.indexOf(n) === i; })
        .map(function (n) { return 'local("' + n + '")'; }).join(',');
}

// The "System" entry of Claude's font menus (the item and the closed button) is
// <span class="block truncate" style="font-family: var(--font-system)">. This adds the
// font's name after it with CSS only, so no text that React owns is touched.
function fontMenuLabelCss(name) {
    return 'span.truncate[style*="var(--font-system)"]::after{content:" \\00b7  ' + name + '"}';
}

if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
        FONT_WEIGHTS: FONT_WEIGHTS,
        fontLocalSrc: fontLocalSrc,
        fontMenuLabelCss: fontMenuLabelCss
    };
}

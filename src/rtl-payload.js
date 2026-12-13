;(function() {
    'use strict';
    if (typeof document === 'undefined') return;
    // Once-per-window guard. The payload is prepended to EVERY renderer chunk and a
    // window loads many; without this each would register its own observer/listener.
    if (window.__claudeRtlInit) return;
    window.__claudeRtlInit = true;
    try {
        // The RTL fix itself (detection core + DOM layer) is shared with the Chrome
        // extension: shared/rtl-core.js and shared/rtl-dom.js, inlined here by
        // tools/build-payload.ps1. This wrapper adds the custom font and the switches
        // patch.ps1 splices in.
        // --- SHARED RTL (inlined from shared/ by build-payload.ps1) ---
        /*__RTL_SHARED__*/
        // --- END SHARED RTL ---

        // Optional custom text font (issue #39). patch.ps1 splices a sanitized,
        // locally-installed family name over the placeholder at patch time ('' = off),
        // plus a scope: 'arabic' | 'hebrew' | 'all' (which glyphs the font covers).
        // The guards keep unreplaced placeholders from leaking into live values.
        var CUSTOM_FONT = '__RTL_CUSTOM_FONT__';
        if (CUSTOM_FONT.indexOf('__') === 0) CUSTOM_FONT = '';
        var CUSTOM_FONT_SCOPE = '__RTL_CUSTOM_FONT_SCOPE__';
        if (CUSTOM_FONT_SCOPE.indexOf('__') === 0) CUSTOM_FONT_SCOPE = 'arabic';
        // Where the font is switched on: 'everywhere' (always, over Claude's own font
        // choice) or 'settings' (only when Claude's Settings > Appearance > Interface
        // font is "System"). Anything else, unreplaced included, is 'everywhere'.
        var CUSTOM_FONT_PLACEMENT = '__RTL_CUSTOM_FONT_PLACEMENT__';
        if (CUSTOM_FONT_PLACEMENT !== 'settings') CUSTOM_FONT_PLACEMENT = 'everywhere';
        // 'off' (patch.ps1 -Rtl off): only the custom font is applied, and text
        // direction is left to Claude. Anything else, unreplaced included, is on.
        var RTL_TEXT = '__RTL_TEXT_MODE__' !== 'off';

        // Route glyphs in CUSTOM_FONT_SCOPE to CUSTOM_FONT without touching any other
        // script. Font faces from local() (+ unicode-range for the script-limited scopes)
        // defines a scoped family that silently no-ops when the font isn't installed.
        // To win over claude.ai's own stacks WITHOUT overriding its font variables
        // (fragile; the reason PR #19's approach was rejected), every same-origin
        // font-family declaration is re-declared verbatim in a shadow stylesheet with
        // the scoped family prepended -- appended last so source order settles the
        // tie. Idempotent; re-run as the SPA's split CSS chunks arrive.
        var CUSTOM_FAM = 'claude-rtl-custom';
        var CUSTOM_FONT_STYLE_ID = 'claude-rtl-custom-font';

        // The scoped family: one CUSTOM_FAM face per weight the font really has.
        // local() matches a font's full or PostScript name, never its family name, and
        // the names vary: "Heebo Bold", "Heebo-Bold", or no spaces at all ("Asimon AAA"
        // is installed as AsimonAAA and AsimonAAA-Bold). Only faces that load are
        // added: a declared weight whose local() fails makes Chromium drop to the next
        // family in the stack, while an absent one uses the closest weight (and a
        // synthetic bold).
        var CUSTOM_FONT_WEIGHTS = [['Thin', 100], ['ExtraLight', 200], ['Light', 300],
            ['Regular', 400], ['Medium', 500], ['SemiBold', 600], ['Bold', 700],
            ['ExtraBold', 800], ['Black', 900]];
        function customFontSrc(weight) {
            var bare = CUSTOM_FONT.replace(/ /g, '');
            var names = [CUSTOM_FONT + ' ' + weight, CUSTOM_FONT + '-' + weight, bare + '-' + weight];
            if (weight === 'Regular') names = [CUSTOM_FONT].concat(names, bare);
            return names.filter(function(n, i) { return names.indexOf(n) === i; })
                .map(function(n) { return 'local("' + n + '")'; }).join(',');
        }
        var customFontAdded = false;
        function addCustomFontFaces() {
            if (customFontAdded || typeof FontFace === 'undefined' || !document.fonts) return;
            customFontAdded = true;
            var RANGES = {
                arabic: 'U+0600-06FF,U+0750-077F,U+08A0-08FF,U+FB50-FDFF,U+FE70-FEFF',
                hebrew: 'U+0590-05FF,U+FB1D-FB4F'
            };
            // 'all' (or anything unknown) -> no unicode-range: the face covers every
            // glyph the font supplies; glyphs it lacks fall through to the next family.
            var range = RANGES[CUSTOM_FONT_SCOPE] || '';
            CUSTOM_FONT_WEIGHTS.forEach(function(w) {
                var opts = { weight: String(w[1]) };
                if (range) opts.unicodeRange = range;
                try {
                    new FontFace(CUSTOM_FAM, customFontSrc(w[0]), opts).load().then(
                        function(face) { document.fonts.add(face); }, function() {});
                } catch (e) {}
            });
        }

        // Writes the shadow sheet and keeps it last in the document. It goes after
        // <body>, not into <head>: claude.ai loads its CSS via <link>s inside <body>,
        // which would otherwise follow us in document order and win ties.
        function writeCustomFontSheet(text) {
            var el = document.getElementById(CUSTOM_FONT_STYLE_ID);
            if (!el) {
                el = document.createElement('style');
                el.id = CUSTOM_FONT_STYLE_ID;
            }
            var root = document.documentElement;
            if (el.textContent !== text || el.parentNode !== root || el.nextSibling) {
                el.textContent = text;
                root.appendChild(el);
            }
        }

        // placement 'settings': the font becomes what Claude's own "System" font
        // choice shows (Settings > Appearance > Interface font; Response font follows
        // with "Match interface"). Every font choice other than Anthropic Sans sets
        // <html data-font="system">, whose sans stack is var(--cds-font-system); so
        // only that one variable is redefined, with the scoped family in front of
        // Claude's own system stack. Claude's menus keep working: picking anything
        // else turns the font off. If Claude renames the variable this does nothing.
        // The label of the "System" entry gains the font name via ::after (CSS only,
        // no React-owned text is touched). !important + html:root:root beat
        // html[data-cjk-order], which redefines the variable on <html>.
        function injectCustomFontSlot() {
            if (!CUSTOM_FONT || !document.documentElement) return;
            var root = document.documentElement;
            // Read Claude's own stack with our sheet switched off, or re-runs would
            // read back our override (and miss Claude's CSS arriving late).
            var own = document.getElementById(CUSTOM_FONT_STYLE_ID);
            var sys = '';
            try {
                if (own && own.sheet) own.sheet.disabled = true;
                sys = getComputedStyle(root).getPropertyValue('--cds-font-system') || '';
            } catch (e) {
            } finally {
                try { if (own && own.sheet) own.sheet.disabled = false; } catch (e) {}
            }
            sys = sys.trim();
            if (!sys || sys.indexOf(CUSTOM_FAM) !== -1 || /[{};]/.test(sys)) {
                sys = 'ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif';
            }
            addCustomFontFaces();
            var css = [];
            css.push('html:root:root,html:root:root[data-cjk-order]{--cds-font-system:"' + CUSTOM_FAM + '",' + sys + ' !important}');
            // "System" entry of the font menus (item and closed button): rendered as
            // <span class="block truncate" style="font-family: var(--font-system)">.
            css.push('span.truncate[style*="var(--font-system)"]::after{content:" \\00b7  ' + CUSTOM_FONT + '"}');
            writeCustomFontSheet(css.join(''));
        }

        function injectCustomFont() {
            if (!CUSTOM_FONT || !document.head || !document.body) return;
            var FAM = CUSTOM_FAM;
            addCustomFontFaces();
            var css = [];

            // Baseline for text that gets its stack purely by inheritance from <body>.
            // Strip our own family before re-reading, or re-runs would stack it up.
            var base = '';
            try { base = getComputedStyle(document.body).fontFamily || ''; } catch (e) {}
            base = base.replace(new RegExp('^\\s*["\']?' + FAM + '["\']?\\s*,\\s*'), '');
            if (base && !/mono/i.test(base)) css.push('body{font-family:"' + FAM + '",' + base + '}');

            function scanRules(rules, prefix, suffix) {
                for (var i = 0; i < rules.length; i++) {
                    var r = rules[i];
                    if (r.type === 1 && r.selectorText && r.style) {
                        var ff = r.style.getPropertyValue('font-family');
                        if (!ff || ff.indexOf(FAM) !== -1) continue;
                        var bang = r.style.getPropertyPriority('font-family') ? ' !important' : '';
                        // A mono stack must stay mono even for Arabic glyphs inside
                        // code; icon/math faces map codepoints privately; CSS-wide
                        // keywords can't take a prefix. These are still re-declared
                        // VERBATIM, in place: every font-family rule is copied in its
                        // original order, so a prefixed copy of an earlier rule can't
                        // overtake a later mono rule it used to lose to
                        // (e.g. class="font-claude-response font-mono").
                        var keep = /mono|icon|katex|emoji|math/i.test(ff) ||
                            /^\s*(inherit|initial|unset|revert|revert-layer)\s*$/i.test(ff);
                        css.push(prefix + r.selectorText + '{font-family:' + (keep ? '' : '"' + FAM + '",') + ff + bang + '}' + suffix);
                    } else if (r.cssRules && r.cssRules.length) {
                        // claude.ai (Tailwind v4) keeps nearly every font-family inside
                        // @layer base/components/utilities. Re-entering the same named
                        // layer keeps each copy in its original cascade layer; anonymous
                        // layers can't be re-entered and are skipped.
                        var at = '';
                        if (typeof CSSLayerBlockRule !== 'undefined' && r instanceof CSSLayerBlockRule) {
                            if (r.name) at = '@layer ' + r.name;
                        } else if (typeof CSSScopeRule !== 'undefined' && r instanceof CSSScopeRule) {
                            // A prelude-less @scope is bound to its <style>'s parent;
                            // a copy in our sheet would widen it to the whole page.
                            if (r.start) at = '@scope (' + r.start + ')' + (r.end ? ' to (' + r.end + ')' : '');
                        } else if (typeof CSSContainerRule !== 'undefined' && r instanceof CSSContainerRule) {
                            at = '@container ' + r.conditionText;
                        } else if (r.type === 12) {
                            at = '@supports ' + r.conditionText;
                        } else if (r.type === 4) {
                            at = '@media ' + r.conditionText;
                        }
                        if (at) scanRules(r.cssRules, prefix + at + '{', '}' + suffix);
                    }
                }
            }
            for (var si = 0; si < document.styleSheets.length; si++) {
                var sheet = document.styleSheets[si];
                if (sheet.ownerNode && sheet.ownerNode.id === CUSTOM_FONT_STYLE_ID) continue;
                var rules;
                try { rules = sheet.cssRules; } catch (e) { continue; } // cross-origin
                if (rules) scanRules(rules, '', '');
            }

            // (Re-)append so the shadow sheet stays behind late-loaded chunk CSS.
            writeCustomFontSheet(css.join(''));
        }

        function init() {
            if (CUSTOM_FONT) {
                var applyFont = CUSTOM_FONT_PLACEMENT === 'settings' ? injectCustomFontSlot : injectCustomFont;
                applyFont();
                // The SPA's stylesheets stream in after DOMContentLoaded; re-scan on a
                // tapering schedule instead of observing (cheap, self-terminating).
                [1500, 4000, 10000, 25000].forEach(function(d) { setTimeout(applyFont, d); });
                if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
                    document.fonts.ready.then(function() { applyFont(); });
                }
            }
            if (!RTL_TEXT) return;
            createRtlFixer({ managed: 'data-rtl-managed', inner: 'data-rtl-inner',
                             split: 'data-rtl-split', styleId: 'claude-rtl-styles' }).start();
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', init);
        } else { init(); }
    } catch(e) { console.error('[Claude RTL]', e); }
})();

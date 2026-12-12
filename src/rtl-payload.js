;(function() {
    'use strict';
    if (typeof document === 'undefined') return;
    // Once-per-window guard. The payload is prepended to EVERY renderer chunk and a
    // window loads many; without this each would register its own observer/listener.
    if (window.__claudeRtlInit) return;
    window.__claudeRtlInit = true;
    try {
        // --- WHAT CLAUDE DOES, AND WHAT IS LEFT FOR US ---
        // Measured 2026-12 on the Chat and Code tabs (docs/rtl-relevance-report.md):
        // Claude directs paragraphs, headings, quotes, lists, tables, user messages, the
        // message box (per line) and chat titles, and keeps code, math and arithmetic LTR.
        // It decides by the FIRST strong letter, so a Hebrew block that opens with a Latin
        // word or a URL, a list whose first item does, and a table whose first header does,
        // all come out LTR. This payload corrects only those blocks.
        //
        // Rules: a block Claude already made RTL is never touched; only attributes are
        // written, never text or nodes (React owns them); live editors are left alone
        // (issue #33). MANAGED_FLAG marks a dir we set and stores the one it replaced.
        var MANAGED_FLAG = 'data-rtl-managed';
        var INNER_FLAG = 'data-rtl-inner';
        var SPLIT_FLAG = 'data-rtl-split';
        var BLOCK_SEL = 'p,h1,h2,h3,h4,h5,h6,blockquote,dt,dd,summary,figcaption';
        var LIST_SEL = 'ul,ol';
        var LEAF_SEL = 'span,div,a,button,label';
        var SKIP_SEL = '[contenteditable="true"],[contenteditable=""],[contenteditable="plaintext-only"],.ProseMirror,[role="textbox"],pre,code,.katex,svg,script,style';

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

        function setAttr(el, name, value) {
            if (el.getAttribute(name) !== value) el.setAttribute(name, value);
        }

        function stampRtl(el) {
            if (el.getAttribute('dir') === 'rtl') return;
            el.setAttribute(MANAGED_FLAG, el.getAttribute('dir') || '');
            el.setAttribute('dir', 'rtl');
        }

        function unstamp(el) {
            if (!el.hasAttribute(MANAGED_FLAG)) return;
            var was = el.getAttribute(MANAGED_FLAG);
            el.removeAttribute(MANAGED_FLAG);
            if (was) el.setAttribute('dir', was); else el.removeAttribute('dir');
        }

        // Already RTL, and not because of us: Claude got it right.
        function isNativeRtl(el) {
            return !el.hasAttribute(MANAGED_FLAG) && getComputedStyle(el).direction === 'rtl';
        }

        // --- PURE DETECTION CORE (inlined from src/rtl-core.js by build-payload.ps1) ---
        /*__RTL_CORE__*/
        // --- END PURE DETECTION CORE ---

        // Text that counts for direction: no code, math or nested lists.
        function proseText(el) {
            var out = '';
            for (var n = el.firstChild; n; n = n.nextSibling) {
                if (n.nodeType === 3) out += n.nodeValue;
                else if (n.nodeType === 1) {
                    if (n.tagName === 'BR') out += '\n';
                    else if (!/^(CODE|PRE|UL|OL)$/.test(n.tagName) && !n.classList.contains('katex')) out += proseText(n);
                }
            }
            return out;
        }

        function fixBlock(el) {
            if (el.closest(SKIP_SEL) || isNativeRtl(el)) return;
            // A quote sides with its first paragraph, as in Claude's own rule.
            var quote = el.tagName === 'BLOCKQUOTE';
            var text = proseText(quote && el.firstElementChild || el);
            // Lines in both scripts: no single direction is right, so each line picks its own.
            if (hasRTL(text) && !quote && text.indexOf('\n') !== -1 && hasMixedLines(text)) {
                unstamp(el);
                setAttr(el, SPLIT_FLAG, '1');
                return;
            }
            el.removeAttribute(SPLIT_FLAG);
            if (textDir(text, el.hasAttribute(MANAGED_FLAG)) === 'rtl') stampRtl(el); else unstamp(el);
        }

        // An item or cell whose own text runs against its list or table. It keeps its
        // bullet / column side, only the reading order inside it changes.
        function setInner(el, dir) {
            var now = el.getAttribute(INNER_FLAG);
            if (now && dir && now.indexOf(dir) === 0) return;
            el.removeAttribute(INNER_FLAG);
            // "-start": no explicit alignment ("|:-:|"), so hold it to the column's side.
            if (dir) el.setAttribute(INNER_FLAG, dir + (getComputedStyle(el).textAlign === 'start' ? '-start' : ''));
        }

        function fixList(el) {
            if (el.closest(SKIP_SEL) || isNativeRtl(el)) return;
            var items = Array.from(el.children).filter(function(c) { return c.tagName === 'LI'; });
            var was = el.hasAttribute(MANAGED_FLAG);
            var dirs = items.map(function(li) { return textDir(proseText(li), was); });
            var side = majorityDir(dirs);
            // A tie keeps what we had, or follows the RTL list around this one.
            if (!side && (was || el.parentElement.closest('[' + MANAGED_FLAG + ']'))) side = 'rtl';
            var rtl = side === 'rtl' && dirs.indexOf('rtl') !== -1;
            if (rtl) stampRtl(el); else unstamp(el);
            items.forEach(function(li, i) { setInner(li, rtl && dirs[i] === 'ltr' ? 'ltr' : null); });
        }

        function fixTable(t) {
            if (t.closest(SKIP_SEL) || isNativeRtl(t)) return;
            var rows = Array.from(t.rows);
            if (!rows.length) return;
            function dirOf(cell) { return cell ? cellDir(proseText(cell)) : null; }
            var header = Array.from(rows[0].cells).map(dirOf);
            var firstCol = rows.slice(1).map(function(r) { return dirOf(r.cells[0]); });
            var rtl = tableDirFromCells(header, firstCol) === 'rtl';
            if (rtl) stampRtl(t); else unstamp(t);
            rows.forEach(function(r) {
                Array.from(r.cells).forEach(function(cell) {
                    var d = textDir(proseText(cell));
                    setInner(cell, d && d !== (rtl ? 'rtl' : 'ltr') ? d : null);
                });
            });
        }

        // The few labels Claude leaves without any dir. Text-only elements, so no icon or
        // button inside them can change sides.
        function fixLeaf(el) {
            if (el.childElementCount || !hasRTL(el.textContent)) { unstamp(el); return; }
            if (el.closest(SKIP_SEL)) return;
            var host = el.parentElement && el.parentElement.closest('[dir]');
            if (host && host !== document.documentElement && host !== document.body) return;
            if (el.hasAttribute('dir') && !el.hasAttribute(MANAGED_FLAG)) return;
            if (isNativeRtl(el)) return;
            if (textDir(el.textContent) === 'rtl') stampRtl(el); else unstamp(el);
        }

        // Claude stamps a dir on every block and list of real content, and on the box
        // around each table. Without one it is interface (the sidebar is a <ul> too), and
        // flipping that would move icons and menus, so there only plain text is corrected.
        function fixOne(el) {
            if (el.matches('table')) {
                var box = el.parentElement && el.parentElement.closest('[dir]');
                if (box && box !== document.documentElement && box !== document.body) fixTable(el);
            }
            else if (el.hasAttribute('dir') && el.matches(LIST_SEL)) fixList(el);
            else if (el.hasAttribute('dir') && el.matches(BLOCK_SEL)) fixBlock(el);
            else if (!el.matches(LIST_SEL)) fixLeaf(el);
        }

        var ALL_SEL = [BLOCK_SEL, LIST_SEL, 'table', LEAF_SEL].join(',');

        function injectStyles() {
            if (document.getElementById('claude-rtl-styles')) return;
            var s = document.createElement('style');
            s.id = 'claude-rtl-styles';
            s.textContent = [
                '[data-rtl-managed][dir="rtl"]{direction:rtl!important;unicode-bidi:isolate!important}',
                '[data-rtl-split]{unicode-bidi:plaintext!important;text-align:start!important;padding-inline-end:0!important}',
                // Reading order follows the item, alignment stays with the list / table.
                '[data-rtl-inner^="ltr"]{unicode-bidi:plaintext!important}[data-rtl-inner="ltr-start"]{text-align:right!important}',
                '[data-rtl-inner^="rtl"]{direction:rtl!important}[data-rtl-inner="rtl-start"]{text-align:left!important}',
                '[data-rtl-inner]>ul,[data-rtl-inner]>ol{text-align:start}',
                // Blocks we turned RTL must not pull their code along.
                '[data-rtl-managed] pre{direction:ltr;text-align:left}'
            ].join('');
            document.head.appendChild(s);
        }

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
            if (RTL_TEXT) injectStyles();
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
            document.querySelectorAll(ALL_SEL).forEach(fixOne);

            // Observer callbacks run before the browser paints, so fixing right here (no
            // timer) means a streamed block is never shown in the wrong direction first.
            // Only attributes are written, and only when they change, so it can't loop.
            var obs = new MutationObserver(function(muts) {
                var todo = new Set();
                function add(el) {
                    if (!el || el.nodeType !== 1 || el.closest(SKIP_SEL)) return;
                    if (el.matches(ALL_SEL)) todo.add(el);
                    // The text also decides for every block, list and table around it.
                    var up = el.closest(BLOCK_SEL + ',' + LIST_SEL + ',table');
                    while (up) {
                        todo.add(up);
                        up = up.parentElement && up.parentElement.closest(BLOCK_SEL + ',' + LIST_SEL + ',table');
                    }
                }
                muts.forEach(function(m) {
                    var host = m.target.nodeType === 1 ? m.target : m.target.parentElement;
                    // Typing: cut editor records at intake (issue #33).
                    if (!host || host.closest(SKIP_SEL)) return;
                    add(host);
                    m.addedNodes.forEach(function(n) {
                        if (n.nodeType !== 1) return;
                        add(n);
                        n.querySelectorAll(ALL_SEL).forEach(function(d) { todo.add(d); });
                    });
                });
                todo.forEach(fixOne);
            });
            // 'dir' too: React may set its own value again on a block we corrected.
            obs.observe(document.body, { childList: true, subtree: true, characterData: true,
                                         attributes: true, attributeFilter: ['dir'] });
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', init);
        } else { init(); }
    } catch(e) { console.error('[Claude RTL]', e); }
})();

// rtl-dom.js -- the DOM layer of the RTL fix, shared by the Claude Desktop patch and
// the Chrome extension. Inlined right after shared/rtl-core.js (whose functions it
// uses) by both builds; see the header of rtl-core.js. Defines one name,
// createRtlFixer, so it cannot clash with the wrapper around it.
//
// What Claude does, and what is left for us (measured 2026-12 on the Chat and Code
// tabs, docs/rtl-relevance-report.md): claude.ai directs paragraphs, headings, quotes,
// lists, tables, user messages, the message box (per line) and chat titles, and keeps
// code, math and arithmetic LTR. It decides by the FIRST strong letter, so a Hebrew
// block that opens with a Latin word or a URL, a list whose first item does, and a
// table whose first header does, all come out LTR. This corrects only those blocks.
//
// Rules: a block Claude already made RTL is never touched; only attributes are
// written, never text or nodes (React owns them); live editors, code and math are
// left alone (issue #33).
//
// createRtlFixer(names) -> { start(), stop() }
//   names.managed  attribute marking a dir we set; holds the value it replaced
//   names.inner    a list item or cell that reads against its list / table
//   names.split    a block whose lines each pick their own direction
//   names.styleId  id of the <style> element that gives those attributes effect
// start() adds the style, fixes the page and watches it; stop() undoes all of it.
// Both are idempotent. Keep this file ASCII-only (see rtl-core.js).
function createRtlFixer(names) {
    var MANAGED = names.managed;
    var INNER = names.inner;
    var SPLIT = names.split;

    var BLOCKS = 'p,h1,h2,h3,h4,h5,h6,blockquote,dt,dd,summary,figcaption';
    var LISTS = 'ul,ol';
    var CONTAINERS = BLOCKS + ',' + LISTS + ',table';
    var ALL = CONTAINERS + ',span,div,a,button,label';
    var SKIP = '[contenteditable="true"],[contenteditable=""],[contenteditable="plaintext-only"],' +
        '.ProseMirror,[role="textbox"],pre,code,.katex,svg,script,style';

    var CSS = [
        '[' + MANAGED + '][dir="rtl"]{direction:rtl!important;unicode-bidi:isolate!important}',
        // Lines in both scripts: each line picks its own side.
        '[' + SPLIT + ']{unicode-bidi:plaintext!important;text-align:start!important;padding-inline-end:0!important}',
        // Reading order follows the item, alignment stays with the list / table.
        '[' + INNER + '^="ltr"]{unicode-bidi:plaintext!important}',
        '[' + INNER + '="ltr-start"]{text-align:right!important}',
        '[' + INNER + '^="rtl"]{direction:rtl!important}',
        '[' + INNER + '="rtl-start"]{text-align:left!important}',
        '[' + INNER + ']>ul,[' + INNER + ']>ol{text-align:start!important}',
        // Blocks turned RTL must not pull their code along.
        '[' + MANAGED + '] pre{direction:ltr!important;text-align:left!important}'
    ].join('\n');

    function stamp(el) {
        if (el.getAttribute('dir') === 'rtl') return;
        el.setAttribute(MANAGED, el.getAttribute('dir') || '');
        el.setAttribute('dir', 'rtl');
    }

    function unstamp(el) {
        if (!el.hasAttribute(MANAGED)) return;
        var was = el.getAttribute(MANAGED);
        el.removeAttribute(MANAGED);
        if (was) el.setAttribute('dir', was);
        else el.removeAttribute('dir');
    }

    // Already RTL, and not because of us: Claude got it right.
    function isNativeRtl(el) {
        if (el.hasAttribute(MANAGED)) return false;
        var dir = el.getAttribute('dir');
        if (dir === 'rtl' || dir === 'ltr') return dir === 'rtl';
        return getComputedStyle(el).direction === 'rtl';
    }

    // The nearest dir around an element, ignoring the page-wide one on <html> / <body>.
    function dirHost(el) {
        var host = el.parentElement && el.parentElement.closest('[dir]');
        return host && host !== document.documentElement && host !== document.body ? host : null;
    }

    // Text that counts for direction: no code, math or nested lists, and no inline span
    // with its own dir (the source chips, "github", are <span dir="auto">): the browser
    // isolates those from the block's direction, so they must not vote either.
    function proseText(el) {
        var out = '';
        for (var n = el.firstChild; n; n = n.nextSibling) {
            if (n.nodeType === 3) out += n.nodeValue;
            else if (n.nodeType !== 1) continue;
            else if (n.tagName === 'BR') out += '\n';
            else if (!n.matches('code,pre,ul,ol,.katex,span[dir]')) out += proseText(n);
        }
        return out;
    }

    // The block right before (else after) a list reads RTL: the list belongs to it.
    function besideRtl(el) {
        var near = el.previousElementSibling || el.nextElementSibling;
        return !!near && getComputedStyle(near).direction === 'rtl';
    }

    function fixBlock(el) {
        if (isNativeRtl(el)) return;
        // A quote sides with its first paragraph, as in Claude's own rule.
        var quote = el.tagName === 'BLOCKQUOTE';
        var text = proseText((quote && el.firstElementChild) || el);
        // Lines in both scripts: no single direction is right, so each line picks its own.
        if (!quote && text.indexOf('\n') !== -1 && hasRTL(text) && hasMixedLines(text)) {
            unstamp(el);
            if (!el.hasAttribute(SPLIT)) el.setAttribute(SPLIT, '');
            return;
        }
        el.removeAttribute(SPLIT);
        if (textDir(text, el.hasAttribute(MANAGED)) === 'rtl') stamp(el);
        else unstamp(el);
    }

    // An item or cell keeps its bullet / column side; only the order inside it changes.
    function setInner(el, dir) {
        var now = el.getAttribute(INNER);
        if (now && dir && now.indexOf(dir) === 0) return;
        el.removeAttribute(INNER);
        // "-start": no explicit alignment ("|:-:|"), so hold it to the column's side.
        if (dir) el.setAttribute(INNER, dir + (getComputedStyle(el).textAlign === 'start' ? '-start' : ''));
    }

    function fixList(el) {
        if (isNativeRtl(el)) return;
        var items = Array.prototype.filter.call(el.children, function (c) { return c.tagName === 'LI'; });
        var was = el.hasAttribute(MANAGED);
        var dirs = items.map(function (li) { return textDir(proseText(li), was); });
        var side = majorityDir(dirs);
        // A tie keeps what we had, or follows the RTL list or the RTL heading /
        // paragraph around this one.
        if (!side && (was || el.parentElement.closest('[' + MANAGED + ']') || besideRtl(el))) side = 'rtl';
        var rtl = side === 'rtl' && dirs.indexOf('rtl') !== -1;
        if (rtl) stamp(el);
        else unstamp(el);
        items.forEach(function (li, i) { setInner(li, rtl && dirs[i] === 'ltr' ? 'ltr' : null); });
    }

    function fixTable(table) {
        if (isNativeRtl(table)) return;
        var rows = Array.prototype.slice.call(table.rows);
        if (!rows.length) return;
        function dirOf(cell) { return cell ? cellDir(proseText(cell)) : null; }
        var header = Array.prototype.map.call(rows[0].cells, dirOf);
        var firstCol = rows.slice(1).map(function (r) { return dirOf(r.cells[0]); });
        var side = tableDirFromCells(header, firstCol) || 'ltr';
        if (side === 'rtl') stamp(table);
        else unstamp(table);
        rows.forEach(function (row) {
            Array.prototype.forEach.call(row.cells, function (cell) {
                var d = textDir(proseText(cell));
                setInner(cell, d && d !== side ? d : null);
            });
        });
    }

    // The few labels Claude leaves without any dir. Text-only, so no icon can change sides.
    function fixLeaf(el) {
        if (el.childElementCount || !hasRTL(el.textContent)) {
            unstamp(el);
            return;
        }
        if (dirHost(el) || (el.hasAttribute('dir') && !el.hasAttribute(MANAGED)) || isNativeRtl(el)) return;
        if (textDir(el.textContent) === 'rtl') stamp(el);
        else unstamp(el);
    }

    // Claude stamps a dir on every block and list of real content, and on the box around
    // each table. Without one it is interface (the sidebar is a <ul> too), and flipping
    // that would move icons and menus, so there only plain text is corrected.
    function fixOne(el) {
        if (!el.isConnected || el.closest(SKIP)) return;
        if (el.matches('table')) {
            if (dirHost(el)) fixTable(el);
        } else if (el.hasAttribute('dir') && el.matches(LISTS)) fixList(el);
        else if (el.hasAttribute('dir') && el.matches(BLOCKS)) fixBlock(el);
        else if (!el.matches(LISTS)) fixLeaf(el);
    }

    var observer = null;

    function fixAll(elements) {
        elements.forEach(function (el) {
            try {
                fixOne(el);
            } catch (e) {
                /* never break the page over one element */
            }
        });
        if (observer) observer.takeRecords(); // forget the attributes just written
    }

    // Observer callbacks run before the browser paints, so fixing right here (no timer)
    // means a streamed block is never shown in the wrong direction first.
    function onMutations(records) {
        var todo = new Set();
        function add(el) {
            if (el.matches(ALL)) todo.add(el);
            // The text also decides for every block, list and table around it.
            for (var up = el.closest(CONTAINERS); up; up = up.parentElement && up.parentElement.closest(CONTAINERS)) {
                todo.add(up);
            }
        }
        records.forEach(function (r) {
            var host = r.target.nodeType === 1 ? r.target : r.target.parentElement;
            if (!host || host.closest(SKIP)) return; // typing: drop editor records right away
            // Our own writes never get here (see takeRecords in fixAll), so this is
            // Claude's: if it now says RTL itself, the block is Claude's again.
            if (r.type === 'attributes' && host.getAttribute('dir') === 'rtl') host.removeAttribute(MANAGED);
            add(host);
            r.addedNodes.forEach(function (n) {
                if (n.nodeType !== 1) return;
                add(n);
                n.querySelectorAll(ALL).forEach(function (d) { todo.add(d); });
            });
        });
        fixAll(todo);
    }

    function addStyle() {
        if (document.getElementById(names.styleId)) return;
        var s = document.createElement('style');
        s.id = names.styleId;
        s.textContent = CSS;
        (document.head || document.documentElement).appendChild(s);
    }

    function start() {
        if (observer || !document.body) return;
        addStyle();
        observer = new MutationObserver(onMutations);
        // 'dir' too: React may set its own value again on a block we corrected.
        observer.observe(document.body, {
            childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['dir']
        });
        fixAll(document.querySelectorAll(ALL));
    }

    function stop() {
        if (!observer) return;
        observer.disconnect();
        observer = null;
        document.querySelectorAll('[' + MANAGED + ']').forEach(unstamp);
        [INNER, SPLIT].forEach(function (attr) {
            document.querySelectorAll('[' + attr + ']').forEach(function (el) { el.removeAttribute(attr); });
        });
        var s = document.getElementById(names.styleId);
        if (s) s.remove();
    }

    return { start: start, stop: stop, css: CSS };
}

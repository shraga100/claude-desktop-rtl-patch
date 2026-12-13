'use strict';

// Inlines the shared code (shared/) into a product's source file, at its markers.
// The one implementation for both products:
//   - tools/build-payload.ps1 runs it as a CLI for src/rtl-payload.js and
//     src/hebrew-ui.js before embedding them in patch.ps1;
//   - extension/tools/build.mjs uses inlineShared() for the extension's scripts;
//   - the unit tests of both use requireInlined() / inlineFile() to test the sources.
//
// Each marker stands for a fixed list of files of shared/, in order. A shared file's
// module.exports guard (kept for its own unit tests) is cut off: in the products it
// would at best do nothing, and in a page's main world it could touch a global
// `module` of the page. A wrapper exports what its own tests need itself.
//
// CLI:  node tools/shared-inline.cjs <file> [<out>]   -> the inlined file, to <out>
//       (UTF-8, LF) or to stdout

const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');

const SHARED_DIR = path.join(__dirname, '..', 'shared');

const MARKERS = {
    '/*__RTL_SHARED__*/': ['rtl-core.js', 'rtl-dom.js'],
    '/*__FONT_SHARED__*/': ['font-core.js'],
    '/*__HEBREW_UI_SHARED__*/': ['hebrew-ui-core.js'],
};

const GUARD = 'if (typeof module !==';

function readLf(file) {
    return fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');
}

/** The code a marker stands for: its shared files, guards cut off. */
function sharedCode(marker) {
    return MARKERS[marker].map((name) => {
        let code = readLf(path.join(SHARED_DIR, name));
        const guard = code.indexOf(GUARD);
        if (guard >= 0) code = code.slice(0, guard);
        return code.trimEnd();
    }).join('\n\n');
}

/** `code` with every marker it holds replaced by the shared code. Each may appear once. */
function inlineShared(code, label) {
    let out = code;
    for (const marker of Object.keys(MARKERS)) {
        const count = out.split(marker).length - 1;
        if (count > 1) throw new Error(`${label || 'source'}: ${marker} appears ${count} times`);
        // A function, so '$' in the shared code is never read as a replacement pattern.
        if (count === 1) out = out.replace(marker, () => sharedCode(marker));
    }
    return out;
}

function inlineFile(file) {
    return inlineShared(readLf(file), path.basename(file));
}

/** require() for a source file with markers: it is inlined first, then loaded. */
function requireInlined(file) {
    const abs = path.resolve(file);
    const m = new Module(abs, module);
    m.filename = abs;
    m.paths = Module._nodeModulePaths(path.dirname(abs));
    m._compile(inlineFile(abs), abs);
    return m.exports;
}

module.exports = { MARKERS, sharedCode, inlineShared, inlineFile, requireInlined };

if (require.main === module) {
    const file = process.argv[2];
    if (!file) {
        process.stderr.write('usage: node tools/shared-inline.cjs <file> [<out>]\n');
        process.exit(2);
    }
    try {
        const code = inlineFile(file);
        if (process.argv[3]) fs.writeFileSync(process.argv[3], code, 'utf8');
        else process.stdout.write(code);
    } catch (err) {
        process.stderr.write(`${err.message}\n`);
        process.exit(1);
    }
}

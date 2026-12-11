'use strict';

// Diff two fp-lab runs:  node tools/fp-lab/compare.cjs <labelA> <labelB> [out.md]
// Labels are file names under results/ (without .json). Prints a Markdown report
// of every JS-visible value and every request header that differs.

const fs = require('node:fs');
const path = require('node:path');

const [a, b, outFile] = process.argv.slice(2);
if (!a || !b) { console.error('usage: node compare.cjs <labelA> <labelB> [out.md]'); process.exit(2); }
const load = l => JSON.parse(fs.readFileSync(path.join(__dirname, 'results', l + '.json'), 'utf8'));
const A = load(a), B = load(b);

// Per-run noise, not fingerprint.
const IGNORE = [/^collectedAt$/, /^href$/, /^document\.cookie$/];

function flatten(obj, prefix, out) {
    if (obj && typeof obj === 'object' && !Array.isArray(obj)) {
        for (const k of Object.keys(obj)) flatten(obj[k], prefix ? prefix + '.' + k : k, out);
    } else {
        out[prefix] = JSON.stringify(obj);
    }
    return out;
}

function requestsByKind(run) {
    const seen = {};
    const out = {};
    for (const r of run.requests) {
        const k = r.kind;
        seen[k] = (seen[k] || 0) + 1;
        const key = seen[k] > 1 ? k + '#' + seen[k] : k;
        const h = {};
        for (const [name, value] of r.headers) h[name.toLowerCase()] = value;
        delete h.cookie;
        out[key] = { order: r.headers.map(([n]) => n).filter(n => n.toLowerCase() !== 'cookie').join(', '), headers: h, http: r.httpVersion };
    }
    return out;
}

const esc = s => String(s === undefined ? '(absent)' : s).replace(/\|/g, '\\|').replace(/\n/g, ' ');
const lines = [];
lines.push(`# fp-lab: \`${a}\` vs \`${b}\``, '');

// JS-visible values.
const fa = flatten(A.js || {}, '', {}), fb = flatten(B.js || {}, '', {});
const keys = [...new Set([...Object.keys(fa), ...Object.keys(fb)])].filter(k => !IGNORE.some(re => re.test(k))).sort();
const diff = keys.filter(k => fa[k] !== fb[k]);
lines.push(`## JS-visible values: ${diff.length} of ${keys.length} differ`, '');
if (diff.length) {
    lines.push(`| Key | ${a} | ${b} |`, '| :--- | :--- | :--- |');
    for (const k of diff) lines.push(`| \`${k}\` | ${esc(fa[k])} | ${esc(fb[k])} |`);
    lines.push('');
}

// Request headers, per request kind.
const ra = requestsByKind(A), rb = requestsByKind(B);
const kinds = [...new Set([...Object.keys(ra), ...Object.keys(rb)])];
lines.push('## Request headers', '');
for (const k of kinds) {
    const x = ra[k], y = rb[k];
    if (!x || !y) { lines.push(`- **${k}**: only in ${x ? a : b}`); continue; }
    const names = [...new Set([...Object.keys(x.headers), ...Object.keys(y.headers)])].sort();
    const d = names.filter(n => x.headers[n] !== y.headers[n]);
    const orderSame = x.order.toLowerCase() === y.order.toLowerCase();
    lines.push(`### ${k}: ${d.length} header(s) differ${orderSame ? '' : ', order differs'}`, '');
    if (d.length) {
        lines.push(`| Header | ${a} | ${b} |`, '| :--- | :--- | :--- |');
        for (const n of d) lines.push(`| \`${n}\` | ${esc(x.headers[n])} | ${esc(y.headers[n])} |`);
        lines.push('');
    }
    if (!orderSame) lines.push(`- order ${a}: ${x.order}`, `- order ${b}: ${y.order}`, '');
}

const report = lines.join('\n');
if (outFile) fs.writeFileSync(outFile, report);
console.log(report);

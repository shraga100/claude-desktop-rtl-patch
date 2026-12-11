'use strict';

// Local browser-fingerprint lab: records everything a browser sends or exposes,
// so the built-in (preview) browser can be compared with a real Chrome.
//
//   node tools/fp-lab/server.cjs [port]        (default 7777, localhost only)
//   open http://localhost:7777/?label=<name>   in each browser
//   node tools/fp-lab/compare.cjs <a> <b>      diff two saved runs
//
// Per run it logs every HTTP request (raw header order and case, client hints,
// Sec-Fetch-*) for the document, its subresources, an iframe and a worker, plus
// the JS-visible fingerprint the page collects (probe.js). Each run is saved to
// results/<label>.json. No dependencies, nothing leaves this machine.

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

const PORT = Number(process.argv[2] || process.env.PORT || 7777);
const DIR = __dirname;
const RESULTS = path.join(DIR, 'results');
fs.mkdirSync(RESULTS, { recursive: true });

// Ask for every client hint; the critical ones make Chrome retry the first
// navigation with them, so even the document request carries them.
const ACCEPT_CH = ['Sec-CH-UA', 'Sec-CH-UA-Mobile', 'Sec-CH-UA-Platform', 'Sec-CH-UA-Platform-Version',
    'Sec-CH-UA-Arch', 'Sec-CH-UA-Bitness', 'Sec-CH-UA-Model', 'Sec-CH-UA-Full-Version',
    'Sec-CH-UA-Full-Version-List', 'Sec-CH-UA-WoW64', 'Sec-CH-UA-Form-Factors',
    'Sec-CH-Prefers-Color-Scheme', 'Sec-CH-Prefers-Reduced-Motion', 'Sec-CH-Prefers-Reduced-Transparency',
    'Sec-CH-Viewport-Width', 'Sec-CH-Viewport-Height', 'Sec-CH-DPR', 'Sec-CH-Device-Memory',
    'Device-Memory', 'DPR', 'Viewport-Width', 'Width', 'ECT', 'RTT', 'Downlink', 'Save-Data'].join(', ');
const CRITICAL_CH = 'Sec-CH-UA-Full-Version-List, Sec-CH-UA-Platform-Version, Sec-CH-UA-Arch, Sec-CH-UA-Bitness, Sec-CH-UA-Model, Sec-CH-UA-WoW64';

const runs = new Map(); // run id -> { label, started, requests: [], js: null }

function getRun(id) {
    if (!runs.has(id)) runs.set(id, { label: null, started: new Date().toISOString(), requests: [], js: null });
    return runs.get(id);
}

function pairs(raw) {
    const out = [];
    for (let i = 0; i < raw.length; i += 2) out.push([raw[i], raw[i + 1]]);
    return out;
}

function save(id) {
    const run = runs.get(id);
    if (!run || !run.label) return null;
    const file = path.join(RESULTS, run.label.replace(/[^\w.-]/g, '_') + '.json');
    fs.writeFileSync(file, JSON.stringify({ runId: id, ...run }, null, 2));
    return file;
}

const TINY_PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=', 'base64');

function send(res, status, type, body, extra) {
    res.writeHead(status, Object.assign({ 'Content-Type': type, 'Cache-Control': 'no-store' }, extra || {}));
    res.end(body);
}

const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://localhost');
    const runId = url.searchParams.get('run');
    const record = {
        t: new Date().toISOString(), method: req.method, path: url.pathname + url.search,
        httpVersion: req.httpVersion, remote: req.socket.remoteAddress, headers: pairs(req.rawHeaders)
    };

    // Document: a fresh run id per navigation (the Critical-CH retry reuses it via
    // the cookie set on the first response).
    if (url.pathname === '/' && req.method === 'GET') {
        const label = (url.searchParams.get('label') || 'run').slice(0, 60);
        const cookie = /(?:^|;\s*)fp_run=([\w-]+)/.exec(req.headers.cookie || '');
        let id = cookie && runs.has(cookie[1]) && !runs.get(cookie[1]).js ? cookie[1] : crypto.randomUUID();
        const run = getRun(id);
        run.label = label;
        run.requests.push(Object.assign(record, { kind: 'document' }));
        const html = fs.readFileSync(path.join(DIR, 'index.html'), 'utf8').replace(/__RUN__/g, id).replace(/__LABEL__/g, label);
        return send(res, 200, 'text/html; charset=utf-8', html, {
            'Accept-CH': ACCEPT_CH, 'Critical-CH': CRITICAL_CH,
            'Permissions-Policy': 'ch-ua-full-version-list=*, ch-ua-platform-version=*, ch-ua-arch=*, ch-ua-bitness=*, ch-ua-model=*, ch-ua-wow64=*, ch-ua-form-factors=*',
            'Set-Cookie': 'fp_run=' + id + '; Path=/; SameSite=Lax'
        });
    }

    if (runId && runs.has(runId)) {
        const run = runs.get(runId);
        if (url.pathname === '/collect' && req.method === 'POST') {
            let body = '';
            req.on('data', c => { body += c; if (body.length > 20e6) req.destroy(); });
            req.on('end', () => {
                try { run.js = JSON.parse(body); } catch (e) { run.js = { parseError: String(e) }; }
                const file = save(runId);
                console.log('[fp-lab] saved', run.label, '->', file);
                send(res, 200, 'application/json', JSON.stringify({ ok: true, file }));
            });
            return;
        }
        const kind = url.searchParams.get('kind') || url.pathname;
        run.requests.push(Object.assign(record, { kind }));
        if (url.pathname === '/sub/img.png') return send(res, 200, 'image/png', TINY_PNG);
        if (url.pathname === '/sub/style.css') return send(res, 200, 'text/css', '/* probe */');
        if (url.pathname === '/sub/script.js') return send(res, 200, 'text/javascript', 'window.__subScript = 1;');
        if (url.pathname === '/sub/data') return send(res, 200, 'application/json', '{"ok":true}');
        if (url.pathname === '/sub/frame.html' || url.pathname === '/sub/worker.js') {
            const file = url.pathname.endsWith('.html') ? 'frame.html' : 'worker.js';
            const type = file.endsWith('.html') ? 'text/html; charset=utf-8' : 'text/javascript';
            return send(res, 200, type, fs.readFileSync(path.join(DIR, file), 'utf8').replace(/__RUN__/g, runId));
        }
    }

    if (url.pathname === '/probe.js') return send(res, 200, 'text/javascript', fs.readFileSync(path.join(DIR, 'probe.js'), 'utf8'));
    if (url.pathname === '/favicon.ico') return send(res, 204, 'image/x-icon', '');
    send(res, 404, 'text/plain', 'not found');
});

server.listen(PORT, '127.0.0.1', () => console.log('[fp-lab] http://localhost:' + PORT + '/?label=<name>  results: ' + RESULTS));

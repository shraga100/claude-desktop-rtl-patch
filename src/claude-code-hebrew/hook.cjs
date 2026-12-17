'use strict';
// claude-rtl-hebrew.cjs -- Claude Code hook that keeps the text Claude shows the
// user in Hebrew or Arabic (installed by the Claude RTL patch, option F / -ClaudeCodeHebrew).
// Runs on the node.exe the patch itself uses; starts in a few hundredths of a
// second, so it can run after every tool call.
//
// One script for four hook events; the first argument says which, the second
// the language ('he', the default, or 'ar'):
//   session  SessionStart      the Hebrew reminder (after a compaction, also a note
//                              that the summary being English changes nothing)
//   prompt   UserPromptSubmit  the reminder (plus a note when the message itself is
//                              mostly English: a pasted text or another session's brief)
//   post     PostToolUse       a warning quoting the last line Claude wrote if it was
//                              English, otherwise a short reminder every 4th tool call
//   stop     Stop              blocks a final answer written mostly in English and
//                              asks for it again in Hebrew (once per turn, never a loop)
//
// Writes ASCII-only JSON, so no console code page can garble the Hebrew. Never
// fails loudly: any error means no output and exit code 0.

const fs = require('fs');
const os = require('os');
const path = require('path');

const MIN_LATIN = 25;          // fewer Latin letters than this = not worth checking
const MAX_LATIN_SHARE = 0.5;   // Latin share of all letters above which the text counts as English
const REMIND_EVERY = 4;        // post: the routine reminder goes out on every Nth tool call
const TAIL_BYTES = 400000;

// The texts per language; the second argument picks one ('he' when missing).
const TEXTS = {
    he: {
        reminder: 'חובה לכתוב בעברית את כל הטקסט שהמשתמש רואה: התשובות, שורות ההתקדמות הקצרות בין הכלים, ' +
            'תיאורי הפקודות, שמות שלבי המשימה, תיבת הסיכום והתשובה הסופית — מהשורה הראשונה ועד האחרונה, ' +
            'גם כשהפלט של הכלים באנגלית. קוד, פקודות, הודעות commit, שמות קבצים ומזהים נשארים בשפת המקור.',
        // A conversation that opens in English tends to stay English, reminders or not.
        englishPrompt: 'שים לב: ההודעה הזו כתובה ברובה באנגלית, כנראה הנחיה שכתב סשן אחר או טקסט מודבק. ' +
            'זו לא סיבה לענות באנגלית: כבר השורה הראשונה שתכתוב, וכל שורה אחריה, בעברית.',
        // The summary a compaction writes is English.
        compact: 'הסיכום של השיחה עד כה כתוב באנגלית, כי כך נוצר בדחיסה. הוא לא משנה את שפת התשובות: ' +
            'המשך לכתוב למשתמש בעברית.',
        post: 'תזכורת: כל טקסט שהמשתמש רואה (שורות התקדמות, תיאורי פקודות, תשובה סופית) — בעברית.',
        postWarn: (line) => 'אזהרה: השורה האחרונה שכתבת למשתמש יצאה באנגלית ("' + line +
            '"). מעכשיו כתוב כל טקסט למשתמש בעברית בלבד.',
        stop: (line) => 'בדיקת שפה נכשלה: התשובה הסופית שכתבת למשתמש יצאה באנגלית ("' + line +
            '"). המשתמש דורש שכל טקסט גלוי — שורות התקדמות ותשובה סופית — יהיה בעברית. ' +
            'כתוב עכשיו את התשובה הסופית מחדש, כולה בעברית (קוד, פקודות, שמות קבצים ומזהים נשארים כמו שהם), ' +
            'בלי להריץ שוב כלים.'
    },
    ar: {
        reminder: 'يجب أن تكتب باللغة العربية كل نص يراه المستخدم: الإجابات، وأسطر التقدم القصيرة بين الأدوات، ' +
            'وأوصاف الأوامر، وأسماء خطوات المهمة، ومربع الملخص، والإجابة النهائية — من السطر الأول حتى الأخير، ' +
            'حتى عندما تكون مخرجات الأدوات بالإنجليزية. تبقى الشيفرة والأوامر ورسائل commit وأسماء الملفات والمعرّفات بلغتها الأصلية.',
        englishPrompt: 'انتبه: هذه الرسالة مكتوبة في معظمها بالإنجليزية، وغالبًا هي تعليمات كتبتها جلسة أخرى أو نص ملصق. ' +
            'هذا ليس سببًا للرد بالإنجليزية: من أول سطر تكتبه وكل سطر بعده، بالعربية.',
        compact: 'ملخص المحادثة حتى الآن مكتوب بالإنجليزية لأنه أُنشئ هكذا عند الضغط. هذا لا يغيّر لغة الإجابات: ' +
            'تابع الكتابة للمستخدم بالعربية.',
        post: 'تذكير: كل نص يراه المستخدم (أسطر التقدم، أوصاف الأوامر، الإجابة النهائية) — بالعربية.',
        postWarn: (line) => 'تحذير: آخر سطر كتبته للمستخدم خرج بالإنجليزية ("' + line +
            '"). من الآن اكتب كل نص للمستخدم بالعربية فقط.',
        stop: (line) => 'فشل فحص اللغة: الإجابة النهائية التي كتبتها للمستخدم خرجت بالإنجليزية ("' + line +
            '"). يطلب المستخدم أن يكون كل نص ظاهر — أسطر التقدم والإجابة النهائية — بالعربية. ' +
            'أعد كتابة الإجابة النهائية الآن كلها بالعربية (تبقى الشيفرة والأوامر وأسماء الملفات والمعرّفات كما هي)، ' +
            'دون تشغيل الأدوات مرة أخرى.'
    }
};

function textsFor(lang) {
    return Object.prototype.hasOwnProperty.call(TEXTS, lang) ? TEXTS[lang] : TEXTS.he;
}

function clean(text) {
    return text
        .replace(/```[\s\S]*?```/g, ' ')          // code blocks
        .replace(/`[^`]*`/g, ' ')                  // inline code
        .replace(/\]\([^)]*\)/g, ']')              // link targets
        .replace(/https?:\/\/\S+/g, ' ')           // URLs
        .replace(/\S*[\/\\._:=#@$<>{}]\S*/g, ' ')  // paths, files, identifiers
        .replace(/\b[A-Z0-9_]{2,}\b/g, ' ');       // ALLCAPS / acronyms
}

function isEnglish(text) {
    if (typeof text !== 'string' || !text) return false;
    const t = clean(text);
    // Hebrew and Arabic letters (Arabic, its supplement and presentation forms).
    const own = (t.match(/[\u0590-\u05ff\u0600-\u06ff\u0750-\u077f\ufb50-\ufdff\ufe70-\ufeff]/g) || []).length;
    const lat = (t.match(/[A-Za-z]/g) || []).length;
    return lat >= MIN_LATIN && lat / Math.max(1, own + lat) > MAX_LATIN_SHARE;
}

function isRealUserMessage(content) {
    if (typeof content === 'string') return true;
    return Array.isArray(content) && content.some(b => b && b.type === 'text');
}

// The last text Claude wrote in the current turn, read from the end of the
// transcript only (fast on huge transcripts), walking backwards until the
// user's last real message.
function lastAssistantText(file) {
    if (typeof file !== 'string' || !file) return null;
    let fd;
    try { fd = fs.openSync(file, 'r'); } catch (_) { return null; }
    let data, cut;
    try {
        const size = fs.fstatSync(fd).size;
        const start = Math.max(0, size - TAIL_BYTES);
        const buf = Buffer.alloc(size - start);
        let read = 0;
        while (read < buf.length) {
            const n = fs.readSync(fd, buf, read, buf.length - read, start + read);
            if (n <= 0) break;
            read += n;
        }
        data = buf.subarray(0, read).toString('utf8');
        cut = start > 0;
    } finally { fs.closeSync(fd); }
    const lines = data.split('\n');
    const first = cut ? 1 : 0;   // a cut first line is not JSON
    for (let i = lines.length - 1; i >= first; i--) {
        const line = lines[i];
        if (!/"type"\s*:\s*"(user|assistant)"/.test(line)) continue;
        let row;
        try { row = JSON.parse(line); } catch (_) { continue; }
        const content = row && row.message && row.message.content;
        if (row.type === 'user') {
            if (isRealUserMessage(content)) return null;
        } else if (row.type === 'assistant' && Array.isArray(content)) {
            const texts = content.filter(b => b && b.type === 'text' && typeof b.text === 'string' && b.text.trim());
            if (texts.length) return texts[texts.length - 1].text;
        }
    }
    return null;
}

// Tool calls per session, in a small file under %TEMP%. Returns the new count.
function bumpCounter(sessionId) {
    const sid = String(sessionId || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 80) || 'default';
    const dir = path.join(os.tmpdir(), 'claude-rtl-hebrew-hook');
    const file = path.join(dir, sid + '.count');
    let n = 0;
    try { n = parseInt(fs.readFileSync(file, 'ascii').trim(), 10) || 0; } catch (_) { n = 0; }
    n++;
    try {
        fs.mkdirSync(dir, { recursive: true });
        fs.writeFileSync(file, String(n), 'ascii');
    } catch (_) { }
    return n;
}

function firstLine(text, max) {
    return text.trim().split(/\r?\n/)[0].slice(0, max);
}

function asciiJson(value) {
    return JSON.stringify(value).replace(/[\u007f-\uffff]/g, c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
}

// Returns the hook's JSON output for this input, or null for none.
function respond(mode, data, lang) {
    const T = textsFor(lang);
    if (mode === 'prompt' || mode === 'session') {
        let msg = T.reminder;
        if (mode === 'prompt' && isEnglish(data.prompt)) msg += ' ' + T.englishPrompt;
        else if (mode === 'session' && data.source === 'compact') msg += ' ' + T.compact;
        const hookEventName = mode === 'prompt' ? 'UserPromptSubmit' : 'SessionStart';
        return { hookSpecificOutput: { hookEventName, additionalContext: msg } };
    }
    if (mode === 'post') {
        let last = null;
        try { last = lastAssistantText(data.transcript_path); } catch (_) { last = null; }
        let msg;
        if (last && isEnglish(last)) {
            msg = T.postWarn(firstLine(last, 80));
        } else if (bumpCounter(data.session_id) % REMIND_EVERY === 0) {
            msg = T.post;
        } else {
            return null;
        }
        return { hookSpecificOutput: { hookEventName: 'PostToolUse', additionalContext: msg } };
    }
    // Stop: already blocked once in this turn -> let it end.
    if (data.stop_hook_active) return null;
    // Only the final answer: lines from mid-turn were already shown and are
    // handled by the post mode.
    let final = data.last_assistant_message;
    if (!(typeof final === 'string' && final.trim())) {
        try { final = lastAssistantText(data.transcript_path); } catch (_) { final = null; }
    }
    if (!final || !isEnglish(final)) return null;
    return { decision: 'block', reason: T.stop(firstLine(final, 120)) };
}

module.exports = { respond, isEnglish, lastAssistantText };

if (require.main === module) {
    const mode = process.argv[2] || 'stop';
    const chunks = [];
    process.stdin.on('data', c => chunks.push(c));
    process.stdin.on('error', () => {});
    process.stdin.on('end', () => {
        try {
            const raw = Buffer.concat(chunks).toString('utf8').replace(/^\ufeff/, '');
            if (!raw.trim()) return;
            const out = respond(mode, JSON.parse(raw) || {}, process.argv[3]);
            if (out) process.stdout.write(asciiJson(out));
        } catch (_) { }
    });
}

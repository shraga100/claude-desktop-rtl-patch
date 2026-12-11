'use strict';

const MODES = ['auto', 'menu', 'off'];
const DEFAULT_MODE = 'auto';
const STATUS_TEXT = {
  auto: 'נשמר. claude.ai יוצג בעברית.',
  menu: 'נשמר. עברית זמינה בבורר השפות של Claude.',
  off: 'נשמר. claude.ai חוזר לשפה הקודמת.',
};

const radios = [...document.querySelectorAll('input[name="mode"]')];
const status = document.getElementById('status');

async function init() {
  try {
    const { mode } = await chrome.storage.local.get('mode');
    const current = MODES.includes(mode) ? mode : DEFAULT_MODE;
    for (const r of radios) r.checked = r.value === current;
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

init();

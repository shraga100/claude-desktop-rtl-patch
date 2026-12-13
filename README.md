<div align="center">

# Claude Desktop RTL Patch

**Proper Hebrew & Arabic (right-to-left) support for Claude Desktop on Windows.**

Auto-detects RTL text and aligns direction where it should, without breaking English or code blocks.

[English](README.md) · [עברית](README.he.md)

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6.svg)](#-requirements)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)](#-requirements)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](#-contributing)
[![GitHub stars](https://img.shields.io/github/stars/shraga100/claude-desktop-rtl-patch?style=social)](https://github.com/shraga100/claude-desktop-rtl-patch/stargazers)

</div>

---

> [!IMPORTANT]
> **Update (December 2026): Claude now handles most RTL text itself, so the patch only fixes what is still wrong.**
>
> Claude's own RTL support covers the Chat and Code tabs, your own messages, the input box, chat titles, code and math. The patch no longer touches any of that.
>
> What remains is **Hebrew mixed with English**. Claude picks a direction from the first letter, so a Hebrew sentence that starts with `React` or a link, a list whose first item does, or a table whose first header is `Name`, all come out left-to-right. The patch corrects exactly those blocks. The flipped window layout on RTL systems is also still not fixed natively ([option C](#️-keep-the-layout-ltr-on-hebrewarabic-windows-optional)).
>
> The full comparison, with screenshots, is in [this report](docs/rtl-relevance-report.md) (Hebrew).

---

## ✨ What it does

- **Fixes Hebrew and Arabic text that opens with an English word** — paragraphs, headings, quotes and lists, in replies and in your own messages, even while a reply is still streaming.
- **Fixes mixed tables** — a mostly-Hebrew table reads right-to-left even when its first column is in English, and every cell stays under its header.
- **Leaves everything else to Claude** — code, math, the input box and text Claude already got right are never touched.
- **Fixes the broken window UI on RTL systems** (see the note below).
- **Optional: your own font.** Shows Claude's text in a font you installed, for example Heebo for Hebrew ([details](#-optional-custom-text-font)).
- **Optional: fewer blocks in the built-in browser.** Helps open sites that take Claude's browser for a bot ([details](#-optional-built-in-browser-fingerprint-fix)).
- **Optional: Claude's interface in Hebrew.** Unlocks Anthropic's own Hebrew translation of the menus and settings, which Claude ships but hides ([details](#-optional-claudes-interface-in-hebrew)).
- **Optional: Claude Code answers in Hebrew.** Hooks and instructions that keep Claude Code (the Code tab, or `claude` in a terminal) writing to you in Hebrew ([details](#-optional-claude-code-answers-in-hebrew)).
- **Backs up every file it touches**, with one-click restore and automatic rollback if anything goes wrong.
- **Stays applied across updates** (optional), via a desktop shortcut or a background auto-updater.

> [!NOTE]
> When Windows is set to Hebrew/Arabic, Claude 19 and later moves its own sidebar and title bar to the right, with or without the patch. To keep them on the left, turn on **Keep the window layout left-to-right** ([details](#️-keep-the-layout-ltr-on-hebrewarabic-windows-optional)).

---

## 🚀 Quick install

Open **Windows PowerShell** and run:

```powershell
irm https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1 | iex
```

A UAC prompt will appear. Click **Yes** to grant administrator privileges. The patcher window opens (the first time it can take up to half a minute, while Windows security checks the file): click **Apply the patch**.

> [!TIP]
> Prefer not to pipe to `iex`? Download `patch.ps1` from the repo, right-click it, and choose **Run with PowerShell**.

---

## 📋 Requirements

| Requirement | Notes |
| :--- | :--- |
| **Windows 10 / 11** | With Claude Desktop installed ([download](https://downloads.claude.ai/releases/win32/ClaudeSetup.exe)) |
| **Node.js** | Node 22.12 or newer ([nodejs.org](https://nodejs.org/)), used to patch the app archive locally. `npx` is used only by a rare fallback |
| **Administrator** | The installer elevates automatically via UAC |

> [!NOTE]
> **On macOS?** See [macOS (experimental)](#-macos-experimental) below.

---

## 🎛️ Options

The patcher opens a window, in English or Hebrew (switch at the top). It shows your Claude version and whether the patch is applied, and you turn on what you want and click **Apply the patch**. The three main options are the big squares; the rest are under **More options**. **Show the log** opens a live log of the run.

![The patcher window](docs/images/patcher-window-en.png)

Prefer the text menu? Run `.\patch.ps1 -Console`. It also opens by itself where the window can't (for example on Windows Server Core). The letters and digits below are the text menu's keys; the window has the same options and buttons.

**Choose what the patch does:** switch a feature on or off (in the text menu: type its letter). The choice is saved and used every time the patch is applied, including automatic re-patches after Claude updates. Nothing changes in Claude until you choose **1**.

| Key | Feature | Default | What it does |
| :---: | :--- | :---: | :--- |
| **A** | Hebrew/Arabic text direction | ON | Right-aligns Hebrew/Arabic also where Claude itself still gets it wrong, mostly paragraphs, lists and tables that start with an English word |
| **B** | Custom text font | OFF | Shows text in a font you installed ([details](#-optional-custom-text-font)). Works with A off too |
| **C** | Keep the window layout left-to-right | OFF | Stops Claude 19+ from flipping its sidebar and title bar on Hebrew/Arabic Windows ([details](#️-keep-the-layout-ltr-on-hebrewarabic-windows-optional)) |
| **D** | Prevent blocks in the built-in browser (fingerprint fix) | OFF | Helps sites in Claude's built-in browser pass bot checks such as Cloudflare ([details](#-optional-built-in-browser-fingerprint-fix)) |
| **E** | Hebrew interface (official) | OFF | Lets you use Claude's menus and settings in Hebrew, with Anthropic's own translation ([details](#-optional-claudes-interface-in-hebrew)) |
| **F** | Claude Code answers in Hebrew | OFF | Forces Claude Code to answer in Hebrew, instead of in English even when you write in Hebrew; applies only to the Code tab and the terminal ([details](#-optional-claude-code-answers-in-hebrew)) |

**Actions**

| # | Action |
| :---: | :--- |
| **1** | Apply the patch with these settings (closes and reopens Claude) |
| **2** | Remove the patch and restore the original Claude |
| **3** | Create a desktop shortcut to the patch, if you don't want automatic re-applying |
| **4** | Re-apply automatically after Claude updates (on/off) |
| **0** | Exit |

Not sure what to pick? Keep the defaults and choose **1**.

### Only some of the features

Each feature can be applied on its own. Switch **A** off for a patch without the text-direction fix, for example only the browser fix or only a font. The same choices are available as parameters. The window opens with them already set; click **Apply the patch**:

| You want | Command |
| :--- | :--- |
| Hebrew/Arabic text direction only (the default) | `.\patch.ps1` |
| Only the browser fingerprint fix | `.\patch.ps1 -Rtl off -FixBrowserFingerprint on` |
| Only a custom font | `.\patch.ps1 -Rtl off -CustomFont "Heebo" -CustomFontScope hebrew` |
| Claude's interface in Hebrew, plus text direction | `.\patch.ps1 -HebrewUi auto` |
| Only Claude Code in Hebrew (Claude Desktop untouched) | `.\patch.ps1 -Rtl off -ClaudeCodeHebrew on` |
| Everything | `.\patch.ps1 -CustomFont "Heebo" -CustomFontScope hebrew -ForceEnglishLocale on -FixBrowserFingerprint on -HebrewUi auto -ClaudeCodeHebrew on` |

`-Rtl`, `-FixBrowserFingerprint` and `-ClaudeCodeHebrew` take `on` or `off`; `-ForceEnglishLocale` also takes `en-GB` / `en-US`; `-HebrewUi` takes `auto`, `menu` or `off`; `-CustomFont none` turns the font off. Whatever you choose, applying the patch edits `app.asar` and re-signs `claude.exe` and `cowork-svc.exe`: that is how anything gets into Claude. The one exception is **F** on its own, which changes only Claude Code's settings.

---

## 🔄 Keeping the patch applied

Claude Desktop updates often, and each update overwrites the patch. Two optional features keep it effortless:

- **Quick Update shortcut (option 3):** a desktop shortcut named **"Update Claude RTL"**. Double-click it to fetch and re-apply the latest patch. In the window, the button that creates it shows only while automatic re-applying is off.
- **Auto-updater (option 4, a switch):** the window offers it after the first time you apply the patch. It is a lightweight Windows scheduled task that detects when a new `claude.exe` version launches, re-applies the patch automatically in the patcher window, and shows a notification.

---

## 🔤 Optional: custom text font

Prefer reading in a different typeface? The patch can render Claude's text in any font that is **already installed on your machine**, and you choose which text it applies to:

| Scope | What changes | Example fonts |
| :--- | :--- | :--- |
| **All text** | Every non-code glyph the font covers | Rubik, Open Sans |
| **Hebrew only** | Hebrew letters; Latin/Arabic untouched | Heebo, Rubik, Assistant |
| **Arabic/Persian only** | Arabic-script letters; Latin/Hebrew untouched | [Vazirmatn](https://github.com/rastikerdar/vazirmatn), Noto Naskh Arabic |

### How to enable it, step by step

1. **Install the font** (one time, no admin needed): download it, extract, select **all** the `.ttf` files, right-click → **Install**.
   - Persian/Arabic — **Vazirmatn**: the latest `vazirmatn-vXX.XXX.zip` from the [official releases page](https://github.com/rastikerdar/vazirmatn/releases) (the `.ttf` files are under `fonts/ttf`).
   - Hebrew — **Heebo** / **Rubik** / **Assistant**: download from [Google Fonts](https://fonts.google.com/).
2. **Run the patcher** (see [Quick install](#-quick-install) above), open **More options** and turn on **Custom text font**.
3. Under **Font**, pick a font from the list or type its name, e.g. `Heebo` or `Vazirmatn`. If it isn't installed, the window says so.
4. Under **Use it for**, pick the scope: all text, Hebrew only, or Arabic and Persian only.
5. Under **When to show it**, pick whether the font is always on or switched on from Claude's own settings (see [below](#switching-the-font-from-claudes-settings)).
6. Click **Apply the patch**. Claude closes and opens again, and the chosen text shows in your font; everything else is unchanged.

In the text menu, the same questions come up after you type **B**.

**For scripting/automation**, the same setting is available as parameters:

```powershell
.\patch.ps1 -CustomFont "Vazirmatn" -CustomFontScope arabic
```

`-CustomFontScope` accepts `all`, `hebrew` or `arabic` (default: `arabic`). The pre-scope alias `-ArabicScriptFont` still works.
`-CustomFontPlacement` accepts `everywhere` (default) or `settings`.

### Switching the font from Claude's settings

When the font is switched on from Claude's settings (`-CustomFontPlacement settings`), it is not forced on. It becomes what Claude's own **System** font choice shows:

- **Settings → Appearance → Interface font → System · Heebo** switches it on for the whole interface. Any other choice (Anthropic Sans, OpenDyslexic, …) switches it off.
- **Response font → Match interface** uses it in Claude's replies too. Keep **Anthropic Serif** there to use your font everywhere else only.
- The scope still applies: with the Hebrew scope, Hebrew letters use your font and the rest uses the Windows system font.
- While this placement is on, the "System" entry no longer means the plain Windows font. Code blocks follow Claude's own "System" style (Consolas).
- The interface font choice is stored only on this computer. The response font choice, including "Match interface", is saved to your Claude account, like any other choice in that menu.

### Good to know

- The patch never bundles or downloads fonts — it only references an installed one via CSS `local()`. If the font isn't installed, nothing changes.
- **Scoped by `unicode-range`:** with the Hebrew or Arabic scope, no other script is touched. Code blocks, math and monospace stacks are never overridden in any scope — even in "all text" mode.
- Glyphs the font doesn't include automatically fall back to Claude's regular fonts, so a Hebrew-only font in "all text" mode is harmless.
- **Persistent:** the choice is saved (in `ProgramData\ClaudeRtlPatch`) and survives auto re-patches after Claude updates — set it once and forget it.
- **Font only, without the text-direction fix:** switch the text direction (**A**) off, or add `-Rtl off`.
- **Disable:** turn **Custom text font** off in the window (text menu: **B**, then `none`; parameter: `-CustomFont none`), then re-apply the patch.
- Any family name of letters, digits, spaces, hyphens, dots and underscores works, e.g. `"Noto Naskh Arabic"` or `"EFT_Aderet"`.

---

## ↔️ Keep the layout LTR on Hebrew/Arabic Windows (optional)

Starting with Claude Desktop 19, when Windows is set to an RTL language (Hebrew, Arabic, Persian...) Claude mirrors its whole window layout — title bar, sidebar and header — even when its interface is in English. This comes from Claude itself and happens with or without the patch. The same layout appears when Claude's interface is [in Hebrew](#-optional-claudes-interface-in-hebrew).

To keep the layout left-to-right, open **More options**, turn on **Keep the window layout left-to-right** and click **Apply the patch** (text menu: **C**, then **1**), or:

```powershell
.\patch.ps1 -ForceEnglishLocale on      # same as en-GB
.\patch.ps1 -ForceEnglishLocale en-US
```

It pins Claude's app locale to an English one:

| Value | Locale | Dates / time | Notes |
|---|---|---|---|
| `on`, `en-GB` (or `en-IL`) | `en-GB` | `11/12/2026, 15:05` | Closest to Israeli English: Chromium ships no `en-IL`, and `en-GB` uses the same day/month order and 24h clock |
| `en-US` | `en-US` | `12/11/26, 3:05 PM` | |
| `off` | follows Windows | | Layout may be mirrored |

Side effects: websites (including the built-in browser) receive that locale as `Accept-Language`, and dates/numbers inside the app use its formats. Claude's interface text stays in its selected language; if that is Hebrew, the sidebar still stays on the left, whether or not option **E** is on. Hebrew/Arabic text direction inside chats is unaffected. The choice is saved and survives auto re-patches; turn it off with `-ForceEnglishLocale off` (or **C** in the menu) and re-apply the patch.

---

## 🌐 Optional: built-in browser fingerprint fix

Some sites opened in Claude's built-in browser (the preview pane) block it with a bot check, because it identifies as Electron rather than Chrome. With **D** on (or `-FixBrowserFingerprint on`), pages in that browser see a regular Chrome of the same version: the user agent, the `sec-ch-ua` brands and client hints, `navigator.userAgentData`, languages that match the `Accept-Language` header, `window.chrome`, permission states, and real screen values. The brands and client hints are set inside Chromium itself, so iframes, workers and request headers all agree. To do that, the fix uses the tab's DevTools connection only while Claude's own browser tools are not using it, and steps aside whenever they are. It applies only to the built-in browser, never to Claude's own pages, and works with or without the other features.

It cannot change what is invisible to page scripts, such as the TLS fingerprint, so some anti-bot systems may still tell. Turn it off with **D** or `-FixBrowserFingerprint off`, then re-apply the patch.

---

## 💬 Optional: Claude's interface in Hebrew

Claude already ships a complete Hebrew translation of its interface, made by Anthropic, and even marks Hebrew as a right-to-left language. It is only left out of the **Language** menu. Option **E** (or `-HebrewUi`) unlocks it. The patch adds no translation of its own: everything you see is Anthropic's text.

```powershell
.\patch.ps1 -HebrewUi auto   # switch the interface to Hebrew (once)
.\patch.ps1 -HebrewUi menu   # only add Hebrew to the Language menu; you pick it
.\patch.ps1 -HebrewUi off
```

- **What gets translated:** everything Claude shows inside its window, including the sidebar, settings, dialogs and the Code tab. The whole layout turns right-to-left, unless **C** is on.
- **What stays English:** the app's own menus (File, Edit, View, ...), the tray menu and a few small native dialogs. Anthropic has no Hebrew translation for those.
- **Where the choice is kept:** on this computer. Claude's servers do not accept Hebrew as an account language yet, so the website and other devices keep their own language. If they start to, picking Hebrew is saved to your account like any other language.
- **Going back to English:** pick English in the profile menu, under **Language**. In `auto` mode the switch to Hebrew happens once each time you turn the option on, so your later choice is respected. Turning the option off and re-applying also brings English back.
- **If Anthropic changes things:** if the Hebrew catalog or the language list changes on their side, the option quietly does nothing and Claude stays in English.

It works with or without the other features. If **C** (window layout left-to-right) is on too, the text is in Hebrew and the sidebar stays on the left. For a fully right-to-left interface, turn C off.

## 💻 Optional: Claude Code answers in Hebrew

Claude Code (the **Code** tab in Claude Desktop, or `claude` in a terminal) often answers in English even when you write in Hebrew: it reads a lot of English tool output, and its progress lines and answers follow. Option **F** (or `-ClaudeCodeHebrew on`) sets it up to write to you in Hebrew, from the first line of a session to the last:

- **Hooks** (a small Node.js script; Node is already required by the patch, so nothing new to install) remind Claude at the start of every session, after a context compaction, with every message and while it works, and quote back a progress line that came out in English. A final answer written in English is sent back once to be rewritten in Hebrew.
- **Instructions:** a `hebrew` output style and a language section in `CLAUDE.md`: what is written in Hebrew, and what stays as it is (code, commands, file names and identifiers).

Good to know:

- **Where it goes:** your Claude Code folder, `%USERPROFILE%\.claude`: `hooks\claude-rtl-hebrew.cjs`, `output-styles\claude-rtl-hebrew.md`, four hook entries in `settings.json` (plus `"language"` and `"outputStyle"` when you have not set them) and a marked section in `CLAUDE.md`. Nothing in Claude Desktop changes, so when F is the only option on, Claude is not even closed.
- **Your settings stay yours:** your own hooks, settings and `CLAUDE.md` text are kept, and a value you set is never replaced. If you already have Hebrew hooks, a `hebrew` output style or a language section of your own, that part is skipped. The first change to `settings.json` keeps a copy of it as `settings.json.before-claude-rtl`.
- **Takes effect** in new Claude Code sessions. Each hook run takes a few hundredths of a second, so running after every tool call costs nothing noticeable. The hooks use the `node.exe` the patch found; if you move or reinstall Node elsewhere, apply the patch again.
- **Turning it off:** **F** in the menu (or `-ClaudeCodeHebrew off`), then apply; removing the patch (**2**) also takes it away. Only what the patch added is removed.

---

## 🍎 macOS (experimental)

`patch-mac.sh` applies the same fix to Claude Desktop on a Mac. It uses the same sources as `patch.ps1` (the text-direction engine, the font, the Hebrew interface and Claude Code in Hebrew), so the result in Claude is the same.

**You need** Node.js 22.12 or newer (`brew install node`) and a copy of this repo:

```sh
git clone https://github.com/shraga100/claude-desktop-rtl-patch
cd claude-desktop-rtl-patch
./patch-mac.sh
```

**Prefer a window?** Build the patcher app (needs the Xcode command line tools: `xcode-select --install`):

```sh
mac/build-app.sh --install
```

That puts **Claude RTL Patcher** in `~/Applications`: the same options as the Windows window, in English or Hebrew, with Apply and Remove buttons and a log. The first time you apply, macOS may ask you to allow it under **App Management**; the window has a button that opens that setting.

The script quits Claude, patches it and starts it again. If macOS refuses the write, allow your terminal app under **System Settings → Privacy & Security → App Management** and run it again.

| You want | Command |
| :--- | :--- |
| Text direction fix (the default) | `./patch-mac.sh` |
| Add a font for Hebrew letters | `./patch-mac.sh --font "Heebo" --font-scope hebrew` |
| Claude's interface in Hebrew | `./patch-mac.sh --hebrew-ui auto` |
| Claude Code answers in Hebrew | `./patch-mac.sh --claude-code-hebrew on` |
| Keep the window left-to-right (Claude in English) | `./patch-mac.sh --keep-ltr on` |
| See whether Claude is patched | `./patch-mac.sh status` |
| Put back the original Claude | `./patch-mac.sh restore` |
| All options | `./patch-mac.sh --help` |

Options are saved and reused the next time you run it. `--keep-ltr` (option C) works differently on a Mac: it sets Claude's own language in macOS (the same as **System Settings → General → Language & Region → Applications**), so Claude.app isn't changed for it and it survives updates. It only matters when Hebrew or Arabic comes first in your system languages. Option D (browser fingerprint fix) is Windows-only for now.

**How it works, and what that costs.** The script backs up Claude's original files to `~/Library/Application Support/Claude RTL Patch`, patches `app.asar`, updates its hash in `Info.plist` and re-signs Claude.app with a local signature, because any change breaks Anthropic's. That has side effects while the patch is applied:

- **Updates:** Claude's built-in updater may refuse to update an app that isn't signed by Anthropic. Run `./patch-mac.sh restore` before updating (or reinstall Claude from [claude.ai/download](https://claude.ai/download)), then patch again.
- **Permissions:** macOS may ask again for permissions you gave Claude (microphone, screen recording, files).
- **Keychain:** on the first start after patching, macOS may ask whether Claude may use **Claude Safe Storage** in your keychain. Click **Always Allow**, or Claude may sign you out.
- **Passkeys and security keys** inside Claude need Anthropic's signature, so they don't work while Claude is patched.

`restore` puts the original files back exactly, and Anthropic's signature verifies again.

> [!TIP]
> Another Mac option is [soguy's Mac patch](https://github.com/soguy/claude-desktop-rtl-mac).

---

## 🗑️ Uninstall

Run the script and click **Remove the patch** (text menu: **2**). This restores all original files from backup and removes the self-signed certificate from your Windows certificate store. If automatic re-applying is on, switch it off too (text menu: **4**). Removing the patch also removes the Claude Code in Hebrew setup (F), if it was on.

---

## 🛠️ Troubleshooting

**"Node.js is required" / "Node … is too old":** Install or upgrade Node.js (22.12 or newer) from [nodejs.org](https://nodejs.org/) and reopen PowerShell.

**Claude won't start after patching:** Run the script again, click **Remove the patch**, then **Apply the patch** (text menu: **2**, then **1**).

**Claude updated and the patch broke:** Run the "Update Claude RTL" shortcut, or use the auto-updater. To fix it manually, delete any `.bak` files in the Claude app directory and run the installer again.

**Claude vanished after an update and won't reopen until you end it in Task Manager:** Claude's updater installs the new version in the background, but Windows only switches to it once the old version exits. Sometimes a process from the old version stays behind with no window, and every new launch hands off to it and quits. End just the desktop app (a Claude Code CLI running in a terminal is left alone) and start Claude again; with the auto-updater (option 4) the patch is then re-applied on that launch:

```powershell
Get-Process claude | Where-Object Path -like '*\WindowsApps\*' | Stop-Process -Force
```

If no Claude process is left and it still won't open, sign out of Windows and back in, or restart. In that case Windows is holding the app in a stuck state rather than a process, so there is nothing to end.

**`Import-Module … The member AuditToString is already present`:** You ran the command in **PowerShell 7 (`pwsh`)**, which has a known bug that breaks the patch. Use the built-in **Windows PowerShell** instead:

1. Press **Win + R**, type `powershell`, and press **Enter**. This opens the classic **blue** Windows PowerShell window (not the black `pwsh` one).
2. Paste the install command and run it.

---

<details>
<summary><b>🔍 How it works (technical)</b></summary>

Claude Desktop is a **digitally signed** Electron app, so editing its UI code breaks the integrity checks. The patch works around this in three phases, all atomic, with automatic rollback on failure:

**Phase 1, ASAR injection.** Claude's UI lives inside `app.asar`. A small Node helper embedded in the script ([`src/asar-patch.cjs`](src/asar-patch.cjs)) edits the archive in place of an extract/repack round trip: it prepends the RTL payload to the renderer files (and, for the options that need it, a small snippet to the main-process entry), copies every other file across unchanged, keeps native modules in `app.asar.unpacked` external, and verifies the per-file SHA-256 integrity records before and after. The script then computes the new header hash. The payload's detection logic lives in [`src/rtl-core.js`](src/rtl-core.js) (pure, unit-tested) plus [`src/rtl-payload.js`](src/rtl-payload.js) (DOM layer); `tools/build-payload.ps1` assembles them, together with the helper, into `patch.ps1`.

**Phase 2, hash replacement in `claude.exe`.** The original ASAR hash is stored as an ASCII string inside `claude.exe`. The script does a byte-level search-and-replace to update it. If the format ever changes, it falls back to disabling the Electron integrity fuse.

**Phase 3, certificate swap in `cowork-svc.exe`.** This service verifies `claude.exe` against Anthropic's embedded certificate. The script locates that certificate (by pattern-matching around the `"Anthropic, PBC"` string), replaces it in-place with a self-signed one (padded with `0x00` to keep the file size), re-signs both binaries, adds the new certificate to the Windows trusted root store, and then wipes the private key.

All original files are backed up as `.bak` next to the originals before anything changes.

</details>

<details>
<summary><b>🔐 Security & verification</b></summary>

`install.ps1` verifies an **RSA-4096 signature** over `patch.ps1` before running it. A compromised GitHub repo alone is **not** enough to ship malicious code; the attacker would also need the maintainer's offline private key.

**Public-key fingerprint (SHA-256):**

```
6e:f4:c2:a6:c2:42:34:a1:5f:e5:cd:e5:5d:a5:b0:3c:94:64:b4:56:7f:81:04:7c:83:9a:50:1c:7c:6f:07:c9
```

To double-check, recompute the fingerprint of the key embedded in `install.ps1` and confirm it matches:

```powershell
$content = Invoke-RestMethod "https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1"
if ($content -match "ExpectedPubKey\s*=\s*'([A-Za-z0-9+/=]+)'") {
    $bytes = [Convert]::FromBase64String($matches[1])
    $hash  = [System.Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
    ([BitConverter]::ToString($hash)).Replace('-', ':').ToLower()
}
```

A mismatch means the embedded key was swapped. **Do not proceed**, and report it as a security issue.

To audit a release without installing:

```powershell
git clone https://github.com/shraga100/claude-desktop-rtl-patch
cd claude-desktop-rtl-patch
powershell -ExecutionPolicy Bypass -File tools\verify-signature.ps1
```

</details>

---

## ⚠️ Disclaimer

> [!CAUTION]
> This patch modifies Claude Desktop's binaries. It replaces Anthropic's code-signing certificate inside `cowork-svc.exe` with a self-signed one, adds that certificate to your Windows **trusted root store**, and bypasses the app's integrity verification.

By installing, you accept that:

1. **You use it at your own risk.** The authors take no responsibility for system damage, data loss, or instability.
2. **Modifying the app may not align with Anthropic's Terms of Service.** It's worth reviewing them and using your own judgment.
3. **You trust this repository.** Running `irm | iex` as Administrator executes code with full privileges, so always verify the source.
4. **It's temporary.** Claude updates overwrite the patched files, so re-run the installer (or use the auto-updater) after each update.
5. **It's a stopgap** until Anthropic's native RTL support handles mixed Hebrew and English too. Please request that through official channels.

---

## 🤝 Contributing

This project is open source under the **MIT** license. Contributions that improve RTL accuracy are very welcome, and PRs are open. 🙏

Earlier versions isolated math formulas with an approach credited to [Claude-UniMath](https://github.com/DavidiBellaire/Claude-UniMath) by Davidi Bellaire. Claude now does this natively.

## License

[MIT](LICENSE). The patcher window uses the Heebo font, under the [SIL Open Font License](src/gui-font/OFL.txt).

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
> **Update (July 2026): Claude now ships official RTL support — and the patch has been redesigned to build on top of it.**
>
> Anthropic added native RTL rendering to the **Code tab**, and the code for the regular **Chat tab** is already present (currently disabled, likely rolling out soon). This is genuinely good news, and hopefully this patch will become unnecessary altogether before long.
>
> For now, though, the native logic still has real gaps: no per-cell table direction, no handling of mixed-language lines, mixed lists judged by their first item only, no math/LaTeX isolation, and nothing at all for user messages, the input box, or the rest of the UI. The broken window UI on RTL systems is also still not fixed natively — including the preview window it pushes off to the far left.
>
> The patch has therefore been comprehensively reworked to **merge with Claude's native RTL instead of fighting it**: wherever native support exists it is left untouched, and the patch's detection engine fills in everything native still misses. When Anthropic enables native RTL in the Chat tab, the patch will step back there automatically — no update needed.

---

## ✨ What it does

- **Auto-detects RTL text** in Claude's responses and the input box, and aligns the direction in real time, even while a reply is still streaming.
- **Handles code, math formulas, and tables** — code blocks and LaTeX (`$x^2$`, `$$…$$`) stay left-to-right inside Hebrew, and Hebrew tables read right-to-left.
- **Fixes the broken window UI on RTL systems** (see the note below).
- **Optional: Claude's interface in Hebrew.** Unlocks Anthropic's own Hebrew translation of the menus and settings, which Claude ships but hides ([details](#-optional-claudes-interface-in-hebrew)).
- **Optional: Claude Code answers in Hebrew.** Hooks and instructions that keep Claude Code (the Code tab, or `claude` in a terminal) writing to you in Hebrew ([details](#-optional-claude-code-answers-in-hebrew)).
- **Backs up every file it touches**, with one-click restore and automatic rollback if anything goes wrong.
- **Stays applied across updates** (optional), via a desktop shortcut or a background auto-updater.

> [!NOTE]
> On a Windows system whose display language is set to Hebrew/Arabic, Claude Desktop's entire window UI flips to RTL on its own. This is a pre-existing bug, not caused by the patch. It pushes the title-bar window controls (minimize / maximize / close) on top of Claude's own settings and navigation buttons, hiding them, and sends the preview window to the far left. The patch fixes this by forcing the window chrome back to LTR, without affecting the direction of the chat text itself.

---

## 🚀 Quick install

Open **Windows PowerShell** and run:

```powershell
irm https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1 | iex
```

A UAC prompt will appear. Click **Yes** to grant administrator privileges, then choose **1** (apply the patch) from the menu.

> [!TIP]
> Prefer not to pipe to `iex`? Download `patch.ps1` from the repo, right-click it, and choose **Run with PowerShell**.

---

## 📋 Requirements

| Requirement | Notes |
| :--- | :--- |
| **Windows 10 / 11** | With Claude Desktop installed ([download](https://downloads.claude.ai/releases/win32/ClaudeSetup.exe)) |
| **Node.js** | Node 22.12 or newer ([nodejs.org](https://nodejs.org/)), used to patch the app archive locally. `npx` is used only by a rare fallback |
| **Administrator** | The installer elevates automatically via UAC |

> [!IMPORTANT]
> **Windows only.** On macOS, use [soguy's Mac patch](https://github.com/soguy/claude-desktop-rtl-mac) instead. *(I haven't personally tested the Mac version, use at your own risk.)*

---

## 🎛️ Menu options

When you run the script, you get an interactive menu in two parts. The top line shows your Claude version and whether the patch is applied.

**What the patch does:** type a letter to switch a feature on or off. The choice is saved and used every time the patch is applied, including automatic re-patches after Claude updates. Nothing changes in Claude until you choose **1**.

| Key | Feature | Default | What it does |
| :---: | :--- | :---: | :--- |
| **A** | Hebrew/Arabic text direction | ON | Right-aligns Hebrew/Arabic text in chats; code and English stay left-to-right |
| **B** | Custom text font | OFF | Shows text in a font you installed ([details](#-optional-custom-text-font)). Works with A off too |
| **C** | Window layout left-to-right | OFF | Stops Claude 19+ from flipping its sidebar and title bar on Hebrew/Arabic Windows ([details](#️-keep-the-layout-ltr-on-hebrewarabic-windows-optional)) |
| **D** | Built-in browser fingerprint fix | OFF | Helps sites in Claude's built-in browser pass bot checks such as Cloudflare ([details](#-optional-built-in-browser-fingerprint-fix)) |
| **E** | Hebrew interface (official) | OFF | Unlocks Anthropic's own Hebrew translation of Claude's menus and settings ([details](#-optional-claudes-interface-in-hebrew)) |
| **F** | Claude Code answers in Hebrew | OFF | Keeps Claude Code (Code tab, terminal) writing to you in Hebrew; does not touch Claude Desktop ([details](#-optional-claude-code-answers-in-hebrew)) |

**Actions**

| # | Action |
| :---: | :--- |
| **1** | Apply the patch with these settings (closes and reopens Claude) |
| **2** | Remove the patch and restore the original Claude |
| **3** | Create a desktop shortcut that re-applies the patch |
| **4** | Re-apply automatically after Claude updates (on/off) |
| **0** | Exit |

Not sure what to pick? Keep the defaults and choose **1**.

### Only some of the features

Each feature can be applied on its own. Switch **A** off for a patch without the text-direction fix, for example only the browser fix or only a font. The same choices are available as parameters (the menu still opens; choose **1**):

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

- **Quick Update shortcut (option 3):** a desktop shortcut named **"Update Claude RTL"**. Double-click it to silently fetch and re-apply the latest patch.
- **Auto-updater (option 4, a switch):** a lightweight Windows scheduled task that detects when a new `claude.exe` version launches, re-applies the patch automatically, and shows a notification when it's done.

---

## 🔤 Optional: custom text font

Prefer reading in a different typeface? The patch can render Claude's text in any font that is **already installed on your machine**, and you choose which text it applies to:

| Scope | What changes | Example fonts |
| :--- | :--- | :--- |
| **All text** | Every non-code glyph the font covers | Rubik, Open Sans |
| **Hebrew only** | Hebrew letters; Latin/Arabic untouched | Heebo, Rubik, Assistant |
| **Arabic/Persian only** (default) | Arabic-script letters; Latin/Hebrew untouched | [Vazirmatn](https://github.com/rastikerdar/vazirmatn), Noto Naskh Arabic |

### How to enable it, step by step

1. **Install the font** (one time, no admin needed): download it, extract, select **all** the `.ttf` files, right-click → **Install**.
   - Persian/Arabic — **Vazirmatn**: the latest `vazirmatn-vXX.XXX.zip` from the [official releases page](https://github.com/rastikerdar/vazirmatn/releases) (the `.ttf` files are under `fonts/ttf`).
   - Hebrew — **Heebo** / **Rubik** / **Assistant**: download from [Google Fonts](https://fonts.google.com/).
2. **Run the patcher** (see [Quick install](#-quick-install) above) and type **B** (Custom text font) in the menu.
3. Type the font's family name — e.g. `Vazirmatn` or `Heebo` — and press Enter. If the name doesn't look installed, the patcher asks you to re-type it (or confirm using it anyway).
4. Pick the scope: **1** Arabic/Persian only, **2** Hebrew only, or **3** all text.
5. Back in the menu, choose **1** to apply the patch (this closes Claude Desktop and re-applies the patch with the font enabled).
6. Open Claude Desktop again. The chosen text now renders in your font; everything else is unchanged.

**For scripting/automation**, the same setting is available as parameters:

```powershell
.\patch.ps1 -CustomFont "Vazirmatn" -CustomFontScope arabic
```

`-CustomFontScope` accepts `all`, `hebrew` or `arabic` (default: `arabic`). The pre-scope alias `-ArabicScriptFont` still works.

### Good to know

- The patch never bundles or downloads fonts — it only references an installed one via CSS `local()`. If the font isn't installed, nothing changes.
- **Scoped by `unicode-range`:** with the Hebrew or Arabic scope, no other script is touched. Code blocks, math and monospace stacks are never overridden in any scope — even in "all text" mode.
- Glyphs the font doesn't include automatically fall back to Claude's regular fonts, so a Hebrew-only font in "all text" mode is harmless.
- **Persistent:** the choice is saved (in `ProgramData\ClaudeRtlPatch`) and survives auto re-patches after Claude updates — set it once and forget it.
- **Font only, without the text-direction fix:** switch **A** off in the menu, or add `-Rtl off`.
- **Disable:** menu letter **B** → type `none` (or `.\patch.ps1 -CustomFont none`), then re-apply the patch.
- Any family name of letters/digits/spaces/hyphens works, e.g. `"Noto Naskh Arabic"`.

---

## ↔️ Keep the layout LTR on Hebrew/Arabic Windows (optional)

Starting with Claude Desktop 19, when Windows is set to an RTL language (Hebrew, Arabic, Persian...) Claude mirrors its whole window layout — title bar, sidebar and header — even though its interface language is English and no RTL interface translation exists. This comes from Claude itself and happens with or without the patch.

To keep the layout left-to-right, type **C** (Window layout left-to-right) in the menu and choose **1**, or:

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

Side effects: websites (including the built-in browser) receive that locale as `Accept-Language`, and dates/numbers inside the app use its formats. Claude's interface text stays in its selected language. Hebrew/Arabic text direction inside chats is unaffected. The choice is saved and survives auto re-patches; turn it off with `-ForceEnglishLocale off` (or **C** in the menu) and re-apply the patch.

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

- **What gets translated:** everything Claude shows inside its window, including the sidebar, settings, dialogs and the Code tab. The whole layout turns right-to-left.
- **What stays English:** the app's own menus (File, Edit, View, ...), the tray menu and a few small native dialogs. Anthropic has no Hebrew translation for those.
- **Where the choice is kept:** on this computer. Claude's servers do not accept Hebrew as an account language yet, so the website and other devices keep their own language.
- **Going back to English:** pick English in the profile menu, under **Language**. In `auto` mode the switch to Hebrew happens only once, so your later choice is respected. Turning the option off and re-applying also brings English back.
- **If Anthropic changes things:** if the Hebrew catalog or the language list changes on their side, the option quietly does nothing and Claude stays in English.

It works with or without the other features. If **C** (window layout left-to-right) is on, the Hebrew interface still works, but you may prefer to turn C off so the window frame follows the Hebrew layout.

## 💻 Optional: Claude Code answers in Hebrew

Claude Code (the **Code** tab in Claude Desktop, or `claude` in a terminal) tends to slip into English: it reads a lot of English tool output, and its progress lines and answers follow. Option **F** (or `-ClaudeCodeHebrew on`) sets it up to write to you in Hebrew, from the first line of a session to the last:

- **Hooks** (a small Node.js script; Node is already required by the patch, so nothing new to install) remind Claude at the start of every session, after a context compaction, with every message and while it works, and quote back a progress line that came out in English. A final answer written in English is sent back once to be rewritten in Hebrew.
- **Instructions:** a `hebrew` output style and a language section in `CLAUDE.md`: what is written in Hebrew, and what stays as it is (code, commands, file names and identifiers).

Good to know:

- **Where it goes:** your Claude Code folder, `%USERPROFILE%\.claude`: `hooks\claude-rtl-hebrew.cjs`, `output-styles\claude-rtl-hebrew.md`, four hook entries in `settings.json` (plus `"language"` and `"outputStyle"` when you have not set them) and a marked section in `CLAUDE.md`. Nothing in Claude Desktop changes, so when F is the only option on, Claude is not even closed.
- **Your settings stay yours:** your own hooks, settings and `CLAUDE.md` text are kept, and a value you set is never replaced. If you already have Hebrew hooks, a `hebrew` output style or a language section of your own, that part is skipped. The first change to `settings.json` keeps a copy of it as `settings.json.before-claude-rtl`.
- **Takes effect** in new Claude Code sessions. Each hook run takes a few hundredths of a second, so running after every tool call costs nothing noticeable. The hooks use the `node.exe` the patch found; if you move or reinstall Node elsewhere, apply the patch again.
- **Turning it off:** **F** in the menu (or `-ClaudeCodeHebrew off`), then apply; removing the patch (**2**) also takes it away. Only what the patch added is removed.

---

## 🗑️ Uninstall

Run the script and choose **2** (remove the patch). This restores all original files from backup and removes the self-signed certificate from your Windows certificate store. If you enabled the auto-updater, choose **4** again to switch it off. Removing the patch also removes the Claude Code in Hebrew setup (F), if it was on.

---

## 🛠️ Troubleshooting

**"Node.js is required" / "Node … is too old":** Install or upgrade Node.js (22.12 or newer) from [nodejs.org](https://nodejs.org/) and reopen PowerShell.

**Claude won't start after patching:** Run the script again, choose **2 (Restore)**, then **1 (Install)**.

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

**Phase 1, ASAR injection.** Claude's UI lives inside `app.asar`. A small Node helper embedded in the script ([`src/asar-patch.cjs`](src/asar-patch.cjs)) edits the archive in place of an extract/repack round trip: it prepends the RTL-detection payload to the renderer files (and forces the window UI to LTR in the main process), copies every other file across unchanged, keeps native modules in `app.asar.unpacked` external, and verifies the per-file SHA-256 integrity records before and after. The script then computes the new header hash. The payload's detection logic lives in [`src/rtl-core.js`](src/rtl-core.js) (pure, unit-tested) plus [`src/rtl-payload.js`](src/rtl-payload.js) (DOM layer); `tools/build-payload.ps1` assembles them, together with the helper, into `patch.ps1`.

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
5. **It's a stopgap** until Anthropic adds native RTL support. Please request that feature through official channels.

---

## 🤝 Contributing

This project is open source under the **MIT** license. Contributions that improve RTL accuracy are very welcome, and PRs are open. 🙏

The math-formula isolation approach is credited to [Claude-UniMath](https://github.com/DavidiBellaire/Claude-UniMath) by Davidi Bellaire.

## License

[MIT](LICENSE)

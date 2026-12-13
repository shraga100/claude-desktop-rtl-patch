// Claude RTL Patcher for macOS: a window over mac/patch-mac.cjs, the Mac
// counterpart of the WPF window in patch.ps1. It reads the window's English and
// Hebrew text from src/patcher-gui-strings.json (shared with Windows) plus a few
// Mac-only strings below, runs the patch script with the system Node.js, and
// shows its output as the log. All patching logic stays in the script.
//
// Built by mac/build-app.sh, which bundles the script and src/ inside the app.

import AppKit
import SwiftUI

// MARK: - Text

enum Lang: String { case en, he }

final class Strings {
    private var table: [String: [String: String]] = [:]

    // Mac-only text, or text whose Windows wording doesn't fit a Mac.
    private let mac: [String: [String: String]] = [
        "en": [
            "appTitle": "Claude RTL Patcher",
            "localeDesc": "Keeps Claude's interface in English and its sidebar on the left, even when Hebrew or Arabic comes first in your Mac's languages. Uses macOS's own per-app language setting; Claude itself isn't changed for this.",
            "confirmApply": "This quits Claude, applies the patch and opens Claude again.\n\nContinue?",
            "confirmRemove": "This quits Claude and puts back its original files, signed by Anthropic.\n\nContinue?",
            "doneApply": "✓ Success! The patch was applied, and Claude was reopened.",
            "macNote": "Before a Claude update, click \"Remove the patch\" (or reinstall Claude afterwards), then apply it again. If macOS asks whether Claude may use \"Claude Safe Storage\", click Always Allow.",
            "noNode": "Node.js 22.12 or newer is needed. Install it from nodejs.org (or: brew install node), then reopen this window.",
            "permission": "macOS blocked the change. Allow \"Claude RTL Patcher\" under System Settings > Privacy & Security > App Management, then reopen this window and try again.",
            "openSettings": "Open Privacy settings",
            "moreNone": "Font and window layout. Most people can skip these.",
            "chooseFont": "Installed fonts",
            "refresh": "Refresh",
            "cancel": "Cancel",
            "continue": "Continue"
        ],
        "he": [
            "appTitle": "תיקון RTL לקלוד",
            "localeDesc": "משאיר את הממשק של קלוד באנגלית ואת הסרגל הצדדי בצד שמאל, גם כשעברית או ערבית ראשונות בשפות של ה-Mac. משתמש בהגדרת השפה לכל יישום של macOS, בלי לשנות את קלוד עצמו.",
            "confirmApply": "הפעולה סוגרת את קלוד, מחילה את התיקון ופותחת את קלוד מחדש.\n\nלהמשיך?",
            "confirmRemove": "הפעולה סוגרת את קלוד ומחזירה את הקבצים המקוריים שלו, החתומים על ידי Anthropic.\n\nלהמשיך?",
            "doneApply": "✓ הצלחה! התיקון הוחל וקלוד נפתח מחדש.",
            "macNote": "לפני עדכון של קלוד, לחצו על \"הסרת התיקון\" (או התקינו את קלוד מחדש אחרי העדכון), ואז החילו אותו שוב. אם macOS שואל אם קלוד יכול להשתמש ב-\"Claude Safe Storage\", לחצו על \"אפשר תמיד\".",
            "noNode": "נדרש Node.js בגרסה 22.12 ומעלה. התקינו אותו מ-nodejs.org (או: brew install node), ואז פתחו את החלון מחדש.",
            "permission": "macOS חסם את השינוי. אפשרו את \"Claude RTL Patcher\" בהגדרות המערכת > פרטיות ואבטחה > ניהול יישומים, ואז פתחו את החלון מחדש ונסו שוב.",
            "openSettings": "פתיחת הגדרות הפרטיות",
            "moreNone": "הפונט ופריסת החלון. לרוב אין צורך לגעת בהן.",
            "chooseFont": "גופנים מותקנים",
            "refresh": "רענון",
            "cancel": "ביטול",
            "continue": "המשך"
        ]
    ]

    init() {
        if let url = Bundle.main.url(forResource: "patcher-gui-strings", withExtension: "json", subdirectory: "patcher/src"),
           let data = try? Data(contentsOf: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] {
            table = json
        }
    }

    func t(_ key: String, _ lang: Lang, _ args: String...) -> String {
        var s = mac[lang.rawValue]?[key] ?? table[lang.rawValue]?[key] ?? mac["en"]?[key] ?? table["en"]?[key] ?? key
        for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
        // A Hebrew line that opens with an English word ("Anthropic ...") would
        // otherwise be laid out left-to-right: start every paragraph with RLM.
        if lang == .he { s = s.split(separator: "\n", omittingEmptySubsequences: false).map { "\u{200F}" + $0 }.joined(separator: "\n") }
        return s
    }
}

// MARK: - Script runner

struct PatchStatus: Decodable {
    struct Config: Decodable {
        var rtl: String
        var font: String
        var fontScope: String
        var fontPlacement: String
        var hebrewUi: String
        var claudeCodeHebrew: String
        var keepLtr: String?
    }
    var found: Bool
    var version: String?
    var patched: Bool?
    var error: String?
    var config: Config
}

enum Outcome { case none, success(String), failure(String) }

@MainActor
final class Patcher: ObservableObject {
    @Published var lang: Lang = Locale.preferredLanguages.first?.hasPrefix("he") == true ? .he : .en
    @Published var status: PatchStatus?
    @Published var loading = true
    @Published var busy = false
    @Published var log = ""
    @Published var outcome: Outcome = .none
    @Published var permissionProblem = false

    // Settings shown in the window.
    @Published var rtl = true
    @Published var hebrewUi = false
    @Published var claudeCode = false
    @Published var fontOn = false
    @Published var fontName = ""
    @Published var fontScope = "hebrew"
    @Published var fontPlacement = "everywhere"
    @Published var keepLtr = false
    @Published var keepLtrLocale = "en-GB"
    private var savedHebrewUiMode = "off"
    private var loaded: [String] = []

    let strings = Strings()
    let node: String?
    let script: String?
    let fontFamilies: [String] = NSFontManager.shared.availableFontFamilies.sorted()

    init() {
        node = Patcher.findNode()
        script = Bundle.main.url(forResource: "patch-mac", withExtension: "cjs", subdirectory: "patcher/mac")?.path
        refresh()
    }

    func t(_ key: String, _ args: String...) -> String {
        var s = strings.t(key, lang)
        for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
        return s
    }

    static let fontRe = try! NSRegularExpression(pattern: "^[A-Za-z0-9][A-Za-z0-9 ._\\-]{0,62}$")

    var fontValid: Bool {
        let n = fontName.trimmingCharacters(in: .whitespaces)
        return Patcher.fontRe.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil
    }

    var fontInstalled: Bool {
        let n = fontName.trimmingCharacters(in: .whitespaces).lowercased()
        return fontFamilies.contains { $0.lowercased() == n }
    }

    var canApply: Bool { !busy && node != nil && script != nil && status?.found == true && (!fontOn || fontValid) }

    var changed: Bool { !loaded.isEmpty && loaded != snapshot() }

    var moreOnSummary: String {
        var on: [String] = []
        if fontOn { on.append(t("fontTitle")) }
        if keepLtr { on.append(t("localeTitle")) }
        return on.isEmpty ? t("moreNone") : t("moreOn", on.joined(separator: ", "))
    }

    private func snapshot() -> [String] {
        [String(rtl), String(hebrewUi), String(claudeCode), String(fontOn), fontName, fontScope, fontPlacement, String(keepLtr), keepLtrLocale]
    }

    // GUI apps don't get the shell's PATH, so look where Node is usually installed,
    // then ask a login shell (covers nvm, fnm, asdf and the like).
    static func findNode() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var candidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", home + "/.volta/bin/node"]
        if let shell = runSync("/bin/zsh", ["-ilc", "command -v node"]) {
            if let last = shell.split(separator: "\n").last.map(String.init), last.hasPrefix("/") { candidates.insert(last, at: 0) }
        }
        let nvm = home + "/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvm) {
            for v in versions.sorted(by: >) { candidates.append(nvm + "/" + v + "/bin/node") }
        }
        for c in candidates where fm.isExecutableFile(atPath: c) {
            if let v = runSync(c, ["-e", "const [a,b]=process.versions.node.split('.').map(Number);console.log(a>22||(a===22&&b>=12)?'ok':'old')"]),
               v.trimmingCharacters(in: .whitespacesAndNewlines) == "ok" { return c }
        }
        return nil
    }

    nonisolated static func runSync(_ exe: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    func refresh() {
        guard let node, let script else { loading = false; return }
        loading = true
        Task.detached {
            let out = Patcher.runSync(node, [script, "status", "--json"])
            let st = out.flatMap { try? JSONDecoder().decode(PatchStatus.self, from: Data($0.utf8)) }
            await MainActor.run { self.apply(status: st) }
        }
    }

    private func apply(status st: PatchStatus?) {
        status = st
        loading = false
        guard let c = st?.config else { return }
        rtl = c.rtl == "on"
        savedHebrewUiMode = c.hebrewUi
        hebrewUi = c.hebrewUi != "off"
        claudeCode = c.claudeCodeHebrew == "on"
        fontOn = !c.font.isEmpty
        if !c.font.isEmpty { fontName = c.font }
        fontScope = ["all", "hebrew", "arabic"].contains(c.fontScope) ? c.fontScope : "hebrew"
        fontPlacement = c.fontPlacement == "settings" ? "settings" : "everywhere"
        keepLtr = (c.keepLtr ?? "off") != "off"
        if let k = c.keepLtr, k != "off" { keepLtrLocale = k }
        loaded = snapshot()
    }

    func applyArgs() -> [String] {
        let heMode = hebrewUi ? (savedHebrewUiMode == "menu" ? "menu" : "auto") : "off"
        return ["apply",
                "--rtl", rtl ? "on" : "off",
                "--font", fontOn ? fontName.trimmingCharacters(in: .whitespaces) : "none",
                "--font-scope", fontScope,
                "--font-placement", fontPlacement,
                "--hebrew-ui", heMode,
                "--claude-code-hebrew", claudeCode ? "on" : "off",
                "--keep-ltr", keepLtr ? keepLtrLocale : "off"]
    }

    func run(_ args: [String], success: String) {
        guard let node, let script, !busy else { return }
        busy = true
        outcome = .none
        permissionProblem = false
        log += (log.isEmpty ? "" : "\n") + "$ patch-mac " + args.joined(separator: " ") + "\n"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: node)
        p.arguments = [script] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            Task { @MainActor in self.log += s }
        }
        p.terminationHandler = { proc in
            let code = proc.terminationStatus
            Task { @MainActor in
                pipe.fileHandleForReading.readabilityHandler = nil
                let rest = pipe.fileHandleForReading.readDataToEndOfFile()
                if let s = String(data: rest, encoding: .utf8), !s.isEmpty { self.log += s }
                self.busy = false
                if code == 0 {
                    self.outcome = .success(success)
                } else {
                    self.permissionProblem = self.log.contains("App Management")
                    self.outcome = .failure(self.permissionProblem ? self.t("permission") : self.t("failed"))
                }
                self.refresh()
            }
        }
        do { try p.run() } catch {
            busy = false
            log += error.localizedDescription + "\n"
            outcome = .failure(t("failed"))
        }
    }
}

// MARK: - Views

struct RootView: View {
    @StateObject var m = Patcher()
    var body: some View { ContentView(m: m) }
}

struct OptionCard<Extra: View>: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var enabled = true
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if enabled { isOn.toggle() } }
                Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden().disabled(!enabled)
            }
            if isOn { extra() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
    }
}

extension OptionCard where Extra == EmptyView {
    init(title: String, detail: String, isOn: Binding<Bool>, enabled: Bool = true) {
        self.init(title: title, detail: detail, isOn: isOn, enabled: enabled, extra: { EmptyView() })
    }
}

struct ContentView: View {
    @ObservedObject var m: Patcher
    @State var showLog = false
    @State var showMore = false
    @State private var confirm: String? = nil
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if showLog { logView } else { settings }
            Divider()
            footer
        }
        .frame(minWidth: 560, idealWidth: 600, minHeight: 560, idealHeight: 640)
        .environment(\.layoutDirection, m.lang == .he ? .rightToLeft : .leftToRight)
        .alert(m.t("confirmTitle"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(m.t("cancel"), role: .cancel) { confirm = nil }
            Button(m.t("continue")) {
                if confirm == "apply" { m.run(m.applyArgs(), success: m.t("doneApply")) }
                else if confirm == "remove" { m.run(["restore"], success: m.t("doneRemove")) }
                confirm = nil
                showLog = true
            }
        } message: {
            Text(confirm == "remove" ? m.t("confirmRemove") : m.t("confirmApply"))
        }
    }

    var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(m.t("appTitle")).font(.title2.bold())
                statusLine
            }
            Spacer()
            Picker("", selection: $m.lang) {
                Text(m.strings.t("langEn", .en)).tag(Lang.en)
                Text(m.strings.t("langHe", .he)).tag(Lang.he)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
        }
        .padding(16)
    }

    @ViewBuilder var statusLine: some View {
        if m.node == nil {
            Label(m.t("noNode"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
        } else if m.loading && m.status == nil {
            Text(m.t("statusUnknown")).foregroundStyle(.secondary).font(.callout)
        } else if let s = m.status, s.found {
            HStack(spacing: 6) {
                Text(m.t("statusClaude", s.version ?? "?")).foregroundStyle(.secondary)
                Text("·").foregroundStyle(.secondary)
                Circle().fill(s.patched == true ? Color.green : Color.gray).frame(width: 8, height: 8)
                Text(s.patched == true ? m.t("statusPatched") : m.t("statusNotPatched"))
            }
            .font(.callout)
        } else {
            Label(m.t("statusNotFound"), systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.callout)
        }
    }

    var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(m.t("sectionSettings")).font(.headline)
                OptionCard(title: m.t("rtlTitle"), detail: m.t("rtlShort"), isOn: $m.rtl)
                OptionCard(title: m.t("heUiTitle"), detail: m.t("heUiShort"), isOn: $m.hebrewUi)
                OptionCard(title: m.t("ccTitle"), detail: m.t("ccShort"), isOn: $m.claudeCode)

                DisclosureGroup(isExpanded: $showMore) {
                    VStack(alignment: .leading, spacing: 12) {
                        OptionCard(title: m.t("fontTitle"), detail: m.t("fontDesc"), isOn: $m.fontOn) { fontSettings }
                        OptionCard(title: m.t("localeTitle"), detail: m.t("localeDesc"), isOn: $m.keepLtr) {
                            Picker(m.t("localeLabel"), selection: $m.keepLtrLocale) {
                                Text(m.t("localeGb")).tag("en-GB")
                                Text(m.t("localeUs")).tag("en-US")
                            }
                            .pickerStyle(.radioGroup)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.t("moreTitle")).font(.headline)
                        Text(m.moreOnSummary).font(.callout).foregroundStyle(.secondary)
                    }
                }

                Label(m.t("macNote"), systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    var fontSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(m.t("fontName"))
                TextField("Heebo", text: $m.fontName)
                    .textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .leftToRight)
                Menu(m.t("chooseFont")) {
                    ForEach(m.fontFamilies, id: \.self) { f in Button(f) { m.fontName = f } }
                }
                .fixedSize()
            }
            if m.fontName.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(m.t("fontEmpty")).font(.caption).foregroundStyle(.orange)
            } else if !m.fontValid {
                Text(m.t("fontInvalid")).font(.caption).foregroundStyle(.red)
            } else if !m.fontInstalled {
                Text(m.t("fontNotInstalled")).font(.caption).foregroundStyle(.orange)
            }
            Picker(m.t("fontScope"), selection: $m.fontScope) {
                Text(m.t("scopeAll")).tag("all")
                Text(m.t("scopeHebrew")).tag("hebrew")
                Text(m.t("scopeArabic")).tag("arabic")
            }
            Picker(m.t("fontPlacement"), selection: $m.fontPlacement) {
                Text(m.t("placeEverywhere")).tag("everywhere")
                Text(m.t("placeSettings")).tag("settings")
            }
        }
        .padding(.leading, 4)
    }

    var logView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(m.t("logTitle")).font(.headline)
                Spacer()
                Button(copied ? m.t("copied") : m.t("copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(m.log, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                .disabled(m.log.isEmpty)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(m.log.isEmpty ? m.t("logEmpty") : m.log)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(m.log.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                .onReceive(m.$log) { _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(16)
    }

    var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if m.busy {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(m.t("busy")) }
                } else {
                    switch m.outcome {
                    case .success(let s): Text(s).foregroundStyle(.green)
                    case .failure(let s):
                        HStack {
                            Text(s).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                            if m.permissionProblem {
                                Button(m.t("openSettings")) {
                                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!)
                                }
                            }
                        }
                    case .none: Text(m.changed ? m.t("hintChanged") : m.t("hintIdle")).foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            HStack {
                Button(m.t("apply")) { confirm = "apply" }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!m.canApply)
                Button(m.t("remove")) { confirm = "remove" }
                    .controlSize(.large)
                    .disabled(!m.canApply || m.status?.patched != true)
                Spacer()
                Button(showLog ? m.t("logHide") : m.t("logShow")) { showLog.toggle() }
            }
        }
        .padding(16)
    }
}

// --snapshot <file.png> [--lang en|he] [--log] draws the window off-screen to a PNG
// and quits, so the layout can be checked without a window on screen.
@main
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshot.run(to: args[i + 1], lang: args.contains("he") ? .he : .en, showLog: args.contains("--log"))
        } else {
            PatcherApp.main()
        }
    }
}

@MainActor
enum Snapshot {
    static func run(to path: String, lang: Lang, showLog: Bool) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model = Patcher()
        model.lang = lang
        if CommandLine.arguments.contains("--more") { model.fontOn = true; model.fontName = "Heebo"; model.keepLtr = true }
        if showLog { model.log = "$ patch-mac apply --rtl on\n  [*] Quitting Claude...\n  [+] Injected the patch into 1130 file(s) (0.7s, verified).\n" }
        // Wait for the status check to finish.
        let deadline = Date().addingTimeInterval(15)
        while model.loading && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        let view = ContentView(m: model, showLog: showLog, showMore: CommandLine.arguments.contains("--more"))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 760)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        exit(0)
    }
}

struct PatcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup { RootView() }
            .windowResizability(.contentMinSize)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
